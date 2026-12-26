#requires -Version 5.1

param([string]$LoaderArchive, [string]$WormholeArchive)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
$zip = Join-Path $root 'dist/seedeeps-manual-install.zip'
$temp = (Resolve-Path -LiteralPath (Split-Path -Parent $zip)).ProviderPath
$fixture = [IO.Directory]::CreateDirectory((Join-Path $temp ('seedeeps-install-' + [Guid]::NewGuid().ToString('N'))))
try {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory($zip, (Join-Path $fixture.FullName 'kit'))
    . (Join-Path $fixture.FullName 'kit/manage-seedeeps.ps1')
    function Get-Process { param($Name, $ErrorAction) }
    function Get-SeedeepsForwarder([string]$Path) {
        if ([IO.File]::Exists($Path) -and [IO.File]::ReadAllText($Path) -eq 'valid fixture binary') { return $Path }
    }
    $win64 = Join-Path $fixture.FullName 'Win64'
    $ue4ss = Join-Path $win64 'ue4ss'
    $mods = Join-Path $ue4ss 'Mods'
    $target = Join-Path $mods 'LimakuuSeedeeps'
    [IO.Directory]::CreateDirectory((Join-Path $mods 'UnrelatedMod')) | Out-Null
    $proxy = Join-Path $win64 'dwmapi.dll'
    $settings = Join-Path $ue4ss 'UE4SS-settings.ini'
    $unrelated = Join-Path $mods 'UnrelatedMod/main.lua'
    foreach ($path in @($proxy, $settings, $unrelated, (Join-Path $ue4ss 'UE4SS.dll'))) {
        [IO.File]::WriteAllText($path, 'fixture')
    }
    $dependency = Join-Path $fixture.FullName 'wormhole-rs.exe'
    [IO.File]::WriteAllText($dependency, 'valid fixture binary')

    $installed = Join-Path $target 'Scripts/main.lua'
    Set-SeedeepsInstallation $win64 install $payload $dependency
    $original = (Get-FileHash -LiteralPath $installed).Hash
    if (!(Test-Path -LiteralPath (Join-Path $target 'Companion/start-companion.vbs') -PathType Leaf)) {
        throw 'Automatic launcher was not installed.'
    }

    $source = Join-Path $payload 'Scripts/main.lua'
    $sourceBytes = [IO.File]::ReadAllBytes($source)
    [IO.File]::WriteAllText($source, 'corrupted fixture')
    $rejected = $false
    try { Set-SeedeepsInstallation $win64 update $payload } catch { $rejected = $_.Exception.Message -like '*verification*' }
    if (!$rejected -or (Get-FileHash -LiteralPath $installed).Hash -ne $original) {
        throw 'A corrupted update was accepted or displaced the existing installation.'
    }
    [IO.File]::WriteAllBytes($source, $sourceBytes)

    [IO.File]::WriteAllText($installed, 'previous version fixture')
    Set-SeedeepsInstallation $win64 update $payload
    if ((Get-FileHash -LiteralPath $installed).Hash -ne $original) { throw 'Update did not replace the old version.' }
    $backups = Join-Path $ue4ss 'seedeeps-backups'
    if (@(Get-ChildItem -LiteralPath $backups -Directory).Count -ne 1) { throw 'Update did not keep one backup.' }

    Set-SeedeepsInstallation $win64 uninstall $payload
    if ((Test-Path -LiteralPath $target) -or
        @((Get-ChildItem -LiteralPath $backups -Directory)).Count -ne 2 -or
        [IO.File]::ReadAllText($unrelated) -ne 'fixture' -or [IO.File]::ReadAllText($settings) -ne 'fixture') {
        throw 'Uninstall did not isolate seedeeps from the loader or other mods.'
    }
    Write-Host 'seedeeps package install, rollback, update, and uninstall tests passed'

    if ($LoaderArchive -and $WormholeArchive) {
        . (Join-Path $payload 'Companion/seedeeps-dependency.ps1')
        $script:downloadCount = 0
        function Invoke-WebRequest {
            param($Uri, $OutFile, [switch]$UseBasicParsing, $TimeoutSec, $ErrorAction)
            $script:downloadCount++
            $source = switch ($Uri) {
                'https://github.com/UE4SS-RE/RE-UE4SS/releases/download/v4.0.0/UE4SS_v4.0.0.zip' { $LoaderArchive }
                'https://github.com/magic-wormhole/magic-wormhole.rs/releases/download/0.8.1/magic-wormhole-cli-x86_64-pc-windows-gnu.tgz' { $WormholeArchive }
                default { throw 'Unexpected download URL.' }
            }
            [IO.File]::Copy($source, $OutFile)
        }
        $clean = [IO.Directory]::CreateDirectory((Join-Path $fixture.FullName 'CleanWin64')).FullName
        Set-SeedeepsInstallation $clean install $payload -AllowDownloads
        $installedProxy = Join-Path $clean 'dwmapi.dll'
        $installedLoader = Join-Path $clean 'ue4ss/UE4SS.dll'
        $installedForwarder = Join-Path $clean 'ue4ss/Mods/LimakuuSeedeeps/Companion/wormhole-rs.exe'
        if ($script:downloadCount -ne 2 -or ![IO.File]::Exists($installedProxy) -or
            ![IO.File]::Exists($installedLoader) -or !(Get-SeedeepsForwarder $installedForwarder)) {
            throw 'Automatic prerequisite installation did not stage both pinned dependencies.'
        }
        Set-SeedeepsInstallation $clean update $payload -AllowDownloads
        Set-SeedeepsInstallation $clean uninstall $payload -AllowDownloads
        if ($script:downloadCount -ne 2 -or ![IO.File]::Exists($installedProxy) -or ![IO.File]::Exists($installedLoader)) {
            throw 'Update or uninstall redownloaded or removed the shared loader.'
        }
        Write-Host 'seedeeps automatic dependency installation passed with pinned archives and mocked HTTP'
    }
} finally {
    $actual = (Resolve-Path -LiteralPath $fixture.FullName).ProviderPath
    if ((Split-Path -Parent $actual) -ne $temp -or (Split-Path -Leaf $actual) -notmatch '^seedeeps-install-[a-f0-9]{32}$') {
        throw 'Unexpected installer test fixture path.'
    }
    Remove-Item -LiteralPath $actual -Recurse -Force
}
