# DPS Meter for Goobies 2

DPS Meter displays your teammates’ kills, current DPS, and max DPS in the HUD during a private two- or three-player run. This build targets Goobies 2 v1.1.1 on Windows x64 (Steam build `27545431`). Three-player sharing has passed offline tests. Live verification of this build is pending.

## Install or update

1. Close Goobies 2. After verifying the downloaded release ZIP, right-click it and open **Properties**. If Windows shows **Unblock**, select it and choose **Apply**. Extract the ZIP into a fresh folder.
2. Right-click `manage-dps-meter.ps1`, choose **Run with PowerShell**, and select **1 Install** or **2 Update**. The helper finds the Steam installation or asks you for the game folder. It downloads and verifies missing UE4SS v4.0.0 and Magic Wormhole 0.8.1 Windows x64 files from their official GitHub releases. It reuses an existing UE4SS installation and a verified Magic Wormhole binary where available. [UE4SS release](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0) · [Magic Wormhole release](https://github.com/magic-wormhole/magic-wormhole.rs/releases/tag/0.8.1)
3. Launch Goobies 2. If you have an old development probe, move its folder out of `ue4ss/Mods` first. The bundled launcher starts the companion with Windows PowerShell 5.1 in the background, without opening a console.

If you installed a seedeeps beta, choose **2 Update**. The helper backs up `LimakuuSeedeeps` outside `Mods` and installs `LimakuuDpsMeter` in its place. For a manual upgrade, move `LimakuuSeedeeps` out of `Mods` before copying in the new folder.

To verify a GitHub release ZIP, compare its SHA-256 with the `sha256` field in the release’s `provenance.json`. A setup error returns you to the menu or waits for Enter before exiting. If Windows rejects the script before setup starts, open Windows PowerShell in the extracted folder and run `.\manage-dps-meter.ps1` to see the error. If PowerShell says the script is unsigned, check that you unblocked the original ZIP and extracted it into a fresh folder. If the error persists, follow your administrator’s script policy. [Microsoft PowerShell execution policies](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_execution_policies)

For offline setup, put the official `UE4SS_v4.0.0.zip` and `magic-wormhole-cli-x86_64-pc-windows-gnu.tgz` beside the helper and run `./manage-dps-meter.ps1 -Offline` from PowerShell. For a manual install with UE4SS already set up, copy `LimakuuDpsMeter` into `swords/Binaries/Win64/ue4ss/Mods` and put the official, extracted `wormhole-rs.exe` in its `Companion` folder.

To uninstall, close the game and choose **3 Uninstall**. The helper moves DPS Meter out of `Mods` and reports the backup path. UE4SS is shared by other mods and stays installed.

## Share in a private lobby

1. Form a private two- or three-player lobby. Everyone installs DPS Meter and individually checks **Share co-op stats**. The game host gets an invite automatically. Each guest enters their own invite and chooses **Join**. With two guests, the next invite appears once the first guest pairs.
2. Wait for each guest to pair before starting the run. Everyone must opt in and the in-game rosters must match before the mod sends any stats. Stats appear with the game’s teammate health bars when available, and otherwise on the right side of the HUD. The stat row uses the name already shown above a single health bar. Rows under multiple health bars or on the right keep their own labels. A dash means that a reading is unavailable.
3. Uncheck **Share co-op stats** in the lobby, choose **Cancel / disconnect**, or quit the game to end sharing. Returning to the lobby after sharing in a run resets consent.

The companion starts with the game and stays local until someone opts in and starts pairing. Magic Wormhole uses an internet rendezvous service and may relay the link. Each participant sends three counters and temporary in-run player numbers. In three-player co-op the game host forwards each guest’s readings to the other guest. Player names are read from the local game for display. The mod uses the clipboard only when you choose **Copy code** or **Paste code**. Use a private message to share each invite with its intended guest.

Copyright © Lumikeiju. The included Lua, PowerShell, and launcher source is licensed under AGPL-3.0-or-later. See `LimakuuDpsMeter/LICENSE.txt`. Thanks to the UE4SS and Magic Wormhole Rust CLI contributors.
