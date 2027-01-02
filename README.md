# Limakuu

Independent mods and utilities for [Goobies 2](https://store.steampowered.com/app/3565090/Goobies_2/), maintained by [lumikeiju](https://github.com/lumikeiju).

[![DPS Meter banner with three blobs playing around glowing green bars](mods/dps-meter/assets/dps-meter-header.png)](mods/dps-meter/README.md)

[![Skip Intro banner with a coral blob hopping between purple cliffs](mods/skip-intro/assets/skip-intro-header.png)](mods/skip-intro/README.md)

## Goobies 2 Mechanics

Ask Codex questions like `$goobies-2-mechanics Does attack speed change how often Spinner Dinner hits with Cyclone on or off?` The [skill](skills/goobies-2-mechanics/SKILL.md) reads your installed Steam build, follows Blueprint logic, and explains which conclusions still need live testing. The reader works offline after setup and leaves game files untouched.

On Windows, install Python 3.12 or later and Node.js 24 or later with npm. From the root of a Limakuu checkout, run these commands in PowerShell.

```powershell
$codex = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $HOME '.codex' }
$target = Join-Path $codex 'skills/goobies-2-mechanics'
if (Test-Path -LiteralPath $target) {
    throw "Skill already installed at $target"
} else {
    New-Item -ItemType Directory -Force -Path (Split-Path $target) | Out-Null
    Copy-Item -Recurse -LiteralPath './skills/goobies-2-mechanics' -Destination $target -ErrorAction Stop
    npm.cmd ci --prefix "$target/scripts" --ignore-scripts --no-audit --no-fund
}
```

Start a new Codex chat and ask your question. If Steam discovery fails, set `GOOBIES2_DIR` to the game folder containing `swords`. The decoder, [ooz-wasm](https://github.com/SnosMe/ooz-wasm) by Alexander Drozdov, installs separately under GPL-3.0-or-later.

## Development

Install [just](https://just.systems/), [uv](https://docs.astral.sh/uv/), and [Bun](https://bun.com/). Run `just check` to validate the repo or `just maintain` to update dependencies, apply formatting, and run the checks. See the [contributor guide](CONTRIBUTING.md).

## License

Copyright © Lumikeiju. Licensed under the [GNU Affero General Public License, version 3 or later](LICENSES/AGPL-3.0-or-later.txt).
