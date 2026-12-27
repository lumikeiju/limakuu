# DPS Meter

![DPS Meter banner with three blobs playing around glowing green bars](assets/dps-meter-header.png)

DPS Meter shows teammates’ current DPS, max DPS, and kills during private two- or three-player co-op. Three-player sharing has passed offline tests. Live verification is pending.

It targets Goobies 2 v1.1.1 (Steam build `27545431`) on Windows x64 with UE4SS v4.0.0. The UE4SS folder is `LimakuuDpsMeter`.

## Share co-op stats

Sharing is off by default. Everyone enables **Share co-op stats** in the lobby. The host sends each guest a separate invite code, and each guest enters it and selects **Join**. See the [pairing guide](INSTALL.md#share-in-a-private-lobby).

## Install, update, or uninstall

1. Close Goobies 2.
2. Right-click the downloaded `dps-meter.zip` and open **Properties**. If **Unblock** appears, select it and choose **Apply**.
3. Extract the ZIP into a fresh folder.
4. Right-click `manage-dps-meter.ps1`, choose **Run with PowerShell**, and select **1 Install**, **2 Update**, or **3 Uninstall**. Use **2 Update** if you have the earlier seedeeps beta.
5. Launch the game after installation or update.

The helper installs missing UE4SS and Magic Wormhole dependencies. See the [installation guide](INSTALL.md) for prerequisites, offline setup, and troubleshooting.

## Development

Build `dist/dps-meter-manual-install.zip` with `uv run --locked python scripts/package_dps_meter.py`. On Windows, run the command from an x64 Visual Studio developer shell with the C++ build tools. On Linux, install `x86_64-w64-mingw32-gcc`. The packager compiles and includes the launcher and its C source. See the [release checks](SECURITY.md#release-checks) for component tests and solo preview, and the [Nexus Mods disclosure](NEXUS.md) for data sharing details.

Copyright © Lumikeiju. The included Lua, PowerShell, and launcher source is licensed under AGPL-3.0-or-later. See `LimakuuDpsMeter/LICENSE.txt`.
