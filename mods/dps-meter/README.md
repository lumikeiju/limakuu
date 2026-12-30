# DPS Meter

![DPS Meter banner with three blobs playing around glowing green bars](assets/dps-meter-header.png)

DPS Meter adds a table at the top left of the Goobies 2 HUD for private two- and three-player co-op. Each row shows a player’s Total DMG, Kills, DPS, and Max DPS. The table is independent of the player cards, so their death and revival animations leave it in place.

The target is Goobies 2 v1.1.1 (Steam build `27545431`) on Windows x64 with the official UE4SS v4.0.0 release build. The mod folder is `LimakuuDpsMeter`.

## Share co-op stats

Everyone needs the same version. Form your party and have everyone check **Share co-op stats** in the lobby. When the count reaches **2/2 connected** or **3/3 connected**, start your run. Each player sends their own counters directly to their teammates through Steam. Sharing is off by default and stays on between runs with the same party until you turn it off, leave, or close the game.

The meter retries dropped links automatically. A dash means a reading is unavailable. See the [lobby guide](INSTALL.md#share-in-a-private-lobby) for connection states and the [privacy guide](SECURITY.md) for what gets shared.

## Install, update, or uninstall

1. Close Goobies 2.
2. Right-click the downloaded ZIP and open **Properties**. If **Unblock** appears, select it and choose **Apply**.
3. Extract the ZIP into a fresh folder.
4. Right-click `manage-dps-meter.ps1`, choose **Run with PowerShell**, and select **1 Install**, **2 Update**, or **3 Uninstall**.
5. Launch the game after installation or update.

Use **2 Update** for any previous DPS Meter or seedeeps installation. Update and Uninstall clean up the old Magic Wormhole companion and pairing files. Only UE4SS may need to be downloaded. See the [installation guide](INSTALL.md) for verification, offline setup, and troubleshooting.

## Development

Build `dist/dps-meter-manual-install.zip` with `uv run --locked python scripts/package_dps_meter.py`. On Windows, use an x64 Visual Studio developer shell with the C++ build tools. On Linux, install `x86_64-w64-mingw32-gcc`. The packager compiles the Steam bridge and includes its C source. See the [release checks](SECURITY.md#release-checks) for the offline tests, solo preview, and required live verification, and the [Nexus Mods disclosure](NEXUS.md) for distribution details.

Copyright © Lumikeiju. The included Lua, PowerShell, and C source is licensed under AGPL-3.0-or-later. See `LimakuuDpsMeter/LICENSE.txt`.
