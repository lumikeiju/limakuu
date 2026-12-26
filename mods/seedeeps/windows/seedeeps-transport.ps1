#requires -Version 5.1

# Frame layout: version, flags, roster size, sender, three sorted player IDs, and three counters.
$script:seedeepsFrameSize = 48
$script:seedeepsFrameMagic = 0x32504353

function Test-SeedeepsMac([byte[]]$Actual, [byte[]]$Expected) {
    if ($Actual.Length -ne $Expected.Length) { return $false }
    $difference = 0
    for ($index = 0; $index -lt $Expected.Length; $index++) {
        $difference = $difference -bor ($Actual[$index] -bxor $Expected[$index])
    }
    return $difference -eq 0
}

function Get-SeedeepsFrameMac([byte[]]$Key, [bool]$Hosting, [long]$Sequence, [byte[]]$Frame) {
    $hmac = [Security.Cryptography.HMACSHA256]::new($Key)
    try {
        return ,$hmac.ComputeHash([byte[]](@([byte]$Hosting) + [BitConverter]::GetBytes($Sequence) + $Frame))
    } finally { $hmac.Dispose() }
}

function Send-SeedeepsFrame($Link, [byte[]]$Frame) {
    # A link authenticates each direction and sequence independently.
    $mac = Get-SeedeepsFrameMac $Link.Key $Link.Hosting $Link.Sent $Frame
    $bytes = [byte[]]($Frame + $mac)
    $Link.Stream.Write($bytes, 0, $bytes.Length)
    $Link.Sent++
}

function ConvertTo-SeedeepsValue([string]$Field, [int]$Index) {
    $number = 0.0
    if ($Field -ne '-' -and [double]::TryParse($Field, [Globalization.NumberStyles]::Float,
            [Globalization.CultureInfo]::InvariantCulture, [ref]$number) -and $number -ge 0 -and
            ![double]::IsInfinity($number) -and ($Index -eq 1 -or $number -eq [Math]::Floor($number))) {
        return $number
    }
    return [double]::NaN
}

function Read-SeedeepsSample([string]$Path, [string]$Token, [int]$Count) {
    try {
        $file = [IO.FileInfo]::new($Path)
        if (!$file.Exists -or $file.Length -gt 192 -or $file.LastWriteTimeUtc -lt [DateTime]::UtcNow.AddSeconds(-2)) { return }
        $line = [IO.File]::ReadAllText($Path)
    } catch [IO.IOException] { return }
    if ($line -cnotmatch ('\A' + $Token + ' ([0-9]{1,10}) ([0-9,]{3,32}) ([^\s]+) ([^\s]+) ([^\s]+)\r?\n\z')) { return }
    try {
        $own = [int]$Matches[1]
        $roster = [int[]]$Matches[2].Split(',')
    } catch { return }
    if ($own -le 0 -or $roster.Length -ne $Count -or $own -notin $roster -or
        ($roster -join ',') -ne (($roster | Sort-Object -Unique) -join ',')) { return }
    return @{
        Id = $own; Roster = $roster; Live = $false
        Values = [double[]]@(for ($index = 0; $index -lt 3; $index++) {
            ConvertTo-SeedeepsValue $Matches[($index + 3)] $index
        })
    }
}

function New-SeedeepsFrame($Sample) {
    $frame = [byte[]]::new($script:seedeepsFrameSize)
    [BitConverter]::GetBytes($script:seedeepsFrameMagic).CopyTo($frame, 0)
    $frame[4] = [byte]$Sample.Live
    $frame[5] = [byte]$Sample.Roster.Length
    [BitConverter]::GetBytes([int]$Sample.Id).CopyTo($frame, 8)
    for ($index = 0; $index -lt $Sample.Roster.Length; $index++) {
        [BitConverter]::GetBytes([int]$Sample.Roster[$index]).CopyTo($frame, (12 + 4 * $index))
    }
    for ($index = 0; $index -lt 3; $index++) {
        $value = if ($Sample.Live) { $Sample.Values[$index] } else { [double]::NaN }
        [BitConverter]::GetBytes([double]$value).CopyTo($frame, (24 + 8 * $index))
    }
    return ,$frame
}

function Read-SeedeepsFrame([byte[]]$Frame, [int[]]$Roster) {
    if ($Frame.Length -ne $script:seedeepsFrameSize -or
        [BitConverter]::ToInt32($Frame, 0) -ne $script:seedeepsFrameMagic -or
        $Frame[4] -gt 1 -or $Frame[5] -ne $Roster.Length -or $Frame[6] -or $Frame[7] -or
        ($Roster.Length -eq 2 -and [BitConverter]::ToInt32($Frame, 20))) { throw 'Incompatible pairing frame.' }
    $id = [BitConverter]::ToInt32($Frame, 8)
    if ($id -notin $Roster) { throw 'Player is outside the opted-in roster.' }
    for ($index = 0; $index -lt $Roster.Length; $index++) {
        if ([BitConverter]::ToInt32($Frame, (12 + 4 * $index)) -ne $Roster[$index]) {
            throw 'The paired game rosters differ.'
        }
    }
    $live = $Frame[4] -eq 1
    return @{
        Id = $id; Roster = $Roster; Live = $live
        Values = [double[]]@(for ($index = 0; $index -lt 3; $index++) {
            $value = [BitConverter]::ToDouble($Frame, (24 + 8 * $index))
            if ($live -and $value -ge 0 -and ![double]::IsInfinity($value) -and
                ($index -eq 1 -or $value -eq [Math]::Floor($value))) { $value } else { [double]::NaN }
        })
    }
}

function Test-SeedeepsConsent([string]$Scripts, $Lobby, [int]$Count, [bool]$Hosting) {
    $path = Join-Path $Scripts 'pair-consent.txt'
    try {
        $file = [IO.FileInfo]::new($path)
        $role = if ($Hosting) { 'host' } else { 'guest' }
        if (!$file.Exists -or $file.Length -gt 48 -or $file.LastWriteTimeUtc -lt [DateTime]::UtcNow.AddSeconds(-3)) {
            return $false
        }
        $value = [IO.File]::ReadAllText($path).TrimEnd("`r", "`n")
        if ($value -ceq "$($Lobby.Token) $Count $role") {
            $Lobby.LastConsent = [DateTime]::UtcNow
            return $true
        }
        if ($value) { return $false }
    } catch [IO.IOException] { }
    # The game may be replacing the heartbeat; an explicit cancel still takes effect.
    return $Lobby.LastConsent -and $Lobby.LastConsent -ge [DateTime]::UtcNow.AddSeconds(-1)
}

function Receive-SeedeepsFrames($Link, [int[]]$Roster) {
    if ($Link.Child.HasExited -or ($Link.Connection.Client.Poll(0, [Net.Sockets.SelectMode]::SelectRead) -and
            !$Link.Connection.Available)) { throw 'A teammate disconnected.' }
    foreach ($reader in $Link.Readers) {
        Update-SeedeepsPairReader $reader
        $reader.Text = ''
    }
    # Bound per-tick work even if a peer sends continuously.
    for ($reads = 0; $reads -lt 8 -and $Link.Stream.DataAvailable; $reads++) {
        $used = $Link.Stream.Read($Link.Buffer, $Link.Used, $Link.Buffer.Length - $Link.Used)
        if (!$used) { throw 'A teammate disconnected.' }
        $Link.Used += $used
        if ($Link.Used -eq $Link.Buffer.Length) {
            $Link.Used = 0
            $frame = [byte[]]$Link.Buffer[0..($script:seedeepsFrameSize - 1)]
            $actual = [byte[]]$Link.Buffer[$script:seedeepsFrameSize..($Link.Buffer.Length - 1)]
            $expected = Get-SeedeepsFrameMac $Link.Key (!$Link.Hosting) $Link.Received $frame
            if (!(Test-SeedeepsMac $actual $expected)) { throw 'Pairing frame authentication failed.' }
            $Link.Received++
            Read-SeedeepsFrame $frame $Roster
        }
    }
}

function Invoke-SeedeepsRoom([array]$Links, [string]$Scripts, $Game, $Lobby, [int]$Count, [bool]$Hosting) {
    $request = Join-Path $Scripts 'sync-request.txt'
    $sample = Join-Path $Scripts 'sync-sample.txt'
    $peer = Join-Path $Scripts 'sync-peer.txt'
    $token = ConvertTo-SeedeepsHex (New-SeedeepsSecret 16)
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $remote = @{}
    $roster = $null
    $lastSample = 0
    $ready = $false
    Set-SeedeepsLobbyStatus $Lobby pending
    try {
        while (!$Game.HasExited -and (Test-SeedeepsConsent $Scripts $Lobby $Count $Hosting)) {
            $action = Update-SeedeepsLobby $Lobby
            if ($action.Name -eq 'cancel') { break }
            $now = $timer.ElapsedMilliseconds
            $expiry = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() + 2
            try { [IO.File]::WriteAllText($request, "$token $expiry $Count`n") }
            catch [IO.IOException] { }
            $own = Read-SeedeepsSample $sample $token $Count
            if (!$own) {
                if (($roster -and $now - $lastSample -gt 3000) -or (!$roster -and $now -gt 180000)) { break }
                Start-Sleep -Milliseconds 200
                continue
            }
            if ($roster -and ($own.Roster -join ',') -ne ($roster -join ',')) { break }
            $roster = $own.Roster
            $lastSample = $now
            foreach ($link in $Links) {
                foreach ($record in @(Receive-SeedeepsFrames $link $roster)) {
                    if ($record.Id -eq $own.Id) { throw 'Peer claimed the local player slot.' }
                    if (!$link.Peer) { $link.Peer = $record.Id }
                    if ($Hosting -and ($link.Peer -ne $record.Id -or
                            @($Links | Where-Object { $_.Peer -eq $record.Id }).Count -ne 1)) {
                        throw 'Duplicate or changed player slot.'
                    }
                    $record.At = $now
                    $remote[$record.Id] = $record
                }
            }
            $fresh = @($remote.Values | Where-Object { $now - $_.At -le 1500 })
            $coordinator = $null
            if ($Hosting) {
                $own.Live = $fresh.Count -eq ($Count - 1)
            } else {
                $coordinator = if ($Links[0].Peer) { $remote[$Links[0].Peer] }
                $own.Live = $coordinator -and $coordinator.Live -and ($now - $coordinator.At -le 1500)
            }
            if ($ready -and !$own.Live) { break }
            if (!$ready -and $own.Live) {
                $ready = $true
                Set-SeedeepsLobbyStatus $Lobby connected
            }
            # The host only sends its first hello once every invite has been accepted.
            if (!$Hosting -and !$coordinator) {
                Start-Sleep -Milliseconds 250
                continue
            }
            $frame = New-SeedeepsFrame $own
            foreach ($link in $Links) {
                Send-SeedeepsFrame $link $frame
                if ($Hosting -and $own.Live) {
                    foreach ($record in $fresh) {
                        if ($record.Id -eq $link.Peer -or !$record.Live) { continue }
                        $forward = New-SeedeepsFrame $record
                        Send-SeedeepsFrame $link $forward
                    }
                }
            }
            if ($own.Live) {
                $rows = foreach ($record in $fresh) {
                    if (!$record.Live) { continue }
                    $fields = $record.Values | ForEach-Object {
                        if ([double]::IsNaN($_)) { '-' } else { $_.ToString('G17', [Globalization.CultureInfo]::InvariantCulture) }
                    }
                    "$($record.Id) $($fields -join ' ')"
                }
                try { [IO.File]::WriteAllText($peer, "$token $expiry`n$($rows -join "`n")`n") }
                catch [IO.IOException] { }
            }
            Start-Sleep -Milliseconds 250
        }
        Set-SeedeepsLobbyStatus $Lobby cancelled
    } finally {
        foreach ($path in @($request, $sample, $peer)) {
            try { [IO.File]::Delete($path) } catch [IO.IOException] { }
        }
    }
}
