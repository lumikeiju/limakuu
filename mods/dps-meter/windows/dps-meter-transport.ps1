#requires -Version 5.1

# Frame layout: version, flags, roster size, sender, three sorted player IDs, and three counters.
$script:dpsMeterFrameSize = 48
$script:dpsMeterFrameMagic = 0x32504353
$script:dpsMeterPauseLimitSeconds = 30

function Test-DpsMeterMac([byte[]]$Actual, [byte[]]$Expected) {
    if ($Actual.Length -ne $Expected.Length) { return $false }
    $difference = 0
    for ($index = 0; $index -lt $Expected.Length; $index++) {
        $difference = $difference -bor ($Actual[$index] -bxor $Expected[$index])
    }
    return $difference -eq 0
}

function Get-DpsMeterFrameMac([byte[]]$Key, [bool]$Hosting, [long]$Sequence, [byte[]]$Frame) {
    $hmac = [Security.Cryptography.HMACSHA256]::new($Key)
    try {
        return ,$hmac.ComputeHash([byte[]](@([byte]$Hosting) + [BitConverter]::GetBytes($Sequence) + $Frame))
    } finally { $hmac.Dispose() }
}

function Send-DpsMeterFrame($Link, [byte[]]$Frame) {
    # A link authenticates each direction and sequence independently.
    $mac = Get-DpsMeterFrameMac $Link.Key $Link.Hosting $Link.Sent $Frame
    $bytes = [byte[]]($Frame + $mac)
    $Link.Stream.Write($bytes, 0, $bytes.Length)
    $Link.Sent++
}

function ConvertTo-DpsMeterValue([string]$Field, [int]$Index) {
    $number = 0.0
    if ($Field -ne '-' -and [double]::TryParse($Field, [Globalization.NumberStyles]::Float,
            [Globalization.CultureInfo]::InvariantCulture, [ref]$number) -and $number -ge 0 -and
            ![double]::IsInfinity($number) -and ($Index -eq 1 -or $number -eq [Math]::Floor($number))) {
        return $number
    }
    return [double]::NaN
}

function Read-DpsMeterSample([string]$Path, [string]$Token, [int]$Count) {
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
            ConvertTo-DpsMeterValue $Matches[($index + 3)] $index
        })
    }
}

function New-DpsMeterFrame($Sample) {
    $frame = [byte[]]::new($script:dpsMeterFrameSize)
    [BitConverter]::GetBytes($script:dpsMeterFrameMagic).CopyTo($frame, 0)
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

function Read-DpsMeterFrame([byte[]]$Frame, [int[]]$Roster) {
    if ($Frame.Length -ne $script:dpsMeterFrameSize -or
        [BitConverter]::ToInt32($Frame, 0) -ne $script:dpsMeterFrameMagic -or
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

function Get-DpsMeterConsent([string]$Scripts, $Lobby, [int]$Count, [bool]$Hosting) {
    $path = Join-Path $Scripts 'pair-consent.txt'
    $now = [DateTime]::UtcNow
    try {
        $file = [IO.FileInfo]::new($path)
        $role = if ($Hosting) { 'host' } else { 'guest' }
        if (!$file.Exists -or $file.Length -gt 48 -or
            $file.LastWriteTimeUtc -lt $now.AddSeconds(-$script:dpsMeterPauseLimitSeconds)) {
            return 'ended'
        }
        $value = [IO.File]::ReadAllText($path).TrimEnd("`r", "`n")
        if ($value -ceq "$($Lobby.Token) $Count $role") {
            if ($file.LastWriteTimeUtc -lt $now.AddSeconds(-3)) { return 'paused' }
            $Lobby.LastConsent = $now
            return 'active'
        }
        if ($value) { return 'ended' }
    } catch [IO.IOException] { }
    # A read can overlap a game write. Keep the pairing, but skip stats until consent is readable again.
    if ($Lobby.LastConsent -and $Lobby.LastConsent -ge $now.AddSeconds(-1)) { return 'paused' }
    return 'ended'
}

function Assert-DpsMeterLink($Link) {
    if ($Link.Child.HasExited -or ($Link.Connection.Client.Poll(0, [Net.Sockets.SelectMode]::SelectRead) -and
            !$Link.Connection.Available)) { throw 'A teammate disconnected.' }
}

function Receive-DpsMeterFrames($Link, [int[]]$Roster) {
    foreach ($reader in $Link.Readers) {
        Update-DpsMeterPairReader $reader
        $reader.Text = ''
    }
    # Bound per-tick work even if a peer sends continuously.
    for ($reads = 0; $reads -lt 8 -and $Link.Stream.DataAvailable; $reads++) {
        $used = $Link.Stream.Read($Link.Buffer, $Link.Used, $Link.Buffer.Length - $Link.Used)
        if (!$used) { throw 'A teammate disconnected.' }
        $Link.Used += $used
        if ($Link.Used -eq $Link.Buffer.Length) {
            $Link.Used = 0
            $frame = [byte[]]$Link.Buffer[0..($script:dpsMeterFrameSize - 1)]
            $actual = [byte[]]$Link.Buffer[$script:dpsMeterFrameSize..($Link.Buffer.Length - 1)]
            $expected = Get-DpsMeterFrameMac $Link.Key (!$Link.Hosting) $Link.Received $frame
            if (!(Test-DpsMeterMac $actual $expected)) { throw 'Pairing frame authentication failed.' }
            $Link.Received++
            Read-DpsMeterFrame $frame $Roster
        }
    }
}

function Update-DpsMeterPeerReadings([array]$Links, [int[]]$Roster, [int]$LocalId, [bool]$Hosting,
        [long]$ReceivedAt, [hashtable]$Readings) {
    foreach ($link in $Links) {
        foreach ($record in @(Receive-DpsMeterFrames $link $Roster)) {
            if ($record.Id -eq $LocalId) { throw 'Peer claimed the local player slot.' }
            if (!$link.Peer) { $link.Peer = $record.Id }
            if ($Hosting -and ($link.Peer -ne $record.Id -or
                    @($Links | Where-Object { $_.Peer -eq $record.Id }).Count -ne 1)) {
                throw 'Duplicate or changed player slot.'
            }
            $record.At = $ReceivedAt
            $Readings[$record.Id] = $record
        }
    }
}

function Clear-DpsMeterPeerSnapshot([string]$Path) {
    try {
        [IO.File]::Delete($Path)
        return $true
    } catch [IO.IOException] {
        # Retry on the next tick if the game still has the snapshot open.
        return $false
    }
}

function Invoke-DpsMeterRoom([array]$Links, [string]$Scripts, $Game, $Lobby, [int]$Count, [bool]$Hosting) {
    $request = Join-Path $Scripts 'sync-request.txt'
    $sample = Join-Path $Scripts 'sync-sample.txt'
    $peer = Join-Path $Scripts 'sync-peer.txt'
    $token = ConvertTo-DpsMeterHex (New-DpsMeterSecret 16)
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $remote = @{}
    $roster = $null
    $localId = $null
    $peerPublished = $false
    $firstLocalSampleAt = $null
    $lastLocalSampleAt = 0
    $lastLiveAt = $null
    $initialWaitMs = 180000
    $recoveryWaitMs = 1000 * $script:dpsMeterPauseLimitSeconds
    Set-DpsMeterLobbyStatus $Lobby pending
    try {
        while (!$Game.HasExited) {
            $action = Update-DpsMeterLobby $Lobby
            if ($action.Name -eq 'cancel') { break }
            $consent = Get-DpsMeterConsent $Scripts $Lobby $Count $Hosting
            if ($consent -eq 'ended') {
                Set-DpsMeterLobbyStatus $Lobby cancelled 'consent-ended'
                return
            }
            foreach ($link in $Links) { Assert-DpsMeterLink $link }
            $now = $timer.ElapsedMilliseconds
            $expiry = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() + 2
            $null = Write-DpsMeterSnapshot $request "$token $expiry $Count`n"
            $own = if ($consent -eq 'active') { Read-DpsMeterSample $sample $token $Count }
            if ($own) {
                if ($roster -and ($own.Id -ne $localId -or ($own.Roster -join ',') -ne ($roster -join ','))) {
                    Set-DpsMeterLobbyStatus $Lobby failed 'roster-changed'
                    return
                }
                $roster = $own.Roster
                $localId = $own.Id
                if ($null -eq $firstLocalSampleAt) { $firstLocalSampleAt = $now }
                $lastLocalSampleAt = $now
            }
            if ($roster) {
                Update-DpsMeterPeerReadings $Links $roster $localId $Hosting $now $remote
            }
            if (!$own) {
                if ($peerPublished) { $peerPublished = !(Clear-DpsMeterPeerSnapshot $peer) }
                $localWaitMs = if ($roster) { $recoveryWaitMs } else { $initialWaitMs }
                if ($now - $lastLocalSampleAt -gt $localWaitMs) {
                    Set-DpsMeterLobbyStatus $Lobby failed 'local-sample-timeout'
                    return
                }
                if ($now - $lastLocalSampleAt -gt 3000 -and ($roster -or $consent -eq 'paused') -and $Lobby.Status -ne 'paused') {
                    Set-DpsMeterLobbyStatus $Lobby paused
                } elseif (!$roster -and $consent -eq 'active' -and $Lobby.Status -eq 'paused') {
                    Set-DpsMeterLobbyStatus $Lobby pending
                }
                Start-Sleep -Milliseconds 200
                continue
            }
            $fresh = @($remote.Values | Where-Object { $now - $_.At -le 1500 })
            $coordinator = $null
            if ($Hosting) {
                $own.Live = $fresh.Count -eq ($Count - 1)
            } else {
                $coordinator = if ($Links[0].Peer) { $remote[$Links[0].Peer] }
                $own.Live = $coordinator -and $coordinator.Live -and ($now - $coordinator.At -le 1500)
            }
            if ($own.Live) {
                $lastLiveAt = $now
                $status = 'connected'
            } elseif ($null -eq $lastLiveAt) {
                if ($now - $firstLocalSampleAt -gt $initialWaitMs) {
                    Set-DpsMeterLobbyStatus $Lobby failed 'peer-start-timeout'
                    return
                }
                $status = 'sampled'
            } else {
                if ($now - $lastLiveAt -gt $recoveryWaitMs) {
                    Set-DpsMeterLobbyStatus $Lobby failed 'peer-sample-timeout'
                    return
                }
                $status = 'paused'
            }
            if ($Lobby.Status -ne $status) { Set-DpsMeterLobbyStatus $Lobby $status }
            # The host only sends its first hello once every invite has been accepted.
            if (!$Hosting -and !$coordinator) {
                Start-Sleep -Milliseconds 250
                continue
            }
            $frame = New-DpsMeterFrame $own
            foreach ($link in $Links) {
                Send-DpsMeterFrame $link $frame
                if ($Hosting -and $own.Live) {
                    foreach ($record in $fresh) {
                        if ($record.Id -eq $link.Peer -or !$record.Live) { continue }
                        $forward = New-DpsMeterFrame $record
                        Send-DpsMeterFrame $link $forward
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
                if (Write-DpsMeterSnapshot $peer "$token $expiry`n$($rows -join "`n")`n") { $peerPublished = $true }
            } elseif ($peerPublished) {
                $peerPublished = !(Clear-DpsMeterPeerSnapshot $peer)
            }
            Start-Sleep -Milliseconds 250
        }
        Set-DpsMeterLobbyStatus $Lobby cancelled
    } finally {
        foreach ($path in @($request, ($request + '.next'), $sample, $peer, ($peer + '.next'))) {
            try { [IO.File]::Delete($path) } catch [IO.IOException] { }
        }
    }
}
