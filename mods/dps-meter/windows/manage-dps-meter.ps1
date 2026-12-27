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
        if ($entry.path -cnotmatch '\A(?:enabled\.txt|LICENSE\.txt|Scripts/[a-z0-9_]+\.lua|Companion/(?:[a-z0-9-]+\.ps1|dps-meter-launcher\.dll))\z' -or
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
    if (!(Test-Path -LiteralPath (Join-Path $Destination 'enabled.txt') -PathType Leaf) -or
        !(Test-Path -LiteralPath (Join-Path $Destination 'Scripts/main.lua') -PathType Leaf) -or
        !(Test-Path -LiteralPath (Join-Path $Destination 'Companion/dps-meter-launcher.dll') -PathType Leaf)) {
        throw 'The dps-meter package is incomplete.'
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

function Install-DpsMeterForwarder([string]$Stage, [string]$Existing, [string]$Dependency, [bool]$AllowDownloads) {
    $target = Join-Path $Stage 'Companion/wormhole-rs.exe'
    $verified = Get-DpsMeterForwarder (Join-Path $Existing 'Companion/wormhole-rs.exe')
    if ($verified) {
        [IO.File]::Copy($verified, $target)
    } elseif ([IO.Path]::GetExtension($Dependency) -eq '.exe') {
        [IO.File]::Copy($Dependency, $target)
    } else {
        $archive = Join-Path $Stage 'wormhole.tgz'
        try {
            Save-VerifiedArchive $archive $Dependency `
                'https://github.com/magic-wormhole/magic-wormhole.rs/releases/download/0.8.1/magic-wormhole-cli-x86_64-pc-windows-gnu.tgz' `
                '67898966C1D88778F04AB77B6BDEDC98EC35DE0B11C5410E32B85AAA47B08C66' $AllowDownloads
            & "$env:SystemRoot/System32/tar.exe" -xf $archive -C (Split-Path -Parent $target) wormhole-rs.exe
            if ($LASTEXITCODE -ne 0) { throw 'Could not extract Magic Wormhole.' }
        } finally { [IO.File]::Delete($archive) }
    }
    if (!(Get-DpsMeterForwarder $target)) { throw 'Magic Wormhole 0.8.1 Windows x64 binary failed verification.' }
}

function Set-DpsMeterInstallation(
    [string]$Win64, [ValidateSet('install','update','uninstall')][string]$Action,
    [string]$Source, [string]$Dependency, [string]$LocalLoader, [switch]$AllowDownloads
) {
    if (Get-Process -Name 'swords-Win64-Shipping' -ErrorAction SilentlyContinue) { throw 'Close Goobies 2 first.' }
    $win64Path = (Resolve-Path -LiteralPath $Win64).ProviderPath
    $ue4ss = Join-Path $win64Path 'ue4ss'
    $mods = Join-Path $ue4ss 'Mods'
    $target = Join-Path $mods 'LimakuuDpsMeter'
    $legacy = Join-Path $mods 'LimakuuSeedeeps'
    $backups = Join-Path $ue4ss 'dps-meter-backups'
    foreach ($path in @($win64Path, $ue4ss, $mods, $target, $legacy, $backups)) { Assert-DpsMeterDirectory $path }
    [IO.Directory]::CreateDirectory($backups) | Out-Null
    $lease = [IO.File]::Open((Join-Path $backups 'installer.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
    $transaction = Join-Path $backups ([Guid]::NewGuid().ToString('N'))
    $stage = Join-Path $transaction 'staged'
    $loaderStage = Join-Path $stage 'loader'
    $loaderFiles = @()
    $installedLoaderFiles = @()
    try {
        $hasLegacy = [IO.Directory]::Exists($legacy)
        $hasTarget = [IO.Directory]::Exists($target)
        if ($hasLegacy -and $hasTarget) {
            throw 'Both mod folders are present. Move LimakuuSeedeeps out of Mods before continuing.'
        }
        $existing = if ($hasLegacy) { $legacy } else { $target }
        $installed = $hasLegacy -or $hasTarget
        $backup = Join-Path $transaction (Split-Path -Leaf $existing)
        if ($Action -eq 'install' -and $installed) { throw 'DPS Meter or its earlier beta is already installed. Choose Update.' }
        if ($Action -ne 'install' -and !$installed) { throw 'DPS Meter is not installed. Choose Install.' }
        if ($Action -ne 'uninstall') {
            Assert-DpsMeterDirectory $Source
            Assert-DpsMeterDirectory (Join-Path $existing 'Companion')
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
            }
            Install-DpsMeterForwarder $modStage $existing $Dependency ([bool]$AllowDownloads)
        }
        if (Get-Process -Name 'swords-Win64-Shipping' -ErrorAction SilentlyContinue) {
            throw 'Goobies 2 started while the installation was being prepared. Close it and try again.'
        }
        [IO.Directory]::CreateDirectory($mods) | Out-Null
        [IO.Directory]::CreateDirectory($transaction) | Out-Null
        if ($installed) { [IO.Directory]::Move($existing, $backup) }
        try {
            foreach ($file in $loaderFiles) {
                $destination = Join-Path $win64Path $file
                if ($file -in @('ue4ss/UE4SS-settings.ini', 'ue4ss/LICENSE') -and
                    (Test-Path -LiteralPath $destination -PathType Leaf)) { continue }
                [IO.File]::Move((Join-Path $loaderStage $file), $destination)
                $installedLoaderFiles += $destination
            }
            if ($Action -ne 'uninstall') { [IO.Directory]::Move($modStage, $target) }
        } catch {
            foreach ($file in $installedLoaderFiles) { [IO.File]::Delete($file) }
            if ($installed) { [IO.Directory]::Move($backup, $existing) }
            throw
        }
        if ($installed) { Write-Host "Previous mod files saved at $backup" }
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
    foreach ($helper in @((Join-Path $PSScriptRoot 'dps-meter-paths.ps1'),
            (Join-Path $payload 'Companion/dps-meter-dependency.ps1'))) {
        if (!(Test-Path -LiteralPath $helper -PathType Leaf)) {
            throw "Missing $helper. Extract the entire dps-meter ZIP and run setup from that folder."
        }
        . $helper
    }
    if ($importOnly) { return }

    $win64 = Find-GoobiesWin64
    if (!$win64) { return }
    do {
        Write-Host "`n1  Install`n2  Update`n3  Uninstall`nQ  Quit"
        $choice = Read-Host 'Choose an option'
        $action = @{ '1' = 'install'; '2' = 'update'; '3' = 'uninstall' }[$choice]
        if (!$action) { continue }
        try {
            $dependency = Join-Path $PSScriptRoot 'magic-wormhole-cli-x86_64-pc-windows-gnu.tgz'
            if (!(Test-Path -LiteralPath $dependency -PathType Leaf)) { $dependency = Join-Path $PSScriptRoot 'wormhole-rs.exe' }
            if (!(Test-Path -LiteralPath $dependency -PathType Leaf)) { $dependency = $null }
            $localLoader = Join-Path $PSScriptRoot 'UE4SS_v4.0.0.zip'
            if (!(Test-Path -LiteralPath $localLoader -PathType Leaf)) { $localLoader = $null }
            Set-DpsMeterInstallation $win64 $action $payload $dependency $localLoader -AllowDownloads:(!$Offline)
        } catch { Write-Host $_.Exception.Message }
    } while ($choice -ne 'q')
} catch {
    if ($importOnly) { throw }
    Write-Host "dps-meter setup failed: $($_.Exception.Message)"
    try { Read-Host 'Press Enter to close' | Out-Null }
    finally { exit 1 }
}
