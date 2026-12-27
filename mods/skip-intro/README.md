# Skip Intro

![Skip Intro banner with a coral blob hopping between purple cliffs](assets/skip-intro-header.png)

Skip Intro skips the Goobies 2 developer logo, photosensitivity warning, and intro cinematic during startup, opening the main lobby directly.

It targets Goobies 2 v1.1.1 (Steam build `27545431`) with UE4SS v4.0.0. UE4SS folder: `LimakuuSkipIntro`.

## Install, update, or uninstall

1. Close Goobies 2.
2. Right-click the downloaded `skip-intro.zip` and open **Properties**. If **Unblock** is at the bottom, select it and then choose **Apply**.
3. Extract the ZIP into a fresh folder. Anywhere (like your Downloads folder) is fine.
4. Right click `manage-skip-intro.ps1` and choose "Run with PowerShell" and choose **1 Install**, **2 Update**, or **3 Uninstall**.
5. Launch the game after installation or update. Uninstall moves the mod into a backup folder under `ue4ss/skip-intro-backups`; the UE4SS loader and other mods are left untouched.

Requires UE4SS v4.0.0 and PowerShell.

## Development

Build the manual-install ZIP with `uv run --locked python scripts/package_skip_intro.py` from the repository root. The ZIP is written to `dist/skip-intro.zip`. Run the installer test with Windows PowerShell 5.1 after building the ZIP:

```powershell
.\mods\skip-intro\tests\test_install.ps1
```

Run the behavior test from the repository root with Lua 5.4:

```sh
lua mods/skip-intro/tests/test_main.lua
```

Run `just check` for repository checks.

Copyright © Lumikeiju. The included Lua source is licensed under AGPL-3.0-or-later. See `LimakuuSkipIntro/LICENSE.txt`.
