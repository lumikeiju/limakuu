function Find-SkipIntroWin64 {
    $steamRoots = @(
        try { Get-ItemPropertyValue -LiteralPath 'HKCU:/Software/Valve/Steam' -Name SteamPath -ErrorAction Stop } catch { }
        try { Get-ItemPropertyValue -LiteralPath 'HKLM:/SOFTWARE/WOW6432Node/Valve/Steam' -Name InstallPath -ErrorAction Stop } catch { }
        Join-Path ${env:ProgramFiles(x86)} 'Steam'
    ) | Where-Object { $_ } | Select-Object -Unique

    foreach ($steamRoot in $steamRoots) {
        $libraries = @($steamRoot)
        $listPath = Join-Path $steamRoot 'steamapps/libraryfolders.vdf'
        if (Test-Path -LiteralPath $listPath -PathType Leaf) {
            $libraries += Select-String -LiteralPath $listPath -Pattern '^\s*"path"\s+"([^"]+)"' |
                ForEach-Object { $_.Matches[0].Groups[1].Value.Replace('\\', '\') }
        }
        foreach ($library in $libraries) {
            $win64 = Join-Path $library 'steamapps/common/Goobies 2/swords/Binaries/Win64'
            if (Test-Path -LiteralPath (Join-Path $win64 'swords-Win64-Shipping.exe') -PathType Leaf) {
                return (Resolve-Path -LiteralPath $win64).ProviderPath
            }
        }
    }

    Write-Host 'In Steam, right-click Goobies 2 and choose Manage > Browse local files.'
    $gameFolder = (Read-Host 'Paste that folder path here, or press Enter to quit').Trim().Trim('"')
    if (!$gameFolder) { return }

    $win64 = Join-Path $gameFolder 'swords/Binaries/Win64'
    if (!(Test-Path -LiteralPath (Join-Path $win64 'swords-Win64-Shipping.exe') -PathType Leaf)) {
        throw 'That folder does not contain the Goobies 2 installation. Run the script again and use the folder Steam opens.'
    }
    return (Resolve-Path -LiteralPath $win64).ProviderPath
}
