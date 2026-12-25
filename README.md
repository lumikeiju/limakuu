# Limakuu

Independent mods and utilities for [Goobies 2](https://store.steampowered.com/app/3565090/Goobies_2/), maintained by [lumikeiju](https://github.com/lumikeiju).

| Component | Purpose | Status |
| --- | --- | --- |
| [seedeeps](mods/seedeeps/README.md) | Show each party member's current DPS, highest DPS and kill count | Investigating multiplayer data availability |

There are no installable mods yet. Each mod will ship separately with its own version, changelog and installation instructions.

## Development

Install [just](https://just.systems/), [uv](https://docs.astral.sh/uv/) and [Bun](https://bun.com/). CI uses uv v0.13.15 and Bun v1.5.0. From the repository root, run:

```sh
just setup
just check
```

`just setup` installs the locked development tools. `just check` verifies the lockfiles, audits dependencies, and runs formatting, REUSE and catalog checks. Prettier checks Markdown, JSON and YAML. Ruff checks Python. Installation and auditing require internet access. No game, Steam credentials or environment file is needed for repository checks.

- `just test` runs the catalog tests independently of the network audit.
- `just maintain` upgrades compatible development dependencies, audits the result, applies Prettier and Ruff formatting, and runs the checks again. Review lockfile changes before committing.
- `just` lists the available recipes.

## Organization

The [component catalog](catalog/components.json) maps each ID to its directory and UE4SS install name. The ID is the path relative to this repository. Shared tools live in `scripts/`. Each mod owns its implementation and release metadata. See [CONTRIBUTING.md](CONTRIBUTING.md) for the workflow.

## License

Copyright © Lumikeiju. The shared tools and [seedeeps](mods/seedeeps/README.md) are licensed under the [GNU Affero General Public License, version 3 or later](LICENSES/AGPL-3.0-or-later.txt). See [REUSE.toml](REUSE.toml) for file coverage.
