[CmdletBinding(DefaultParameterSetName = 'Export')]
param(
    [Parameter(Mandatory)]
    [string]$GamePath,

    [Parameter(Mandatory, ParameterSetName = 'Install')]
    [switch]$Install,

    [Parameter(ParameterSetName = 'Export')]
    [string]$Text,

    [Parameter(ParameterSetName = 'Export')]
    [ValidateRange(8, 256)]
    [int]$FontSize = 64,

    [Parameter(ParameterSetName = 'Export')]
    [string]$Output = 'font-master.png'
)

$ErrorActionPreference = 'Stop'
$GamePath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($GamePath)
$loader = Join-Path $GamePath 'swords\Binaries\Win64\ue4ss'
if (!(Test-Path -LiteralPath (Join-Path $loader 'UE4SS.dll') -PathType Leaf)) {
    throw 'UE4SS is required. Point -GamePath at the Goobies 2 installation folder.'
}
$mod = Join-Path $loader 'Mods\LimakuuFontExport'
$mailbox = Join-Path $mod 'Scripts'
$entry = Join-Path $mailbox 'main.lua'

if ($Install) {
    if (Get-Process 'swords-Win64-Shipping' -ErrorAction SilentlyContinue) {
        throw 'Close Goobies 2 before installing or updating the exporter.'
    }
    [void][IO.Directory]::CreateDirectory($mailbox)
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'font-master.lua') -Destination $entry
    [IO.File]::WriteAllText((Join-Path $mod 'enabled.txt'), '')
    Write-Output 'Exporter installed. Launch Goobies 2 and leave it at the main menu.'
    return
}

if (!(Test-Path -LiteralPath $entry -PathType Leaf)) { throw 'Run this script with -Install first.' }
if (!(Get-Process 'swords-Win64-Shipping' -ErrorAction SilentlyContinue)) {
    throw 'Launch Goobies 2 and leave it at the main menu.'
}
if (!$PSBoundParameters.ContainsKey('Text')) { $Text = Read-Host 'Text to render' }
if ([string]::IsNullOrWhiteSpace($Text) -or $Text.Contains([char]0) -or
    [Text.Encoding]::UTF8.GetByteCount($Text) -gt 8192) {
    throw 'Enter nonblank text up to 8,192 UTF-8 bytes.'
}
$Output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Output)
if ([IO.Path]::GetExtension($Output) -ine '.png') { throw 'Choose a .png output path.' }
if (Test-Path -LiteralPath $Output) { throw 'The output already exists. Choose a new path with -Output.' }

$magick = Get-Command magick.exe -CommandType Application -ErrorAction SilentlyContinue
if (!$magick) { throw 'Install ImageMagick and add magick.exe to PATH.' }

$id = [guid]::NewGuid().ToString('N')
$request = Join-Path $mailbox 'request.txt'
$staging = Join-Path $mailbox "$id.request"
$result = Join-Path $mailbox "$id.txt"
$render = Join-Path $mailbox "$id.exr"
$outputStaging = "$Output.$id.tmp"
$lock = [Threading.Mutex]::new($false, 'Local\LimakuuFontExport')
$locked = $false
try {
    try { $locked = $lock.WaitOne(0) } catch [Threading.AbandonedMutexException] { $locked = $true }
    if (!$locked) { throw 'Another font export is running.' }
    [IO.File]::Delete($request)
    [IO.File]::WriteAllText($staging, "$id`n$FontSize`n$Text", [Text.UTF8Encoding]::new($false))
    [IO.File]::Move($staging, $request)
    $timeout = [Diagnostics.Stopwatch]::StartNew()
    while (![IO.File]::Exists($result)) {
        if ($timeout.Elapsed.TotalSeconds -ge 15) {
            throw 'The exporter did not respond. Restart Goobies 2 after installation and wait at the main menu.'
        }
        Start-Sleep -Milliseconds 100
    }
    $status = [IO.File]::ReadAllText($result)
    if ($status -cne 'OK') { throw $status }
    if (![IO.File]::Exists($render)) { throw 'Goobies 2 could not save its render target.' }
    # Copy the white-on-black intensity into alpha to preserve antialiased edges.
    $coverage = & $magick.Source $render -alpha off -channel R -separate +channel -format '%[fx:maxima]' info:
    if ($LASTEXITCODE -ne 0) { throw 'ImageMagick could not read the game render.' }
    if ($coverage -eq '0') { throw 'The game rendered no visible lettering.' }
    & $magick.Source $render -alpha off -channel R -separate +channel `
        '(' +clone -evaluate set 100% ')' +swap -compose CopyOpacity -composite `
        -compose Over -trim +repage -bordercolor none -border 4 "PNG32:$outputStaging"
    if ($LASTEXITCODE -ne 0) { throw 'ImageMagick could not save the transparent PNG.' }
    [IO.File]::Move($outputStaging, $Output)
    Write-Output $Output
}
finally {
    if ($locked) {
        foreach ($path in @($request, $staging, $result, $render, $outputStaging)) {
            Remove-Item -LiteralPath $path -ErrorAction SilentlyContinue
        }
        $lock.ReleaseMutex()
    }
    $lock.Dispose()
}
