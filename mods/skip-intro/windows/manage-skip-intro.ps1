#requires -Version 5.1

param([string]$Win64)

$ErrorActionPreference = 'Stop'
$payload = Join-Path $PSScriptRoot 'LimakuuSkipIntro'
$importOnly = $MyInvocation.InvocationName -eq '.'

function Assert-SkipIntroDirectory([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($item -and (!$item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
        throw "Expected an ordinary folder at $Path."
    }
}

function Copy-SkipIntroPayload([string]$Source, [string]$Destination) {
    if (!(Test-Path -LiteralPath $Source -PathType Container)) {
        throw "Missing $Source. Extract the entire skip-intro ZIP and run setup from that folder."
    }
    Assert-SkipIntroDirectory $Source

    $manifest = Join-Path (Split-Path -Parent $Source) 'skip-intro-package.json'
    $manifestItem = Get-Item -LiteralPath $manifest -Force -ErrorAction Stop
    if ($manifestItem.PSIsContainer -or ($manifestItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'The package manifest is not an ordinary file.'
    }
    $entries = ConvertFrom-Json -InputObject (Get-Content -LiteralPath $manifest -Raw)
    if (!$entries.Count) { throw 'The package manifest is empty.' }

    [IO.Directory]::CreateDirectory($Destination) | Out-Null
    $seen = @{}
    foreach ($entry in $entries) {
        if ($entry.path -isnot [string]) {
            throw 'Invalid package manifest path.'
        }
        if ($entry.path -cnotmatch '\A(?:enabled\.txt|LICENSE\.txt|Scripts/[a-z0-9_]+\.lua)\z') {
            throw "Invalid package manifest path $($entry.path)."
        }
        if ($entry.sha256 -isnot [string] -or
            $entry.sha256 -cnotmatch '\A[a-f0-9]{64}\z') {
            throw "Invalid package hash for $($entry.path)."
        }
        if ($seen.ContainsKey([string]$entry.path)) {
            throw 'Invalid package manifest entry.'
        }
        $seen[$entry.path] = $true
        $from = Join-Path $Source $entry.path
        if ($entry.path.StartsWith('Scripts/', [StringComparison]::Ordinal)) {
            Assert-SkipIntroDirectory (Join-Path $Source 'Scripts')
        }
        $item = Get-Item -LiteralPath $from -Force -ErrorAction Stop
        if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Invalid package file $($entry.path)."
        }
        $to = Join-Path $Destination $entry.path
        [IO.Directory]::CreateDirectory((Split-Path -Parent $to)) | Out-Null
        [IO.File]::Copy($from, $to)
        $actual = (Get-FileHash -LiteralPath $to -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actual -ne $entry.sha256) {
            throw "Package file failed verification: $($entry.path). Extract a fresh ZIP."
        }
    }
    foreach ($required in @('enabled.txt', 'LICENSE.txt', 'Scripts/main.lua')) {
        if (!$seen.ContainsKey($required)) {
            throw "The skip-intro package is missing $required."
        }
    }
}

function Set-SkipIntroInstallation(
    [string]$GameWin64,
    [ValidateSet('install','update','uninstall')][string]$Action,
    [string]$Source
) {
    if (Get-Process -Name 'swords-Win64-Shipping' -ErrorAction SilentlyContinue) {
        throw 'Close Goobies 2 first.'
    }
    $win64Path = (Resolve-Path -LiteralPath $GameWin64).ProviderPath
    $ue4ss = Join-Path $win64Path 'ue4ss'
    $mods = Join-Path $ue4ss 'Mods'
    $target = Join-Path $mods 'LimakuuSkipIntro'
    $backups = Join-Path $ue4ss 'skip-intro-backups'
    foreach ($path in @($win64Path, $ue4ss, $mods, $target, $backups)) {
        Assert-SkipIntroDirectory $path
    }
    $installed = [IO.Directory]::Exists($target)
    if ($Action -eq 'install' -and $installed) {
        throw 'skip-intro is already installed. Choose Update.'
    }
    if ($Action -ne 'install' -and !$installed) {
        throw 'skip-intro is not installed. Choose Install.'
    }
    if ($Action -ne 'uninstall' -and
        !(Test-Path -LiteralPath (Join-Path $ue4ss 'UE4SS.dll') -PathType Leaf)) {
        throw 'UE4SS is not installed. Install UE4SS v4.0.0 before installing or updating skip-intro.'
    }

    [IO.Directory]::CreateDirectory($backups) | Out-Null
    $lockPath = Join-Path $backups 'installer.lock'
    $lockItem = Get-Item -LiteralPath $lockPath -Force -ErrorAction SilentlyContinue
    if ($lockItem -and ($lockItem.PSIsContainer -or ($lockItem.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
        throw 'The installer lock is not an ordinary file.'
    }
    $lease = [IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None')
    $transaction = Join-Path $backups ([Guid]::NewGuid().ToString('N'))
    $stage = Join-Path $transaction 'staged'
    $modStage = Join-Path $stage 'LimakuuSkipIntro'
    $backup = Join-Path $transaction 'LimakuuSkipIntro'
    try {
        $installed = [IO.Directory]::Exists($target)
        if ($Action -eq 'install' -and $installed) {
            throw 'skip-intro is already installed. Choose Update.'
        }
        if ($Action -ne 'install' -and !$installed) {
            throw 'skip-intro is not installed. Choose Install.'
        }
        if ([IO.Directory]::Exists($transaction) -or [IO.File]::Exists($transaction)) {
            throw 'The installer transaction path already exists.'
        }
        if ($Action -ne 'uninstall') {
            Copy-SkipIntroPayload $Source $modStage
        } else {
            [IO.Directory]::CreateDirectory($transaction) | Out-Null
        }
        if (Get-Process -Name 'swords-Win64-Shipping' -ErrorAction SilentlyContinue) {
            throw 'Goobies 2 started while the installation was being prepared. Close it and try again.'
        }

        [IO.Directory]::CreateDirectory($mods) | Out-Null
        if ($installed) { [IO.Directory]::Move($target, $backup) }
        try {
            if ($Action -ne 'uninstall') {
                [IO.Directory]::Move($modStage, $target)
            }
        } catch {
            if ($installed -and [IO.Directory]::Exists($backup)) {
                [IO.Directory]::Move($backup, $target)
            }
            throw
        }

        if ($installed) { Write-Host "Previous skip-intro files saved at $backup" }
        if ($Action -eq 'uninstall') { Write-Host 'skip-intro is uninstalled.' }
        else { Write-Host 'skip-intro will load when you next launch Goobies 2.' }
    } finally {
        try {
            if ([IO.Directory]::Exists($stage)) {
                $resolved = (Resolve-Path -LiteralPath $stage).ProviderPath
                if ($resolved -eq [IO.Path]::GetFullPath($stage) -and
                    (Split-Path -Parent $resolved) -eq $transaction) {
                    [IO.Directory]::Delete($resolved, $true)
                }
            }
            if ([IO.Directory]::Exists($transaction) -and
                ![IO.Directory]::GetFileSystemEntries($transaction).Length) {
                [IO.Directory]::Delete($transaction)
            }
        } finally {
            $lease.Dispose()
        }
    }
}

try {
    $pathHelper = Join-Path $PSScriptRoot 'skip-intro-paths.ps1'
    if (!(Test-Path -LiteralPath $pathHelper -PathType Leaf)) {
        throw "Missing $pathHelper. Extract the entire skip-intro ZIP and run setup from that folder."
    }
    . $pathHelper
    if ($importOnly) { return }

    if (!$Win64) { $Win64 = Find-SkipIntroWin64 }
    if (!$Win64) { return }
    do {
        Write-Host "`n1  Install`n2  Update`n3  Uninstall`nQ  Quit"
        $choice = Read-Host 'Choose an option'
        $action = @{ '1' = 'install'; '2' = 'update'; '3' = 'uninstall' }[$choice]
        if (!$action) { continue }
        try {
            Set-SkipIntroInstallation $Win64 $action $payload
        } catch {
            Write-Host $_.Exception.Message
        }
    } while ($choice -ne 'q')
} catch {
    if ($importOnly) { throw }
    Write-Host "skip-intro setup failed: $($_.Exception.Message)"
    try { Read-Host 'Press Enter to close' | Out-Null }
    finally { exit 1 }
}
