# DPS Meter privacy and security

Sharing is off by default. Everyone in the private lobby must turn it on and pair before stats are sent. Turning it off, cancelling, or quitting ends sharing. Returning to the lobby after a run resets consent.

## What gets shared

DPS Meter sends current DPS, max DPS, kills, and temporary player numbers that identify whose stats go in each row. Player names come from each copy of the game and stay on that PC. The mod never sends Steam IDs, passwords, saves, or chat. In a three-player game, the host receives both guests’ stats and forwards them between the guests.

## How it works

- **UE4SS and Lua** read the counters from Goobies 2 and display them in its HUD. This keeps game access inside the mod, with only the readings and pairing state passed to the companion through files in your Windows user folder.
- **Windows PowerShell 5.1** runs the background companion using tools built into Windows. The companion handles networking separately from the game, connects to Magic Wormhole when pairing starts, and stops when the game closes.
- **Magic Wormhole 0.8.1** connects each guest to the host with a private invite. It provides an encrypted connection and can relay traffic when a direct connection fails, so players can pair over the internet without setting up a server or opening router ports. Its services can see connection details such as IP addresses. [Magic Wormhole documentation](https://magic-wormhole.readthedocs.io/en/latest/welcome.html) · [Rust client release](https://github.com/magic-wormhole/magic-wormhole.rs/releases/tag/0.8.1)

## What protects your stats

Each guest gets a separate, one-use invite. The companion checks that the other end has the invite secret, that both games agree on who is in the party, and that stat messages come from the paired connection in order. If game updates briefly stop, sharing pauses until fresh readings return. A disconnect ends the sharing session.

Share invite codes privately with teammates you trust. Anyone with a code can try to use it, and a paired teammate can record the stats they receive. The mod clears its temporary files on a normal shutdown. Other programs running as you can access those files, and copied invites may remain in clipboard history.

## Installation

Get the ZIP from the project’s release page. The installer checks that the files match the package list. If it needs UE4SS or Magic Wormhole, it downloads the exact versions listed in the [installation guide](INSTALL.md) and checks the downloads before extracting them. Updates back up the previous mod, and uninstalling keeps the shared UE4SS loader and other mods in place.

## Release checks

- Run `./mods/dps-meter/tests/test_sync.ps1 -Count 2 -Lua lua.exe` from the repository root and repeat with `-Count 3`. These tests cover pairing, interrupted sharing, and opt-out on one PC. Use `test_install.ps1 -Package <zip>` to check a specific installer ZIP.
- For solo HUD and lobby checks, create an empty `solo-preview.txt` in `LimakuuDpsMeter/Scripts` before launch. Preview uses sample data and keeps the companion stopped. Remove the file before pairing.
