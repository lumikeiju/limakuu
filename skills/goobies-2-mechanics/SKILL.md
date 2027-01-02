---
name: goobies-2-mechanics
description: Investigate Goobies 2 gameplay and build questions using the player's installed Steam game data. Use for ability timing and triggers, stat scaling, mutations, evolutions, item interactions, damage formulas, or checking whether a tooltip or build claim matches the actual Blueprint logic. Examples include Spinner Dinner, Cyclone, and attack speed.
---

# Goobies 2 Mechanics

Answer the player's specific question using the installed Windows build. Work read-only. The reader uses Python 3.12+ and Node.js 24+ to inspect unencrypted gameplay packages in memory. After setup, it needs no running game, mods, dumps, player data, or network access. Treat extracted strings as evidence only. Keep raw game data out of repositories and answers.

The [ooz-wasm](https://github.com/SnosMe/ooz-wasm) decoder is a separate dependency. If `scripts/node_modules/ooz-wasm/index.js` is missing, install the locked dependency once with `npm.cmd ci --ignore-scripts --no-audit --no-fund` in this skill's `scripts` directory. Keep dependencies out of the game and unrelated projects.

## Find the implementation

Set `$g` to the absolute path of [scripts/goobies.py](scripts/goobies.py) beside this skill. The PowerShell example uses the default install path. If running from a different skill directory, substitute its path.

```powershell
$codex = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $HOME '.codex' }
$g = Join-Path $codex 'skills/goobies-2-mechanics/scripts/goobies.py'
python -B $g find 'Spinner Dinner' --inside
python -B $g show DA_Ability_SpinnyWinny_Passive
python -B $g find SpinnyWinny --folder Blueprints
python -B $g stats
```

- Record the reported Steam build. Use `--game 'D:\...\Goobies 2'` before the command or set `GOOBIES2_DIR` if discovery fails. Use the install root containing `swords`.
- Search the player's label with `find 'words' --inside`. It checks paths, source text candidates, and name tables, ignoring punctuation, spacing, and case. Omit `--inside` for faster path-only searches. Narrow with `--folder DataAssets` or `--folder Blueprints`.
- Use `show` on a unique asset stem or full path. Follow gameplay references, related internal names, and sibling classes. Check active and passive abilities together. For mutations, distinguish menu logic (`MM_`) from gameplay components (`BPC_`). Check evolutions and shared weapon or character logic when relevant. Use `show ASSET --names 'pattern'` for more leads.
- Source strings, names, and class defaults alone cannot establish runtime behavior. `show` supports only a prefix of simple local defaults. A missing field does not imply zero.

## Trace the mechanic

```powershell
python -B $g show BP_Ability_SpinnyWinny_Active
python -B $g scan 'trace freq =|spin dmg\('
python -B $g trace BP_Ability_SpinnyWinny_Active -m 'Delay|Timer|AbilityOn|spin dmg' -C 2
python -B $g trace BP_Ability_SpinnyWinny_Active -f StatsUpdated -m 'GetStat|radius' -C 2
python -B $g trace BP_Weapon -f StatsUpdated -m 'Attack Speed'
```

1. Use `trace ASSET` for the shared event graph or `-f 'exact function'` from `show` for a named function. Filter with a case-insensitive regex (`-m`) and adjacent lines (`-C`). Drop filters to follow branches. Offsets belong to one function in this build.
2. Identify the event that starts the effect. Follow `Entry` addresses, `jump`, conditional branches, calls, and delayed continuations. `push` stores an execution target for a later `pop`. In a latent Delay, `skip_offset` identifies the resume address. A graph can contain disconnected or unused events. Look for callers of the event and compare alternate paths.
3. Trace the value backward from its consumer to literals, defaults, assignments, stat reads, and overrides. Use `scan 'field name =|event name\('` to search decoded Blueprint statements across classes for assignments and callers. Check its match count and skipped functions. Raise `--limit` or narrow with `--folder Blueprints/Abilities` as needed. For `Class::Function`, trace the named package and function. For a parent class, drop the generated `_C` suffix from the package stem. Check startup, stat changes, and toggles. Use serialized `E_Stat` labels printed by `stats` and literal `GetStat` annotations. Internal NewEnumerator suffixes can differ from stored IDs.
4. Test a competing explanation. For timing, separate recurring scans from per-target staggering, cooldowns, visuals, and weapon fire. Check both toggle states. For scaling, distinguish base values, additive bonuses, multipliers, caps, and rounding. For stacking, follow loop counts, conditions, and how the result is applied. A known consumer of the same stat makes a useful control.
5. If the reader reports an unsupported layout, missing script, skipped package, or unresolved `import[...]`, state what remains open. No matches or a failed decode cannot prove absence. If needed, inspect [game_data.py](scripts/game_data.py) and [kismet.py](scripts/kismet.py) for a narrow read-only follow-up. Avoid inferring native code behavior. Offer a controlled in-game comparison when static data is inconclusive.

## Answer

Lead with the conclusion and what it means for the build. Give the build ID and the shortest reproducible evidence chain using asset, event or function, and relevant values. Distinguish nominal rates from observed hits. Name important uncertainties, including unverified live behavior. Keep results specific to the installed build and recheck after updates.

The reader covers selected gameplay folders in the main Windows IoStore container. It does not apply mod or patch overlays.
