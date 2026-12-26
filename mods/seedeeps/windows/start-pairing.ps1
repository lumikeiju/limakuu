#requires -Version 5.1

param([int]$GameId)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'seedeeps-dependency.ps1')
. (Join-Path $PSScriptRoot 'seedeeps-transport.ps1')
. (Join-Path $PSScriptRoot 'seedeeps-lobby.ps1')

try {
    $game = Get-Process -Id $GameId -ErrorAction Stop
    $win64 = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../../..')).ProviderPath
    $gamePath = Join-Path $win64 'swords-Win64-Shipping.exe'
    if ($game.Path -ne $gamePath -or !(Test-Path -LiteralPath (Join-Path $PSScriptRoot '../enabled.txt') -PathType Leaf)) { return }
    $forwarder = Get-SeedeepsForwarder (Join-Path $PSScriptRoot 'wormhole-rs.exe')
    if ($forwarder) {
        $localData = [Environment]::GetFolderPath('LocalApplicationData')
        if (!$localData) { return }
        $bridge = $localData
        foreach ($folder in @('Limakuu', 'seedeeps')) {
            $bridge = Join-Path $bridge $folder
            $directory = [IO.Directory]::CreateDirectory($bridge)
            if ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint) { return }
        }
        Start-SeedeepsLobby $bridge $forwarder $game
    }
} catch [IO.IOException] { } # The active companion may already hold its session lock.
