# DPS Meter for Goobies 2

DPS Meter targets Goobies 2 v1.1.1 (Steam build `27545431`) on Windows x64. Everyone in your private two- or three-player party needs this version and an online Steam client. Older versions cannot connect.

## Install or update

1. Close Goobies 2. For a GitHub release, compare the ZIP’s SHA-256 with the `sha256` field in the release’s `provenance.json`.
2. Right-click the ZIP and open **Properties**. If you see **Unblock**, select it and choose **Apply**. Extract the ZIP into a fresh folder.
3. Right-click `manage-dps-meter.ps1`, choose **Run with PowerShell**, and select **1 Install** for a new installation or **2 Update** for an older DPS Meter or seedeeps installation. The helper finds the Steam installation or asks for the game folder.
4. If you have an old development probe, move it out of `ue4ss/Mods`. Start Goobies 2 through Steam.

The helper verifies the mod files and uses the [official UE4SS v4.0.0 release](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0). If the loader is missing, the helper downloads and checks the archive. A different or incomplete loader installation needs attention before setup can continue. The helper leaves your existing loader, settings, and other mods in place.

For offline setup, put the official `UE4SS_v4.0.0.zip` beside the helper and run `.\manage-dps-meter.ps1 -Offline` from PowerShell. For a fresh manual install with the supported loader already present, copy `LimakuuDpsMeter` into `swords/Binaries/Win64/ue4ss/Mods`. Use the helper for upgrades so it can remove old files.

## Share in a private lobby

1. Form your party in Goobies 2. Everyone checks **Share co-op stats** once in the lobby. You can all do this at the same time.
2. Look for **2/2 connected** or **3/3 connected**. The count includes you. Start the run as usual. If someone is still loading, the meter keeps trying during the run.
3. Read **Total DMG**, **Kills**, **DPS**, and **Max DPS** at the top left. Total DMG adds up the hits each player’s game reports for that run. A dash means a reading is missing or stale.

Each player sends their own counters to each teammate over Steam Networking Messages. Steam handles the network route. The mod reads names and Steam identities from the game locally. Counters start flowing after everyone opts in and the party matches. If a link drops, the meter keeps retrying while you play.

Sharing starts off. It stays on between runs with the same party, and each run starts a new total. Uncheck **Share co-op stats** in the lobby to stop. Leaving the party, a detected change of teammates or lobby, or closing the game resets the selection.

## Uninstall and legacy cleanup

Close Goobies 2 and choose **3 Uninstall** in the helper. Update and Uninstall move old mod folders out of `Mods` and report the backup path. They remove known Magic Wormhole executables, companion scripts, and pairing files from DPS Meter and seedeeps installations, helper backups, and the current user’s `%LOCALAPPDATA%\Limakuu` mod folders. Custom files, separately installed tools, and the shared UE4SS loader stay in place. Cleaned backups no longer contain the old networking dependency.

If setup reports a locked file, close the game and any remaining old companion process, then retry the action. Setup skips linked folders and reports them for inspection.

## Troubleshooting

- **Waiting for Steam** means the meter is waiting for an online game session. Check that Steam is connected and everyone launched the same build through Steam.
- **Waiting for Steam IDs** or **Waiting for the party** means the game has yet to provide a complete roster. Wait for everyone to finish joining. After a party change, check **Share co-op stats** again.
- If the connected count stays low, confirm everyone has updated and opted in. The meter shows **Connecting party** while players verify the same group.
- For **Steam bridge missing**, extract a fresh ZIP and run Update. For **Requires UE4SS v4.0.0**, check that you have the official release build.
- If PowerShell closes before setup starts, open Windows PowerShell in the extracted folder and run `.\manage-dps-meter.ps1` to see the error. Check whether you unblocked the original ZIP. Follow your administrator’s [PowerShell execution policy](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_execution_policies).

Copyright © Lumikeiju. The included Lua, PowerShell, and C source is licensed under AGPL-3.0-or-later. See `LimakuuDpsMeter/LICENSE.txt`. Thanks to the UE4SS contributors.
