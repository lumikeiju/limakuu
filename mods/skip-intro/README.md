# skip-intro

**In development** · UE4SS folder `LimakuuSkipIntro`

skip-intro skips the Goobies 2 developer logo, photosensitivity warning, and intro cinematic during startup, opening the main lobby directly. It targets Goobies 2 v1.1.1 (Steam build `27545431`) with UE4SS v4.0.0. Live game verification is pending.

## Install, update, or uninstall

1. Close Goobies 2. After verifying the downloaded release ZIP, right-click it and open **Properties**. If Windows shows **Unblock**, select it and choose **Apply**. Extract the ZIP into a fresh folder.
2. Run `manage-skip-intro.ps1` with PowerShell and choose **1 Install**, **2 Update**, or **3 Uninstall**. The helper finds the Steam installation or asks for the game folder.
3. Launch the game after installation or update. Uninstall moves the mod into a backup folder under `ue4ss/skip-intro-backups`; the UE4SS loader and other mods are left untouched.

UE4SS v4.0.0 must already be installed. Windows PowerShell 5.1 is required. A setup error is shown before the helper closes; if script policy blocks it, follow the PowerShell execution policy set by your administrator.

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
