#requires -Version 5.1

param([string]$LoaderArchive, [string]$Package)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
$zip = if ($Package) { (Resolve-Path -LiteralPath $Package).ProviderPath }
else { Join-Path $root 'dist/dps-meter-manual-install.zip' }
$temp = (Resolve-Path -LiteralPath (Split-Path -Parent $zip)).ProviderPath
$fixture = [IO.Directory]::CreateDirectory((Join-Path $temp ('dps-meter-install-' + [Guid]::NewGuid().ToString('N'))))
$junctions = @()

function Set-FixtureFile([string]$Path, [string]$Text = 'fixture') {
    [IO.Directory]::CreateDirectory((Split-Path -Parent $Path)) | Out-Null
    [IO.File]::WriteAllText($Path, $Text)
}

function Assert-FixtureCleanup([string[]]$Removed, [string[]]$Preserved) {
    foreach ($path in $Removed) {
        if (Test-Path -LiteralPath $path) { throw "Legacy cleanup left $path." }
    }
    foreach ($path in $Preserved) {
        if ([IO.File]::ReadAllText($path) -ne 'fixture') { throw "Legacy cleanup changed $path." }
    }
}

try {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory($zip, (Join-Path $fixture.FullName 'kit'))
    . (Join-Path $fixture.FullName 'kit/manage-dps-meter.ps1')

    $win64 = Join-Path $fixture.FullName 'Win64'
    $ue4ss = Join-Path $win64 'ue4ss'
    $mods = Join-Path $ue4ss 'Mods'
    $target = Join-Path $mods 'LimakuuDpsMeter'
    $legacy = Join-Path $mods 'LimakuuSeedeeps'
    $backups = Join-Path $ue4ss 'dps-meter-backups'
    $legacyBackups = Join-Path $ue4ss 'seedeeps-backups'
    $localData = Join-Path $fixture.FullName 'LocalAppData'
    $bridge = Join-Path $localData 'Limakuu/dps-meter'
    $oldBridge = Join-Path $localData 'Limakuu/seedeeps'
    $install = @{ Win64 = $win64; Source = $payload; LocalData = $localData }

    $script:downloadSource = $null
    $script:downloadCount = 0
    function Invoke-WebRequest {
        param($Uri, $OutFile, [switch]$UseBasicParsing, $TimeoutSec, $ErrorAction)
        if (!$script:downloadSource -or $Uri -ne 'https://github.com/UE4SS-RE/RE-UE4SS/releases/download/v4.0.0/UE4SS_v4.0.0.zip') {
            throw "Unexpected download $Uri."
        }
        $script:downloadCount++
        [IO.File]::Copy($script:downloadSource, $OutFile)
    }

    $script:interruptCommit = $false
    $script:commitInterrupted = $false
    function Get-Process {
        param($Name, $ErrorAction)
        if (!$script:interruptCommit) { return }
        $staged = @(Get-ChildItem -LiteralPath $backups -Directory | ForEach-Object {
            Join-Path $_.FullName 'staged/mod'
        } | Where-Object { [IO.File]::Exists((Join-Path $_ 'Scripts/dps-meter-steam.dll')) })
        if ($staged.Count -eq 1) {
            [IO.Directory]::Move($staged[0], (Join-Path $fixture.FullName 'interrupted-stage'))
            $script:commitInterrupted = $true
        }
    }

    $sharedFiles = @((Join-Path $win64 'dwmapi.dll'), (Join-Path $ue4ss 'UE4SS.dll'),
        (Join-Path $ue4ss 'UE4SS-settings.ini'), (Join-Path $mods 'mods.txt'),
        (Join-Path $mods 'UnrelatedMod/Companion/wormhole-rs.exe'), (Join-Path $win64 'wormhole-rs.exe'),
        (Join-Path $localData 'Limakuu/other-mod/sync-peer.txt'), (Join-Path $localData 'wormhole-rs.exe'))
    foreach ($path in $sharedFiles) { Set-FixtureFile $path }
    $script:fixtureLoaderHash = $null
    $script:fixtureDllHash = (Get-FileHash -LiteralPath (Join-Path $ue4ss 'UE4SS.dll')).Hash
    function Get-FileHash {
        param([string]$LiteralPath, [string]$Algorithm = 'SHA256')
        $hash = Microsoft.PowerShell.Utility\Get-FileHash -LiteralPath $LiteralPath -Algorithm $Algorithm
        $name = [IO.Path]::GetFileName($LiteralPath)
        if ($name -eq 'UE4SS_v4.0.0.zip' -and $hash.Hash -eq $script:fixtureLoaderHash) {
            $hash.Hash = '251AD0D1381A241750E036F5918CBF2B5D7EC58EBC608CB2DD09D459D0C81E45'
        } elseif ($name -eq 'UE4SS.dll' -and $hash.Hash -eq $script:fixtureDllHash) {
            $hash.Hash = '3843D81A8280096B0DE3C750EEBF15507E374C250DC551CBF07E7BE7ACC1E2BA'
        }
        $hash
    }
    $oldState = Join-Path $bridge 'pair-state.txt'
    Set-FixtureFile $oldState

    $installed = Join-Path $target 'Scripts/main.lua'
    Set-DpsMeterInstallation @install -Action install
    $original = (Get-FileHash -LiteralPath $installed).Hash
    $binary = 'Scripts/dps-meter-steam.dll'
    if ((Get-FileHash -LiteralPath (Join-Path $target $binary)).Hash -ne (Get-FileHash -LiteralPath (Join-Path $payload $binary)).Hash -or
        (Test-Path -LiteralPath (Join-Path $target 'Companion')) -or !(Test-Path -LiteralPath $oldState)) {
        throw 'Fresh install did not install the Steam module in isolation.'
    }

    $oldDpsTransaction = Join-Path $backups ('a' * 32)
    $oldLegacyTransaction = Join-Path $legacyBackups ('b' * 32)
    $staleTransaction = Join-Path $backups ('c' * 32)
    $bridgeLock = Join-Path $bridge 'pair-companion.lock'
    $legacyFiles = @($oldState, (Join-Path $target 'Companion/dps-meter-launcher.dll'),
        (Join-Path $target 'Companion/wormhole-rs.exe'), (Join-Path $target 'Companion/dps-meter-lobby.ps1'),
        (Join-Path $target 'Scripts/sync-peer.txt.next'), (Join-Path $legacy 'Companion/start-companion.vbs'),
        (Join-Path $legacy 'Companion/seedeeps-transport.ps1'), (Join-Path $legacy 'Companion/wormhole-rs.exe'),
        (Join-Path $oldDpsTransaction 'LimakuuDpsMeter/Companion/start-pairing.ps1'),
        (Join-Path $oldLegacyTransaction 'LimakuuSeedeeps/Companion/seedeeps-dependency.ps1'),
        (Join-Path $staleTransaction 'staged/mod/Companion/wormhole-rs.exe'),
        (Join-Path $staleTransaction 'staged/mod/wormhole.tgz'), (Join-Path $bridge 'pair-action.txt'),
        (Join-Path $bridge 'pair-action.txt.next'),
        (Join-Path $bridge 'pair-state.txt.next'), (Join-Path $bridge 'pair-consent.txt'),
        (Join-Path $bridge 'sync-request.txt'), (Join-Path $bridge 'sync-request.txt.next'),
        (Join-Path $bridge 'sync-sample.txt'), (Join-Path $bridge 'sync-peer.txt'),
        (Join-Path $bridge 'sync-peer.txt.next'), (Join-Path $oldBridge 'pair-companion.lock'), $bridgeLock)
    $backupFiles = @((Join-Path $oldDpsTransaction 'LimakuuDpsMeter/Scripts/main.lua'),
        (Join-Path $oldLegacyTransaction 'LimakuuSeedeeps/Companion/custom.ps1'),
        (Join-Path $backups 'manual-backup/LimakuuDpsMeter/Companion/wormhole-rs.exe'),
        (Join-Path $oldDpsTransaction 'UnrelatedMod/Companion/wormhole-rs.exe'),
        (Join-Path $bridge 'sync-custom.txt'))
    foreach ($path in @($legacyFiles + $backupFiles)) { Set-FixtureFile $path }
    Set-FixtureFile (Join-Path $target 'Companion/custom.ps1')
    Set-FixtureFile (Join-Path $legacy 'Scripts/main.lua')

    $source = Join-Path $payload 'Scripts/main.lua'
    $sourceBytes = [IO.File]::ReadAllBytes($source)
    [IO.File]::WriteAllText($source, 'corrupted fixture')
    $rejected = $false
    try { Set-DpsMeterInstallation @install -Action update }
    catch { $rejected = $_.Exception.Message -like '*verification*' }
    finally { [IO.File]::WriteAllBytes($source, $sourceBytes) }
    if (!$rejected -or (Get-FileHash -LiteralPath $installed).Hash -ne $original) {
        throw 'A corrupted update was accepted or displaced the existing installation.'
    }
    Assert-FixtureCleanup @() $legacyFiles

    $loaderPath = Join-Path $ue4ss 'UE4SS.dll'
    Set-FixtureFile $loaderPath 'different build'
    $rejected = $false
    try { Set-DpsMeterInstallation @install -Action update }
    catch { $rejected = $_.Exception.Message -like '*official UE4SS v4.0.0*' }
    if (!$rejected -or [IO.File]::ReadAllText($loaderPath) -ne 'different build' -or
        (Get-FileHash -LiteralPath $installed).Hash -ne $original) {
        throw 'An unsupported loader was accepted or changed.'
    }
    Set-FixtureFile $loaderPath
    Assert-FixtureCleanup @() $legacyFiles

    $script:interruptCommit = $true
    $rejected = $false
    try { Set-DpsMeterInstallation @install -Action update }
    catch { $rejected = $true }
    finally { $script:interruptCommit = $false }
    if (!$rejected -or !$script:commitInterrupted -or (Get-FileHash -LiteralPath $installed).Hash -ne $original) {
        throw 'An interrupted commit did not restore the active mod.'
    }
    Assert-FixtureCleanup @() ($legacyFiles + (Join-Path $legacy 'Scripts/main.lua'))

    $lease = [IO.File]::Open($bridgeLock, 'Open', 'ReadWrite', 'None')
    try {
        $warnings = @(Set-DpsMeterInstallation @install -Action update 3>&1)
        if (!($warnings | Where-Object { $_ -like '*Could not remove legacy file*pair-companion.lock*' })) {
            throw 'Update did not report the locked legacy file.'
        }
    } finally { $lease.Dispose() }
    $newBackup = @(Get-ChildItem -LiteralPath $backups -Directory | Where-Object {
        [IO.File]::Exists((Join-Path $_.FullName 'LimakuuSeedeeps/Scripts/main.lua'))
    })
    if ($newBackup.Count -ne 1 -or (Test-Path -LiteralPath $legacy) -or
        (Get-FileHash -LiteralPath $installed).Hash -ne $original -or (Test-Path -LiteralPath (Join-Path $target 'Companion'))) {
        throw 'Update did not replace both active installations with the Steam release.'
    }
    $backupFiles += @((Join-Path $newBackup[0].FullName 'LimakuuDpsMeter/Companion/custom.ps1'),
        (Join-Path $newBackup[0].FullName 'LimakuuSeedeeps/Scripts/main.lua'))
    $removed = @($legacyFiles | Where-Object { $_ -ne $bridgeLock }) + @($staleTransaction, $oldBridge,
        (Join-Path $newBackup[0].FullName 'LimakuuDpsMeter/Companion/wormhole-rs.exe'),
        (Join-Path $newBackup[0].FullName 'LimakuuDpsMeter/Companion/dps-meter-launcher.dll'),
        (Join-Path $newBackup[0].FullName 'LimakuuDpsMeter/Companion/dps-meter-lobby.ps1'),
        (Join-Path $newBackup[0].FullName 'LimakuuSeedeeps/Companion'),
        (Join-Path $newBackup[0].FullName 'LimakuuDpsMeter/Scripts/sync-peer.txt.next'))
    Assert-FixtureCleanup $removed ($sharedFiles + $backupFiles + $bridgeLock)

    $outside = Join-Path $fixture.FullName 'OutsideCleanup'
    $protected = @(('pair-state.txt', 'wormhole-rs.exe') | ForEach-Object { Join-Path $outside $_ })
    foreach ($path in $protected) { Set-FixtureFile $path }
    $linkedCompanion = Join-Path $oldDpsTransaction 'LimakuuDpsMeter/Companion'
    $simulatedJunctions = @()
    foreach ($path in @($oldBridge, $linkedCompanion)) {
        try {
            New-Item -Path $path -ItemType Junction -Target $outside | Out-Null
            $junctions += $path
        } catch [UnauthorizedAccessException], [ComponentModel.Win32Exception] {
            if ($_.Exception -is [ComponentModel.Win32Exception] -and $_.Exception.NativeErrorCode -notin @(5, 1314)) { throw }
            $simulatedJunctions += $path
            $sentinel = Join-Path $path 'pair-state.txt'
            if ($path -eq $linkedCompanion) { $sentinel = Join-Path $path 'wormhole-rs.exe' }
            Set-FixtureFile $sentinel
            $protected += $sentinel
        }
    }
    if ($simulatedJunctions.Count) {
        Write-Warning 'Junction creation was denied. Testing cleanup with simulated reparse attributes.'
        function Get-Item {
            param([string]$LiteralPath, [switch]$Force, $ErrorAction)
            if ($LiteralPath -in $simulatedJunctions) {
                return [pscustomobject]@{ PSIsContainer = $true; Attributes = [IO.FileAttributes]::ReparsePoint }
            }
            Microsoft.PowerShell.Management\Get-Item @PSBoundParameters
        }
    }

    # Recreate an old active install to exercise Uninstall with both folder names present.
    Set-FixtureFile (Join-Path $legacy 'Companion/start-companion.vbs')
    Set-FixtureFile (Join-Path $legacy 'Scripts/solo-preview.txt')
    $warnings = @(Set-DpsMeterInstallation @install -Action uninstall 3>&1)
    if (@($warnings | Where-Object { $_ -like '*Skipped legacy path*' }).Count -ne 2) {
        throw 'Uninstall did not report the linked legacy folders.'
    }
    $uninstallBackup = @(Get-ChildItem -LiteralPath $backups -Directory | Where-Object {
        [IO.File]::Exists((Join-Path $_.FullName 'LimakuuSeedeeps/Scripts/solo-preview.txt'))
    })
    if ($uninstallBackup.Count -ne 1) { throw 'Uninstall did not back up the earlier beta.' }
    $removed = @($target, $legacy, $bridgeLock, (Join-Path $uninstallBackup[0].FullName 'LimakuuSeedeeps/Companion'))
    Assert-FixtureCleanup $removed ($sharedFiles + $backupFiles + $protected + (Join-Path $uninstallBackup[0].FullName 'LimakuuSeedeeps/Scripts/solo-preview.txt'))
    Set-FixtureFile $oldState
    $null = Set-DpsMeterInstallation @install -Action uninstall 3>&1
    Assert-FixtureCleanup @($oldState) ($sharedFiles + $backupFiles + $protected)
    Write-Host 'DPS Meter package install, rollback, update, legacy cleanup, and uninstall tests passed'

    if ($LoaderArchive) {
        $script:downloadSource = (Resolve-Path -LiteralPath $LoaderArchive).ProviderPath
    } else {
        $loaderFixture = Join-Path $fixture.FullName 'loader'
        $script:downloadSource = Join-Path $fixture.FullName 'fake-ue4ss.zip'
        $loaderZip = [IO.Compression.ZipFile]::Open($script:downloadSource, [IO.Compression.ZipArchiveMode]::Create)
        try {
            foreach ($file in @('dwmapi.dll', 'ue4ss/UE4SS.dll', 'ue4ss/UE4SS-settings.ini', 'ue4ss/LICENSE')) {
                $loaderFile = Join-Path $loaderFixture $file
                Set-FixtureFile $loaderFile
                $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($loaderZip, $loaderFile, $file)
            }
        } finally { $loaderZip.Dispose() }
        $script:fixtureLoaderHash = (Get-FileHash -LiteralPath $script:downloadSource).Hash
    }

    $install.Win64 = [IO.Directory]::CreateDirectory((Join-Path $fixture.FullName 'CleanWin64')).FullName
    $badLoader = Join-Path $fixture.FullName 'bad-loader.zip'
    Set-FixtureFile $badLoader
    $rejected = $false
    try { Set-DpsMeterInstallation @install -Action install -LocalLoader $badLoader }
    catch { $rejected = $_.Exception.Message -like '*SHA-256 verification*' }
    if (!$rejected -or (Test-Path -LiteralPath (Join-Path $install.Win64 'dwmapi.dll'))) {
        throw 'An unverified UE4SS archive was accepted.'
    }
    Set-DpsMeterInstallation @install -Action install -AllowDownloads
    Set-DpsMeterInstallation @install -Action update -AllowDownloads 3>$null
    Set-DpsMeterInstallation @install -Action uninstall -AllowDownloads 3>$null
    if ($script:downloadCount -ne 1 -or ![IO.File]::Exists((Join-Path $install.Win64 'dwmapi.dll')) -or
        ![IO.File]::Exists((Join-Path $install.Win64 'ue4ss/UE4SS.dll'))) {
        throw 'Setup failed to install and preserve the shared loader as its only download.'
    }
    Write-Host 'DPS Meter UE4SS-only download and archive verification tests passed'
} finally {
    $actual = (Resolve-Path -LiteralPath $fixture.FullName).ProviderPath
    if ((Split-Path -Parent $actual) -ne $temp -or (Split-Path -Leaf $actual) -notmatch '^dps-meter-install-[a-f0-9]{32}$') {
        throw 'Unexpected installer test fixture path.'
    }
    foreach ($junction in $junctions) { [IO.Directory]::Delete($junction) }
    Remove-Item -LiteralPath $actual -Recurse -Force
}
