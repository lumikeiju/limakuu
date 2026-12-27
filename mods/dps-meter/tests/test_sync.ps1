#requires -Version 5.1

$ErrorActionPreference = 'Stop'
$sidecar = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../windows')).Path
. (Join-Path $sidecar 'dps-meter-transport.ps1')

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
    $ports = @(1..2 | ForEach-Object {
        $server = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
        $server.Start()
        $hostSockets += $server
        $server.LocalEndpoint.Port
    })
    foreach ($socket in $hostSockets) { $socket.Stop() }
    $dirs = @(20..22 | ForEach-Object { [IO.Directory]::CreateDirectory((Join-Path $fixture.FullName "$_")).FullName })
    foreach ($index in 0..2) {
        $dir = $dirs[$index]
        $hosting = $index -eq 0
        $job = Start-Job -ArgumentList $sidecar, $dir, $hosting, $ports[0], $ports[1] -ScriptBlock {
            param($Sidecar, $Dir, $Hosting, $First, $Second)
            $ErrorActionPreference = 'Stop'
            . (Join-Path $Sidecar 'dps-meter-transport.ps1')
            . (Join-Path $Sidecar 'dps-meter-lobby.ps1')
            $ports = if ($Hosting) { @($First, $Second) } elseif ($Dir.EndsWith('21')) { @($First) } else { @($Second) }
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
                Invoke-DpsMeterRoom $links $Dir @{ HasExited = $false } $lobby 3 $Hosting
            } finally {
                foreach ($link in $links) { $link.Connection.Dispose() }
            }
        }
        $jobs += $job

    }

    $shared = $false
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while ($clock.Elapsed.TotalSeconds -lt 16) {
        if ($jobs.State -contains 'Failed') { Receive-Job $jobs; throw 'A test room job failed.' }
        $chosen = if ($clock.Elapsed.TotalSeconds -lt 4) { 0..1 } else { 0..2 }
        foreach ($index in 0..2) {
            $dir = $dirs[$index]
            $role = if ($index -eq 0) { 'host' } else { 'guest' }
            try { [IO.File]::WriteAllText((Join-Path $dir 'pair-consent.txt'), "$('b' * 32) 3 $role`n") }
            catch [IO.IOException] { continue }
            $request = Join-Path $dir 'sync-request.txt'
            if ($index -in $chosen -and [IO.File]::Exists($request)) {
                try { $requestText = [IO.File]::ReadAllText($request) }
                catch [IO.IOException] { continue }
                if ($requestText -match '^([a-f0-9]{32}) ') {
                    $id = $index + 20
                    try {
                        [IO.File]::WriteAllText((Join-Path $dir 'sync-sample.txt'), "$($Matches[1]) $id 20,21,22 $id $($id * 2) $index`n")
                    } catch [IO.IOException] { continue }
                }
            }
        }

        $results = foreach ($index in 0..2) {
            $path = Join-Path $dirs[$index] 'sync-peer.txt'
            if ([IO.File]::Exists($path)) {
                if ($chosen.Count -lt 3) { throw 'Stats were published before all three opted in.' }
                try { $text = [IO.File]::ReadAllText($path) }
                catch [IO.IOException] { continue }
                $expected = @(0..2 | Where-Object { $_ -ne $index })
                if (@($expected | Where-Object { $text -match "(?m)^$($_ + 20) $($_ + 20) $(($_ + 20) * 2) $_\r?$" }).Count -eq 2) { $index }
            }
        }
        if (@($results).Count -eq 3) { $shared = $true; break }
        Start-Sleep -Milliseconds 100
    }
    if (!$shared) { Receive-Job $jobs; throw 'Three-player room did not deliver both peers to every player.' }
    [IO.File]::Delete((Join-Path $dirs[1] 'pair-consent.txt'))
    if (@(Wait-Job -Job $jobs -Timeout 8).Count -ne 3) { throw 'Withdrawing consent did not close the room.' }
    if (@(Get-ChildItem -LiteralPath $dirs -Filter 'sync-peer.txt').Count) { throw 'Peer values survived room closure.' }
    Write-Host 'dps-meter authenticated three-player room tests passed'
} finally {
    foreach ($socket in $hostSockets) { $socket.Stop() }
    foreach ($job in $jobs) { Stop-Job -Job $job; Remove-Job -Job $job }
    foreach ($dir in $fixture.GetDirectories()) {
        foreach ($file in $dir.GetFiles()) { $file.Delete() }
        $dir.Delete()
    }
    $fixture.Delete()
}
