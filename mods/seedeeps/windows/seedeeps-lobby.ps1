#requires -Version 5.1

function Set-SeedeepsLobbyStatus($Lobby, [string]$Status, [string]$Code = '-') {
    $Lobby.Status = $Status
    $Lobby.Code = $Code
    $Lobby.Revision++
}

function Update-SeedeepsLobby($Lobby) {
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    if ($Lobby.PublishedRevision -ne $Lobby.Revision -or $Lobby.PublishedAt -ne $now) {
        $draft = $Lobby.State + '.next'
        $expiry = $now + 4
        try {
            [IO.File]::WriteAllText($draft, "$($Lobby.Token) $expiry $($Lobby.Revision) $($Lobby.Status) $($Lobby.Code)`n")
            if ([IO.File]::Exists($Lobby.State)) {
                [IO.File]::Replace($draft, $Lobby.State, [NullString]::Value)
            } else {
                [IO.File]::Move($draft, $Lobby.State)
            }
            $Lobby.PublishedRevision = $Lobby.Revision
            $Lobby.PublishedAt = $now
        } catch [IO.IOException] { } # A game read can briefly prevent replacement.
    }
    try {
        $file = [IO.FileInfo]::new($Lobby.Action)
        if (!$file.Exists -or $file.Length -gt 240) { return }
        $line = [IO.File]::ReadAllText($Lobby.Action)
        [IO.File]::Delete($Lobby.Action)
    } catch [IO.IOException] {
        return
    }
    if ($line -cmatch ('\A' + $Lobby.Token + ' ([0-9]{1,16}) (create|copy|paste|join|cancel) ([a-z0-9.-]+)\r?\n\z')) {
        $sequence = [long]$Matches[1]
        if ($sequence -le $Lobby.Sequence) { return }
        $Lobby.Sequence = $sequence
        return @{ Name = $Matches[2]; Code = $Matches[3] }
    }
}

function Start-SeedeepsPairChild([string]$Exe, [string]$Arguments) {
    $info = [Diagnostics.ProcessStartInfo]::new($Exe, $Arguments)
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardInput = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    return [Diagnostics.Process]::Start($info)
}

function New-SeedeepsPairReader([IO.StreamReader]$Stream) {
    $buffer = [char[]]::new(1024)
    return @{ Stream = $Stream; Buffer = $buffer; Read = $Stream.ReadAsync($buffer, 0, $buffer.Length); Text = '' }
}

function Update-SeedeepsPairReader($Reader) {
    while ($Reader.Read -and $Reader.Read.IsCompleted) {
        $count = $Reader.Read.GetAwaiter().GetResult()
        if (!$count) { $Reader.Read = $null; return }
        $Reader.Text += [string]::new($Reader.Buffer, 0, $count)
        if ($Reader.Text.Length -gt 65536) { throw 'Pairing output exceeded its limit.' }
        $Reader.Read = $Reader.Stream.ReadAsync($Reader.Buffer, 0, $Reader.Buffer.Length)
    }
}

function Test-SeedeepsPortOffer([string]$Output, [int]$LocalPort, [int]$TargetPort) {
    $mappings = [regex]::Matches($Output, '(?m)\bINFO +([0-9]+) +-> +([^\r\n]+)')
    return $mappings.Count -eq 1 -and $mappings[0].Groups[1].Value -eq [string]$LocalPort -and
        $mappings[0].Groups[2].Value.Trim() -eq "127.0.0.1:$TargetPort"
}

function New-SeedeepsSecret([int]$Length) {
    $bytes = [byte[]]::new($Length)
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
    return ,$bytes
}

function ConvertTo-SeedeepsHex([byte[]]$Bytes) {
    return [BitConverter]::ToString($Bytes).Replace('-', '').ToLowerInvariant()
}

function ConvertFrom-SeedeepsInvite([string]$Code) {
    if ($Code -cmatch '\A([23])\.([1-9][0-9]{3,4})\.([0-9]{1,10}(?:-[a-z0-9]{1,20}){2,6})\.([a-f0-9]{32})\z' -and
        $Code.Length -le 140 -and [int]$Matches[2] -le 65535) {
        return @{
            Count = [int]$Matches[1]; Port = [int]$Matches[2]; Code = $Matches[3]
            Key = [byte[]]@(for ($index = 0; $index -lt 32; $index += 2) {
                [Convert]::ToByte($Matches[4].Substring($index, 2), 16)
            })
        }
    }
}

function Read-SeedeepsBytes([IO.Stream]$Stream, [int]$Length) {
    $bytes = [byte[]]::new($Length)
    $timer = [Diagnostics.Stopwatch]::StartNew()
    for ($offset = 0; $offset -lt $Length; $offset += $read) {
        $remaining = 1500 - $timer.ElapsedMilliseconds
        if ($remaining -le 0) { throw 'Pairing proof timed out.' }
        $Stream.ReadTimeout = $remaining
        $read = $Stream.Read($bytes, $offset, $Length - $offset)
        if (!$read) { throw 'Pairing connection closed.' }
    }
    return ,$bytes
}

function Confirm-SeedeepsPeer([IO.Stream]$Stream, [byte[]]$Key, [bool]$Hosting) {
    # Prove possession of the invitation before either loopback endpoint sees stats.
    $Stream.ReadTimeout = 1500
    $Stream.WriteTimeout = 1000
    $nonce = New-SeedeepsSecret 16
    $Stream.Write($nonce, 0, 16)
    $peerNonce = Read-SeedeepsBytes $Stream 16
    $hmac = [Security.Cryptography.HMACSHA256]::new($Key)
    try {
        $hostNonce = if ($Hosting) { $nonce } else { $peerNonce }
        $guestNonce = if ($Hosting) { $peerNonce } else { $nonce }
        $ownProof = $hmac.ComputeHash([byte[]](@([byte]$Hosting) + $hostNonce + $guestNonce))
        $expected = $hmac.ComputeHash([byte[]](@([byte](!$Hosting)) + $hostNonce + $guestNonce))
        $Stream.Write($ownProof, 0, $ownProof.Length)
        $actual = Read-SeedeepsBytes $Stream $expected.Length
        if (!(Test-SeedeepsMac $actual $expected)) { throw 'Pairing proof did not match.' }
        return ,$hmac.ComputeHash([byte[]](@([byte]2) + $hostNonce + $guestNonce))
    } finally {
        $hmac.Dispose()
    }
}

function Close-SeedeepsLink($Link) {
    if ($Link.Connection) { $Link.Connection.Dispose() }
    if ($Link.Child) {
        try { if (!$Link.Child.HasExited) { $Link.Child.Kill() } }
        catch [InvalidOperationException] { }
        finally { $Link.Child.Dispose() }
    }
}

function Connect-SeedeepsPeer([string]$Exe, [string]$Scripts, $Lobby, $Game, [int]$Count, $Invite) {
    $hosting = !$Invite
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $link = @{}
    $connected = $false
    try {
        $listener.ExclusiveAddressUse = $true
        $listener.Start(1)
        $port = $listener.LocalEndpoint.Port
        if ($hosting) {
            Set-SeedeepsLobbyStatus $Lobby creating
            $nameplate = 100000000 + [Convert]::ToInt32((ConvertTo-SeedeepsHex (New-SeedeepsSecret 3)), 16)
            $words = @(1..4 | ForEach-Object { ConvertTo-SeedeepsHex (New-SeedeepsSecret 4) })
            $code = "$nameplate-$($words -join '-')"
            $key = New-SeedeepsSecret 16
            $invitation = "$Count.$port.$code.$(ConvertTo-SeedeepsHex $key)"
            $link.Child = Start-SeedeepsPairChild $Exe "forward serve --no-color --no-qr --code $code 127.0.0.1:$port"
        } else {
            Set-SeedeepsLobbyStatus $Lobby joining
            $listener.Stop()
            $key = $Invite.Key
            $link.Child = Start-SeedeepsPairChild $Exe "forward connect --verbose --no-color --bind 127.0.0.1 --port $port $($Invite.Code)"
        }
        $link.Readers = @((New-SeedeepsPairReader $link.Child.StandardOutput), (New-SeedeepsPairReader $link.Child.StandardError))
        $timer = [Diagnostics.Stopwatch]::StartNew()
        $confirmed = $false
        $sawPrompt = $false
        while (!$Game.HasExited -and $timer.Elapsed.TotalSeconds -lt 120 -and
            (Test-SeedeepsConsent $Scripts $Lobby $Count $hosting)) {
            if ($link.Child.HasExited) { throw 'Pairing stopped.' }
            $request = Update-SeedeepsLobby $Lobby
            if ($request.Name -eq 'cancel') { Set-SeedeepsLobbyStatus $Lobby cancelled; return }
            if ($hosting -and $request.Name -eq 'copy' -and $Lobby.Code -eq $invitation) {
                try {
                    Set-Clipboard -Value $invitation -ErrorAction Stop
                    Set-SeedeepsLobbyStatus $Lobby copied $invitation
                } catch { Set-SeedeepsLobbyStatus $Lobby copyfailed $invitation }
            }

            foreach ($reader in $link.Readers) { Update-SeedeepsPairReader $reader }
            $output = $link.Readers[0].Text + "`n" + $link.Readers[1].Text
            if ($hosting) {
                if ($Lobby.Status -eq 'creating' -and $output.Contains("This wormhole's code is: $code")) {
                    Set-SeedeepsLobbyStatus $Lobby offer $invitation
                }
                if ($listener.Pending()) { $link.Connection = $listener.AcceptTcpClient() }
            } elseif (!$confirmed -and $output.Contains('Accept forwarded ports?')) {
                # The mapping and prompt can arrive on different pipes.
                if ($sawPrompt) {
                    if (!(Test-SeedeepsPortOffer $output $port $Invite.Port)) { throw 'Unexpected forwarding offer.' }
                    $link.Child.StandardInput.WriteLine('y')
                    $link.Child.StandardInput.Flush()
                    $confirmed = $true
                }
                $sawPrompt = $true
            }
            if ($confirmed) {
                $client = [Net.Sockets.TcpClient]::new()
                try { $client.Connect([Net.IPAddress]::Loopback, $port); $link.Connection = $client }
                catch [Net.Sockets.SocketException] { $client.Dispose() }
            }
            if ($link.Connection) {
                $link.Connection.NoDelay = $true
                $link.Stream = $link.Connection.GetStream()
                $link.Key = Confirm-SeedeepsPeer $link.Stream $key $hosting
                $link.Hosting = $hosting
                $link.Sent = 0L
                $link.Received = 0L
                $link.Buffer = [byte[]]::new($script:seedeepsFrameSize + 32)
                $link.Used = 0
                $connected = $true
                return $link
            }
            Start-Sleep -Milliseconds 200
        }
        if ($timer.Elapsed.TotalSeconds -ge 120) { Set-SeedeepsLobbyStatus $Lobby timeout }
        else { Set-SeedeepsLobbyStatus $Lobby cancelled }
    } finally {
        $listener.Stop()
        if (!$connected) { Close-SeedeepsLink $link }
    }
}

function Start-SeedeepsLobby([string]$Scripts, [string]$Exe, [Diagnostics.Process]$Game) {
    $lease = [IO.File]::Open((Join-Path $Scripts 'pair-companion.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
    $lobby = @{
        Token = ConvertTo-SeedeepsHex (New-SeedeepsSecret 16); Sequence = 0L; Revision = 0
        State = Join-Path $Scripts 'pair-state.txt'; Action = Join-Path $Scripts 'pair-action.txt'
        Status = 'idle'; Code = '-'
    }
    $bridgeFiles = @($lobby.Action, $lobby.State, ($lobby.State + '.next'), ($lobby.Action + '.next'),
        (Join-Path $Scripts 'pair-consent.txt'))
    try {
        foreach ($path in $bridgeFiles) { [IO.File]::Delete($path) }
        while (!$Game.HasExited) {
            $action = Update-SeedeepsLobby $lobby
            if ($action.Name -eq 'paste') {
                try {
                    $code = ([string](Get-Clipboard -Raw -ErrorAction Stop)).Trim().ToLowerInvariant()
                    if (!(ConvertFrom-SeedeepsInvite $code)) { throw 'Invalid invitation.' }
                    Set-SeedeepsLobbyStatus $lobby pasted $code
                } catch { Set-SeedeepsLobbyStatus $lobby clipboard }
            }
            if ($action.Name -in @('create', 'join')) {
                $links = @()
                try {
                    $hosting = $action.Name -eq 'create'
                    $invite = if (!$hosting) { ConvertFrom-SeedeepsInvite $action.Code }
                    $count = if ($hosting -and $action.Code -in @('2', '3')) { [int]$action.Code } elseif ($invite) { $invite.Count }
                    $lobby.LastConsent = $null
                    if (!$count -or !(Test-SeedeepsConsent $Scripts $lobby $count $hosting)) {
                        throw 'Pairing requires active consent.'
                    }
                    $expected = if ($hosting) { $count - 1 } else { 1 }
                    for ($index = 0; $index -lt $expected; $index++) {
                        $link = Connect-SeedeepsPeer $Exe $Scripts $lobby $Game $count $invite
                        if (!$link) { break }
                        $links += $link
                    }
                    if ($links.Count -eq $expected) {
                        Set-SeedeepsLobbyStatus $lobby connected
                        Invoke-SeedeepsRoom $links $Scripts $Game $lobby $count $hosting
                    }
                } catch {
                    Set-SeedeepsLobbyStatus $lobby failed
                } finally {
                    foreach ($link in $links) { Close-SeedeepsLink $link }
                }
            }
            Start-Sleep -Milliseconds 200
        }
    } finally {
        try {
            foreach ($path in $bridgeFiles) {
                try { [IO.File]::Delete($path) } catch [IO.IOException] { }
            }
        } finally { $lease.Dispose() }
    }
}

