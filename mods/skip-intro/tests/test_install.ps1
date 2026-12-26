#requires -Version 5.1

param([string]$PackagePath)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
if (!$PackagePath) { $PackagePath = Join-Path $root 'dist/skip-intro.zip' }
$temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd([char[]]@('\', '/'))
$fixture = [IO.Directory]::CreateDirectory((Join-Path $temp ('skip-intro-install-' + [Guid]::NewGuid().ToString('N'))))
try {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory($PackagePath, (Join-Path $fixture.FullName 'kit'))
    $kit = Join-Path $fixture.FullName 'kit'
    . (Join-Path $kit 'manage-skip-intro.ps1')
    function Get-Process { param($Name, $ErrorAction) }

    $win64 = Join-Path $fixture.FullName 'Win64'
    $ue4ss = Join-Path $win64 'ue4ss'
    $mods = Join-Path $ue4ss 'Mods'
    $target = Join-Path $mods 'LimakuuSkipIntro'
    $unrelated = Join-Path $mods 'UnrelatedMod/main.lua'
    $loader = Join-Path $ue4ss 'UE4SS.dll'
    $settings = Join-Path $ue4ss 'UE4SS-settings.ini'
    foreach ($directory in @($mods, (Join-Path $mods 'UnrelatedMod'))) {
        [IO.Directory]::CreateDirectory($directory) | Out-Null
    }
    foreach ($path in @($loader, $settings, $unrelated)) {
        [IO.File]::WriteAllText($path, 'fixture')
    }

    $payload = Join-Path $kit 'LimakuuSkipIntro'
    $installed = Join-Path $target 'Scripts/main.lua'
    Set-SkipIntroInstallation $win64 install $payload
    $original = (Get-FileHash -LiteralPath $installed).Hash
    if (![IO.File]::Exists($loader) -or [IO.File]::ReadAllText($settings) -ne 'fixture') {
        throw 'Installation modified the shared UE4SS loader or settings.'
    }

    $source = Join-Path $payload 'Scripts/main.lua'
    $sourceBytes = [IO.File]::ReadAllBytes($source)
    [IO.File]::WriteAllText($source, 'corrupted fixture')
    $rejected = $false
    try {
        Set-SkipIntroInstallation $win64 update $payload
    } catch {
        $rejected = $_.Exception.Message -like '*verification*'
    }
    [IO.File]::WriteAllBytes($source, $sourceBytes)
    if (!$rejected -or (Get-FileHash -LiteralPath $installed).Hash -ne $original) {
        throw 'A corrupted update was accepted or displaced the existing installation.'
    }

    [IO.File]::WriteAllText($installed, 'previous version fixture')
    Set-SkipIntroInstallation $win64 update $payload
    $backups = Join-Path $ue4ss 'skip-intro-backups'
    if ((Get-FileHash -LiteralPath $installed).Hash -ne $original -or
        @((Get-ChildItem -LiteralPath $backups -Directory)).Count -ne 1) {
        throw 'Update did not replace the old mod and preserve one backup.'
    }

    [IO.File]::Delete($loader)
    Set-SkipIntroInstallation $win64 uninstall $payload
    if ((Test-Path -LiteralPath $target) -or
        @((Get-ChildItem -LiteralPath $backups -Directory)).Count -ne 2 -or
        [IO.File]::Exists($loader) -or
        [IO.File]::ReadAllText($unrelated) -ne 'fixture' -or
        [IO.File]::ReadAllText($settings) -ne 'fixture') {
        throw 'Uninstall did not preserve the backup and isolate other mods or UE4SS settings.'
    }
    Write-Host 'skip-intro package install, rollback, update, and uninstall tests passed'
} finally {
    $actual = (Resolve-Path -LiteralPath $fixture.FullName).ProviderPath
    if ((Split-Path -Parent $actual) -ne $temp -or
        (Split-Path -Leaf $actual) -notmatch '^skip-intro-install-[a-f0-9]{32}$') {
        throw 'Unexpected installer test fixture path.'
    }
    Remove-Item -LiteralPath $actual -Recurse -Force
}
