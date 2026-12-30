#requires -Version 5.1

param([switch]$Offline)

$ErrorActionPreference = 'Stop'
$payload = Join-Path $PSScriptRoot 'LimakuuDpsMeter'
$importOnly = $MyInvocation.InvocationName -eq '.'

function Assert-DpsMeterDirectory([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($item -and (!$item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
        throw "Expected an ordinary folder at $Path."
    }
}

function Copy-DpsMeterPayload([string]$Source, [string]$Destination) {
    $manifest = Join-Path (Split-Path -Parent $Source) 'dps-meter-package.json'
    $entries = ConvertFrom-Json -InputObject (Get-Content -LiteralPath $manifest -Raw)
    if (!$entries.Count) { throw 'The package manifest is empty.' }
    foreach ($entry in $entries) {
        if ($entry.path -cnotmatch '\A(?:enabled\.txt|LICENSE\.txt|Scripts/(?:[a-z0-9_]+\.lua|dps-meter-steam\.dll))\z' -or
            $entry.sha256 -cnotmatch '\A[a-f0-9]{64}\z') { throw 'Invalid package manifest entry.' }
        $from = Join-Path $Source $entry.path
        Assert-DpsMeterDirectory (Split-Path -Parent $from)
        $item = Get-Item -LiteralPath $from -Force
        if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Invalid package file $($entry.path)."
        }
        $to = Join-Path $Destination $entry.path
        [IO.Directory]::CreateDirectory((Split-Path -Parent $to)) | Out-Null
        [IO.File]::Copy($from, $to)
        if ((Get-FileHash -LiteralPath $to -Algorithm SHA256).Hash -ne $entry.sha256) {
            throw "Package file failed verification: $($entry.path). Extract a fresh ZIP."
        }
    }
    foreach ($required in @('enabled.txt', 'LICENSE.txt', 'Scripts/main.lua', 'Scripts/dps-meter-steam.dll',
            'Scripts/dps_meter_stats.lua', 'Scripts/dps_meter_sync.lua', 'Scripts/dps_meter_lobby.lua',
            'Scripts/dps_meter_party.lua', 'Scripts/dps_meter_steam.lua')) {
        if (![IO.File]::Exists((Join-Path $Destination $required))) { throw "The dps-meter package is missing $required." }
    }
}

function Save-VerifiedArchive([string]$Path, [string]$Local, [string]$Uri, [string]$Sha256, [bool]$AllowDownloads) {
    if ($Local) {
        [IO.File]::Copy($Local, $Path)
    } elseif ($AllowDownloads) {
        Write-Host "Downloading $([IO.Path]::GetFileName($Uri)) from its official release..."
        Invoke-WebRequest -Uri $Uri -OutFile $Path -UseBasicParsing -TimeoutSec 120 -ErrorAction Stop
    } else {
        throw "Place $([IO.Path]::GetFileName($Uri)) next to the helper or run it with downloads enabled."
    }
    if ((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -ne $Sha256) {
        throw "$([IO.Path]::GetFileName($Uri)) failed SHA-256 verification."
    }
}

function Initialize-DpsMeterLoader([string]$Stage, [string]$Local, [bool]$AllowDownloads) {
    $archive = Join-Path $Stage 'UE4SS_v4.0.0.zip'
    Save-VerifiedArchive $archive $Local `
        'https://github.com/UE4SS-RE/RE-UE4SS/releases/download/v4.0.0/UE4SS_v4.0.0.zip' `
        '251AD0D1381A241750E036F5918CBF2B5D7EC58EBC608CB2DD09D459D0C81E45' $AllowDownloads
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::OpenRead($archive)
    try {
        # The base loader works with the dps-meter folder alone.
        foreach ($name in @('ue4ss/UE4SS.dll', 'ue4ss/UE4SS-settings.ini', 'ue4ss/LICENSE', 'dwmapi.dll')) {
            $entry = $zip.GetEntry($name)
            if (!$entry) { throw "UE4SS is missing $name." }
            $file = Join-Path $Stage $name
            [IO.Directory]::CreateDirectory((Split-Path -Parent $file)) | Out-Null
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $file, $false)
            $name
        }
    } finally {
        $zip.Dispose()
        [IO.File]::Delete($archive)
    }
}

function Get-DpsMeterCleanupItem([string]$Path, [switch]$Directory) {
    try { $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop }
    catch [System.Management.Automation.ItemNotFoundException] { return }
    catch { Write-Warning "Could not check legacy path $Path. $($_.Exception.Message)"; return }
    if ($item.PSIsContainer -ne [bool]$Directory -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        Write-Warning "Skipped legacy path $Path. Cleanup requires an ordinary file or folder of the expected kind."
        return
    }
    $item
}

function Remove-DpsMeterEmptyDirectory([string]$Path) {
    try {
        if (![IO.Directory]::GetFileSystemEntries($Path).Length) { [IO.Directory]::Delete($Path) }
    } catch { Write-Warning "Could not clean up legacy folder $Path. $($_.Exception.Message)" }
}

function Remove-DpsMeterLegacyFiles([string]$Path, [string[]]$Names) {
    if (!(Get-DpsMeterCleanupItem $Path -Directory)) { return }
    foreach ($name in $Names) {
        $file = Join-Path $Path $name
        if (Get-DpsMeterCleanupItem $file) {
            try { Remove-Item -LiteralPath $file -Force }
            catch { Write-Warning "Could not remove legacy file $file. $($_.Exception.Message)" }
        }
    }
    Remove-DpsMeterEmptyDirectory $Path
}

function Remove-DpsMeterLegacyFootprint([string]$LocalData, [string[]]$BackupRoots) {
    $bridgeFiles = @('pair-action.txt', 'pair-action.txt.next', 'pair-state.txt', 'pair-state.txt.next',
        'pair-consent.txt', 'pair-companion.lock', 'sync-request.txt', 'sync-request.txt.next',
        'sync-sample.txt', 'sync-peer.txt', 'sync-peer.txt.next')
    $companionFiles = @('dps-meter-dependency.ps1', 'dps-meter-lobby.ps1', 'dps-meter-transport.ps1',
        'seedeeps-dependency.ps1', 'seedeeps-lobby.ps1', 'seedeeps-transport.ps1', 'start-pairing.ps1',
        'start-companion.vbs', 'dps-meter-launcher.dll', 'wormhole-rs.exe')

    if ($LocalData -and (Get-DpsMeterCleanupItem $LocalData -Directory)) {
        $localLimakuu = Join-Path $LocalData 'Limakuu'
        if (Get-DpsMeterCleanupItem $localLimakuu -Directory) {
            foreach ($name in @('dps-meter', 'seedeeps')) {
                Remove-DpsMeterLegacyFiles (Join-Path $localLimakuu $name) $bridgeFiles
            }
        }
    }

    foreach ($root in $BackupRoots) {
        if (!(Get-DpsMeterCleanupItem $root -Directory)) { continue }
        foreach ($transaction in Get-ChildItem -LiteralPath $root -Force -Directory) {
            if ($transaction.Name -cnotmatch '\A[a-f0-9]{32}\z' -or
                !(Get-DpsMeterCleanupItem $transaction.FullName -Directory)) { continue }
            $staged = Join-Path $transaction.FullName 'staged'
            $hasStaging = Get-DpsMeterCleanupItem $staged -Directory
            $savedFolders = @('LimakuuDpsMeter', 'LimakuuSeedeeps')
            if ($hasStaging) { $savedFolders += 'staged/mod' }
            foreach ($name in $savedFolders) {
                $saved = Join-Path $transaction.FullName $name
                if (!(Get-DpsMeterCleanupItem $saved -Directory)) { continue }
                Remove-DpsMeterLegacyFiles (Join-Path $saved 'Companion') $companionFiles
                Remove-DpsMeterLegacyFiles (Join-Path $saved 'Scripts') $bridgeFiles
                if ($name -eq 'staged/mod') { Remove-DpsMeterLegacyFiles $saved @('wormhole.tgz') }
                else { Remove-DpsMeterEmptyDirectory $saved }
            }
            if ($hasStaging) { Remove-DpsMeterEmptyDirectory $staged }
            Remove-DpsMeterEmptyDirectory $transaction.FullName
        }
    }
}

function Set-DpsMeterInstallation(
    [string]$Win64, [ValidateSet('install','update','uninstall')][string]$Action,
    [string]$Source, [string]$LocalLoader, [switch]$AllowDownloads,
    [string]$LocalData = [Environment]::GetFolderPath('LocalApplicationData')
) {
    if (Get-Process -Name 'swords-Win64-Shipping' -ErrorAction SilentlyContinue) { throw 'Close Goobies 2 first.' }
    $win64Path = (Resolve-Path -LiteralPath $Win64).ProviderPath
    $ue4ss = Join-Path $win64Path 'ue4ss'
    $mods = Join-Path $ue4ss 'Mods'
    $target = Join-Path $mods 'LimakuuDpsMeter'
    $legacy = Join-Path $mods 'LimakuuSeedeeps'
    $backups = Join-Path $ue4ss 'dps-meter-backups'
    $legacyBackups = Join-Path $ue4ss 'seedeeps-backups'
    foreach ($path in @($win64Path, $ue4ss, $mods, $target, $legacy, $backups)) { Assert-DpsMeterDirectory $path }

    if ($Action -eq 'uninstall' -and ![IO.Directory]::Exists($ue4ss)) {
        Remove-DpsMeterLegacyFootprint $LocalData @()
        Write-Host 'DPS Meter is uninstalled.'
        return
    }
    [IO.Directory]::CreateDirectory($backups) | Out-Null
    $lock = Join-Path $backups 'installer.lock'
    $lockItem = Get-Item -LiteralPath $lock -Force -ErrorAction SilentlyContinue
    if ($lockItem -and ($lockItem.PSIsContainer -or ($lockItem.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
        throw "Expected an ordinary setup lock at $lock."
    }
    $lease = [IO.File]::Open($lock, 'OpenOrCreate', 'ReadWrite', 'None')
    $transaction = Join-Path $backups ([Guid]::NewGuid().ToString('N'))
    $stage = Join-Path $transaction 'staged'
    $loaderStage = Join-Path $stage 'loader'
    $loaderFiles = @()
    $installedLoaderFiles = @()
    $savedInstallations = @()
    try {
        $installed = @(@($target, $legacy) | Where-Object { [IO.Directory]::Exists($_) })
        if ($Action -eq 'install' -and $installed.Count) { throw 'DPS Meter or its earlier beta is already installed. Choose Update.' }
        if ($Action -eq 'update' -and !$installed.Count) { throw 'DPS Meter is not installed. Choose Install.' }
        if ($Action -ne 'uninstall') {
            Assert-DpsMeterDirectory $Source
            $modStage = Join-Path $stage 'mod'
            Copy-DpsMeterPayload $Source $modStage
            $loader = Test-Path -LiteralPath (Join-Path $ue4ss 'UE4SS.dll') -PathType Leaf
            $proxy = Test-Path -LiteralPath (Join-Path $win64Path 'dwmapi.dll') -PathType Leaf
            if (!$loader -or !$proxy) {
                if ($loader -or $proxy -or (Test-Path -LiteralPath (Join-Path $win64Path 'UE4SS.dll'))) {
                    throw 'An incomplete or older UE4SS installation is present. Repair it before continuing.'
                }
                [IO.Directory]::CreateDirectory($loaderStage) | Out-Null
                $loaderFiles = @(Initialize-DpsMeterLoader $loaderStage $LocalLoader ([bool]$AllowDownloads))
            } else {
                # The bridge uses the C++ exports of this exact Windows x64 build.
                # Leave both the shared loader and the active mod intact on mismatch.
                $hash = Get-FileHash -LiteralPath (Join-Path $ue4ss 'UE4SS.dll') -Algorithm SHA256
                if ($hash.Hash -ne '3843D81A8280096B0DE3C750EEBF15507E374C250DC551CBF07E7BE7ACC1E2BA') {
                    throw 'DPS Meter requires the official UE4SS v4.0.0 release build. Setup left your existing loader and mods in place.'
                }
            }
        }
        if (Get-Process -Name 'swords-Win64-Shipping' -ErrorAction SilentlyContinue) {
            throw 'Goobies 2 started while the installation was being prepared. Close it and try again.'
        }
        if ($Action -ne 'uninstall') { [IO.Directory]::CreateDirectory($mods) | Out-Null }
        if ($installed.Count) { [IO.Directory]::CreateDirectory($transaction) | Out-Null }
        try {
            foreach ($existing in $installed) {
                $backup = Join-Path $transaction (Split-Path -Leaf $existing)
                [IO.Directory]::Move($existing, $backup)
                $savedInstallations += @{ Original = $existing; Backup = $backup }
            }
            foreach ($file in $loaderFiles) {
                $destination = Join-Path $win64Path $file
                if ($file -in @('ue4ss/UE4SS-settings.ini', 'ue4ss/LICENSE') -and
                    (Test-Path -LiteralPath $destination -PathType Leaf)) { continue }
                [IO.File]::Move((Join-Path $loaderStage $file), $destination)
                $installedLoaderFiles += $destination
            }
            if ($Action -ne 'uninstall') { [IO.Directory]::Move($modStage, $target) }
        } catch {
            $failure = $_
            foreach ($saved in $savedInstallations) {
                try { [IO.Directory]::Move($saved.Backup, $saved.Original) }
                catch { Write-Warning "Rollback could not restore $($saved.Original). Previous files are at $($saved.Backup)." }
            }
            foreach ($file in $installedLoaderFiles) {
                try { [IO.File]::Delete($file) }
                catch { Write-Warning "Rollback could not remove the newly installed file $file." }
            }
            throw $failure
        }
        if ($Action -ne 'install') {
            try { Remove-DpsMeterLegacyFootprint $LocalData @($backups, $legacyBackups) }
            catch { Write-Warning "Could not finish legacy cleanup. $($_.Exception.Message)" }
        }
        foreach ($saved in $savedInstallations) {
            if ([IO.Directory]::Exists($saved.Backup)) { Write-Host "Previous mod files saved at $($saved.Backup)" }
        }
        if ($Action -eq 'uninstall') { Write-Host 'DPS Meter is uninstalled.' }
        else { Write-Host 'DPS Meter will load when you next launch Goobies 2.' }
    } finally {
        try {
            if ([IO.Directory]::Exists($stage)) {
                $resolved = (Resolve-Path -LiteralPath $stage).ProviderPath
                if ($resolved -eq [IO.Path]::GetFullPath($stage) -and (Split-Path -Parent $resolved) -eq $transaction) {
                    [IO.Directory]::Delete($resolved, $true)
                }
            }
            if ([IO.Directory]::Exists($transaction) -and ![IO.Directory]::GetFileSystemEntries($transaction).Length) {
                [IO.Directory]::Delete($transaction)
            }
        } finally { $lease.Dispose() }
    }
}

try {
    $helper = Join-Path $PSScriptRoot 'dps-meter-paths.ps1'
    if (!(Test-Path -LiteralPath $helper -PathType Leaf)) {
        throw "Missing $helper. Extract the entire dps-meter ZIP and run setup from that folder."
    }
    . $helper
    if ($importOnly) { return }

    $win64 = Find-GoobiesWin64
    if (!$win64) { return }
    do {
        Write-Host "`n1  Install`n2  Update`n3  Uninstall`nQ  Quit"
        $choice = Read-Host 'Choose an option'
        $action = @{ '1' = 'install'; '2' = 'update'; '3' = 'uninstall' }[$choice]
        if (!$action) { continue }
        try {
            $localLoader = Join-Path $PSScriptRoot 'UE4SS_v4.0.0.zip'
            if (!(Test-Path -LiteralPath $localLoader -PathType Leaf)) { $localLoader = $null }
            Set-DpsMeterInstallation $win64 $action $payload $localLoader -AllowDownloads:(!$Offline)
        } catch { Write-Host $_.Exception.Message }
    } while ($choice -ne 'q')
} catch {
    if ($importOnly) { throw }
    Write-Host "dps-meter setup failed: $($_.Exception.Message)"
    try { Read-Host 'Press Enter to close' | Out-Null }
    finally { exit 1 }
}
