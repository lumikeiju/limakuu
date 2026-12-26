# seedeeps

**In development** · UE4SS folder `LimakuuSeedeeps`

seedeeps shows your teammates’ kills, current DPS, and max DPS on the Goobies 2 HUD during a private two- or three-player run. Every player opts in from the lobby before exchanging stats. The game host gets a separate code for each guest.

- [Install, update, uninstall, and pair](INSTALL.md)
- [Security review and release checks](SECURITY.md)
- [Nexus Mods submission notes](NEXUS.md)

## Development

Build the helper and manual-install package with `uv run --locked python scripts/package_seedeeps.py` from the repository root. The ZIP is written to `dist/seedeeps-manual-install.zip`. Run `just check` for repository checks. Run the component’s Lua tests from the repository root with Lua 5.4, and run the PowerShell tests with Windows PowerShell 5.1. The installer test uses the generated ZIP. The network test uses only local loopback and synthetic player numbers.

To try the HUD and lobby controls without a peer, create an empty `solo-preview.txt` in the installed `LimakuuSeedeeps/Scripts` folder before launching the game. Remove it before pairing. The preview uses sample values and does not start the companion.

The development probe in `dev/probe.lua` remains available for checking replication on a game update. Install it as `LimakuuSeedeepsValidation/Scripts/main.lua`, add `Scripts/seedeeps_stats.lua` beside it with the original name, and add an empty `enabled.txt` at the validation folder root. Create an empty `capture.txt` beside the probe during a run to request a capture. Keep game metadata and captures in `local-storage/`.

## Verification history

On Goobies 2 v1.1.1 (Steam build `27545431`), the local parser matched all 256 HUD samples in a two-player run. Remote pawn reads returned zero DPS and no kill entry. A separate two-player prototype carried nonzero stats in both directions. The current party implementation uses the locally replicated `PlayerId` to match each received row to its pawn. Verify that field from the host and both guests before advertising live three-player support. See the [release checks](SECURITY.md#release-checks).
