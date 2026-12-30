# DPS Meter privacy and security

Sharing is off by default. Everyone checks **Share co-op stats** in a private co-op lobby. The selection lasts for that party across runs. Turning it off stops local sharing immediately. A detected change of teammates, Steam account, host role, or lobby resets it. Quitting clears the in-memory state.

## What gets shared

Each player sends their own total damage, kills, current DPS, and max DPS to each teammate. In a trio, the guests exchange readings directly. Messages also contain a protocol identifier, message type, lobby or run phase, party size, temporary random tokens, and sequence numbers for confirming fresh responses. Lobby messages carry no counters.

Steam uses account identities to route messages and identify their senders. The mod reads player names, Steam IDs, and the current lobby ID locally. It never includes those identifiers, chat, passwords, or saves in its payload. It writes no pairing files, uses no clipboard, and starts no helper process during play. A teammate can record or misreport readings. Only share with people you trust.

## How connections work

- The bundled Windows x64 bridge uses the game’s existing Steam client and [Steam Networking Messages](https://partner.steamgames.com/doc/api/ISteamNetworkingMessages). Steam chooses the network route, which can include a Valve relay. The mod uses its own channel and leaves the game in charge of Steam startup, shutdown, and callbacks.
- The bridge checks the UE4SS build before using its C++ exports. It reads the existing [Steam lobby membership](https://partner.steamgames.com/doc/api/ISteamMatchmaking#GetLobbyMemberByIndex) when available. It checks the local account and Goobies 2 app ID and verifies everyone against the game’s replicated player states before sending counters. The mod sends only to the active roster and checks the sender supplied by Steam. Matching display names have no role in identity checks.
- New opt-ins and runs use fresh random tokens. Each link must acknowledge a recent message. In a trio, peers must agree on the third participant’s token before sharing starts. The meter rejects unrelated, duplicate, out-of-order, and expired readings.
- Snapshots replace older readings. Each game checks for messages about four times per second. A link without a recent round trip expires after 2.5 seconds, and the meter retries automatically. A healthy pair can continue through another link’s interruption. A received departure message requires the group to agree again. Even if the message is lost, the departing player immediately stops sending, and old readings expire. If Steam or the game roster is unavailable, the mod pauses transmission.

## Installation

Use the release ZIP and verify its SHA-256 against the release provenance. The installer checks the package manifest. UE4SS v4.0.0 is the only prerequisite it can download, and the helper verifies its SHA-256 before extraction. The native bridge depends on the exact release build. Other builds require a separate compatibility review.

Update and Uninstall remove known legacy networking files only after the installation change succeeds. The helper scopes cleanup to the current user’s mod data, the two supported mod folder names, and their installer-managed backups. It skips reparse points and warns if files are locked. See the [installation guide](INSTALL.md#uninstall-and-legacy-cleanup).

## Release checks

### Offline

1. Run `just check` from the repository root. Run each `mods/dps-meter/tests/test_*.lua` file with Lua 5.4. These tests use synthetic players, game objects, and message queues.
2. In an x64 Visual Studio developer shell, create `dist` if necessary and run `cl /nologo /MT /W4 /WX mods/dps-meter/tests/test_steam_bridge.c bcrypt.lib /Fo:dist/test-bridge.obj /Fe:dist/test-bridge.exe /link /IMPLIB:dist/test-bridge.lib`, then `.\dist\test-bridge.exe`. This checks the native bridge against test doubles.
3. Build the ZIP as described in the [README](README.md#development). In Windows PowerShell 5.1, run `.\mods\dps-meter\tests\test_install.ps1 -Package <zip>`. Add `-LoaderArchive <UE4SS_v4.0.0.zip>` to test with the official archive. The fixture isolates install, migration, cleanup, rollback, and removal from the real game.

### Solo preview

To preview layout in the game without sharing, create an empty `solo-preview.txt` in `LimakuuDpsMeter/Scripts` before launch. Check the menu and start a solo run for three sample rows. Remove the file before multiplayer testing.

### Live multiplayer

- Test two and three players using the exact candidate ZIP. Check simultaneous opt-in, a late opt-in, and opt-out. Verify independently on each guest that both remote rows follow their respective players. Compare all four values with their source games and compare Total DMG with a known series of hits.
- Check the table through death, spectating, revival, and a second run. Verify that the total resets once per run. Check that a changed party resets sharing.
- Interrupt a peer connection without disbanding the game. Confirm that stale readings clear, healthy peers continue, and the link recovers without a lobby visit.
- Check the checkbox with mouse, keyboard, and controller. Verify focus, accessible text, readability, contrast, and placement across HUD scales, aspect ratios, long names, and large totals. Check that submenus hide the control and that the HUD never consumes input.
