# DPS Meter on Nexus Mods

DPS Meter uses the game’s Steam connection to share Total DMG, Kills, DPS, and Max DPS directly between players who enable sharing in a private two- or three-player lobby. The mod checks Steam identities against the game roster and exchanges temporary session tokens and sequence numbers. Steam determines the route and may use a relay. Sharing stays on between runs with the same party. The [privacy guide](SECURITY.md) describes the data flow and limits. [Nexus Mods File Submission Guidelines](https://help.nexusmods.com/article/28-file-submission-guidelines)

**DPS Meter - Manual Install** is a ZIP containing the Lua mod, a Windows x64 Steam bridge DLL, the corresponding AGPL-licensed source, a PowerShell installer, and installation instructions. Install and Update can download and verify the official UE4SS v4.0.0 release if missing. Update and Uninstall clean up the former Magic Wormhole companion and pairing files.

OpenAI Codex contributed runtime code, tests, packaging, and documentation. The DPS Meter banner uses AI-generated artwork with lettering rendered in the game’s font.
