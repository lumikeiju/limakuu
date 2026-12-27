#requires -Version 5.1

param([ValidateSet(2, 3)][int]$Count = 3, [string]$Lua)

$ErrorActionPreference = 'Stop'
$sidecar = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../windows')).Path
. (Join-Path $sidecar 'dps-meter-transport.ps1')
if ($Lua) { $Lua = (Get-Command $Lua -CommandType Application).Source }
$luaFixture = Join-Path $PSScriptRoot 'sync_game_fixture.lua'

$sample = @{ Id = 21; Roster = [int[]]@(20, 21, 22); Live = $false; Values = @(62, 75, 4) }
$hello = New-DpsMeterFrame $sample
$parsed = Read-DpsMeterFrame $hello @(20, 21, 22)
if ($parsed.Live -or ![double]::IsNaN($parsed.Values[0])) { throw 'A hello included stats.' }
$sample.Live = $true
$record = Read-DpsMeterFrame (New-DpsMeterFrame $sample) @(20, 21, 22)
if ($record.Id -ne 21 -or $record.Values[1] -ne 75) { throw 'Frame decoding failed.' }
$rejected = $false
try { Read-DpsMeterFrame $hello @(20, 21, 23) } catch { $rejected = $true }
if (!$rejected) { throw 'Mismatched game roster accepted.' }
$sample.Roster = [int[]]@(20, 21)
$record = Read-DpsMeterFrame (New-DpsMeterFrame $sample) @(20, 21)
if ($record.Roster.Length -ne 2 -or $record.Values[2] -ne 4) { throw 'Two-player frame decoding failed.' }
$key = [byte[]](1..32)
$mac = Get-DpsMeterFrameMac $key $true 0 $hello
if ((Test-DpsMeterMac $mac (Get-DpsMeterFrameMac $key $false 0 $hello)) -or
    (Test-DpsMeterMac $mac (Get-DpsMeterFrameMac $key $true 1 $hello))) {
    throw 'MAC does not bind direction and sequence.'
}

$fixture = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('dps-meter-room-' + [Guid]::NewGuid())))
$hostSockets = @()
$jobs = @()
try {
    $lease = Join-Path $fixture.FullName 'pair-consent.txt'
    $consentLobby = @{ Token = 'b' * 32 }
    [IO.File]::WriteAllText($lease, "$($consentLobby.Token) 3 host`n")
    if ((Get-DpsMeterConsent $fixture.FullName $consentLobby 3 $true) -ne 'active') {
        throw 'Fresh consent was not accepted.'
    }
    [IO.File]::SetLastWriteTimeUtc($lease, [DateTime]::UtcNow.AddSeconds(-5))
    if ((Get-DpsMeterConsent $fixture.FullName $consentLobby 3 $true) -ne 'paused' -or
        (Get-DpsMeterConsent $fixture.FullName $consentLobby 3 $false) -ne 'ended') {
        throw 'Only a matching, briefly stalled consent lease may pause.'
    }
    [IO.File]::SetLastWriteTimeUtc($lease, [DateTime]::UtcNow.AddSeconds(-31))
    if ((Get-DpsMeterConsent $fixture.FullName $consentLobby 3 $true) -ne 'ended') {
        throw 'Expired consent kept the pairing open.'
    }
    # A reconnect can leave the same roster while changing which slot is locally controlled.
    [IO.File]::SetLastWriteTimeUtc($lease, [DateTime]::UtcNow)
    & {
        . (Join-Path $sidecar 'dps-meter-lobby.ps1')
        function Read-DpsMeterSample($Path, $Token, $Count) {
            $localId = if ($consentLobby.Status -eq 'pending') { 20 } else { 21 }
            return @{ Id = $localId; Roster = [int[]]@(20, 21, 22); Live = $false; Values = @(0, 0, 0) }
        }
        $consentLobby.State = Join-Path $fixture.FullName 'pair-state.txt'
        $consentLobby.Action = Join-Path $fixture.FullName 'pair-action.txt'
        $consentLobby.Revision = 0
        Invoke-DpsMeterRoom @() $fixture.FullName @{ HasExited = $false } $consentLobby 3 $true
        if ($consentLobby.Status -ne 'failed' -or $consentLobby.Code -ne 'roster-changed') {
            throw 'A changed local slot reused the existing pairing.'
        }
        [IO.File]::Delete($consentLobby.State)
        [IO.File]::Delete($consentLobby.State + '.next')
    }
    $ports = @(1..2 | ForEach-Object {
        $server = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
        $server.Start()
        $hostSockets += $server
        $server.LocalEndpoint.Port
    })
    foreach ($socket in $hostSockets) { $socket.Stop() }
    $players = 0..($Count - 1)
    $ids = ($players | ForEach-Object { $_ + 20 }) -join ','
    $dirs = @($players | ForEach-Object { [IO.Directory]::CreateDirectory((Join-Path $fixture.FullName "$($_ + 20)")).FullName })
    foreach ($index in $players) {
        $dir = $dirs[$index]
        $hosting = $index -eq 0
        $job = Start-Job -ArgumentList $sidecar, $dir, $hosting, $ports[0], $ports[1], $Count -ScriptBlock {
            param($Sidecar, $Dir, $Hosting, $First, $Second, $Count)
            $ErrorActionPreference = 'Stop'
            . (Join-Path $Sidecar 'dps-meter-transport.ps1')
            . (Join-Path $Sidecar 'dps-meter-lobby.ps1')
            $ports = if ($Count -eq 2) { @($First) } elseif ($Hosting) { @($First, $Second) }
            elseif ($Dir.EndsWith('21')) { @($First) } else { @($Second) }
            $links = @()
            try {
                foreach ($port in $ports) {
                    if ($Hosting) {
                        $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, ($port + 0))
                        $listener.Start()
                        try { $connection = $listener.AcceptTcpClient() } finally { $listener.Stop() }
                    } else {
                        $connection = [Net.Sockets.TcpClient]::new()
                        for ($attempt = 0; !$connection.Connected -and $attempt -lt 100; $attempt++) {
                            try { $connection.Connect([Net.IPAddress]::Loopback, $port) }
                            catch [Net.Sockets.SocketException] { Start-Sleep -Milliseconds 50 }
                        }
                        if (!$connection.Connected) { throw 'Test link did not connect.' }
                    }
                    $stream = $connection.GetStream()
                    $linkKey = Confirm-DpsMeterPeer $stream ([byte[]](1..16)) $Hosting
                    $links += @{
                        Connection = $connection; Stream = $stream; Readers = @()
                        Child = @{ HasExited = $false }; Key = $linkKey; Hosting = $Hosting
                        Sent = 0L; Received = 0L; Buffer = [byte[]]::new($script:dpsMeterFrameSize + 32); Used = 0
                    }
                }
                $lobby = @{
                    Token = 'b' * 32; Sequence = 0L; Revision = 0
                    State = Join-Path $Dir 'pair-state.txt'; Action = Join-Path $Dir 'pair-action.txt'
                    Status = 'idle'; Code = '-'
                }
                Invoke-DpsMeterRoom $links $Dir @{ HasExited = $false } $lobby $Count $Hosting
            } finally {
                foreach ($link in $links) { $link.Connection.Dispose() }
            }
        }
        $jobs += $job

    }

    $pauseStarted = $null
    $resumed = $false
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while ($clock.Elapsed.TotalSeconds -lt 24) {
        $stopped = @($jobs | Where-Object { $_.State -in @('Completed', 'Failed', 'Stopped') })
        if ($stopped.Count) { Receive-Job $stopped; throw 'A test room closed before consent was withdrawn.' }
        $elapsed = $clock.Elapsed.TotalSeconds
        $pausing = $null -ne $pauseStarted -and $elapsed - $pauseStarted -lt 8
        $chosen = if ($elapsed -lt 4 -or $pausing) { 0..($Count - 2) } else { $players }
        $displayed = @{}
        foreach ($index in $players) {
            if ($pausing -and $index -eq $players[-1]) { continue }
            $dir = $dirs[$index]
            $role = if ($index -eq 0) { 'host' } else { 'guest' }
            try { [IO.File]::WriteAllText((Join-Path $dir 'pair-consent.txt'), "$('b' * 32) $Count $role`n") }
            catch [IO.IOException] { continue }
            $request = Join-Path $dir 'sync-request.txt'
            if ($index -in $chosen -and [IO.File]::Exists($request)) {
                if ($Lua) {
                    $displayed[$index] = & $Lua $luaFixture $dir $Count $index
                    if ($LASTEXITCODE) { throw 'Lua bridge fixture failed.' }
                    continue
                }
                try { $requestText = [IO.File]::ReadAllText($request) }
                catch [IO.IOException] { continue }
                if ($requestText -match '^([a-f0-9]{32}) ') {
                    $id = $index + 20
                    try {
                        [IO.File]::WriteAllText((Join-Path $dir 'sync-sample.txt'), "$($Matches[1]) $id $ids $id $($id * 2) $index`n")
                    } catch [IO.IOException] { continue }
                }
            }
        }

        $results = foreach ($index in $players) {
            $path = Join-Path $dirs[$index] 'sync-peer.txt'
            if ([IO.File]::Exists($path)) {
                if ($null -eq $pauseStarted -and $chosen.Count -lt $Count) { throw 'Stats were published before everyone opted in.' }
                try { $text = [IO.File]::ReadAllText($path) }
                catch [IO.IOException] { continue }
                # Let the last valid local sample, peer frame, and HUD snapshot expire in sequence.
                if ($pausing -and $elapsed - $pauseStarted -ge 6.5) {
                    if ($text -match '\A[a-f0-9]{32} (\d+)\r?\n' -and
                        [long]$Matches[1] -ge [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) {
                        throw 'Fresh peer stats were published while a guest was paused.'
                    }
                }
                $expected = @($players | Where-Object { $_ -ne $index })
                if ($Lua -and $displayed[$index] -ne ($Count - 1)) { continue }
                if ($text -match '\A[a-f0-9]{32} (\d+)\r?\n' -and
                    [long]$Matches[1] -ge [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() -and
                    @($expected | Where-Object {
                        $kills = if ($Lua) { 0 } else { $_ }
                        $text -match "(?m)^$($_ + 20) $($_ + 20) $(($_ + 20) * 2) $kills\r?$"
                    }).Count -eq ($Count - 1)) { $index }
            }
        }
        if (@($results).Count -eq $Count) {
            if ($null -eq $pauseStarted) { $pauseStarted = $elapsed }
            elseif (!$pausing) { $resumed = $true; break }
        }
        Start-Sleep -Milliseconds 100
    }
    if (!$resumed) { throw 'The room did not deliver fresh stats before and after a guest paused.' }
    [IO.File]::Delete((Join-Path $dirs[1] 'pair-consent.txt'))
    if (@(Wait-Job -Job $jobs -Timeout 8).Count -ne $Count) { throw 'Withdrawing consent did not close the room.' }
    if (@(Get-ChildItem -LiteralPath $dirs -Filter 'sync-peer.txt').Count) { throw 'Peer values survived room closure.' }
    Write-Host "dps-meter $Count-player sharing, pause, recovery, and consent withdrawal tests passed"
} finally {
    foreach ($socket in $hostSockets) { $socket.Stop() }
    foreach ($job in $jobs) { Stop-Job -Job $job; Remove-Job -Job $job }
    foreach ($dir in $fixture.GetDirectories()) {
        foreach ($file in $dir.GetFiles()) { $file.Delete() }
        $dir.Delete()
    }
    [IO.File]::Delete($lease)
    [IO.File]::Delete((Join-Path $fixture.FullName 'pair-state.txt'))
    [IO.File]::Delete((Join-Path $fixture.FullName 'pair-state.txt.next'))
    $fixture.Delete()
}
