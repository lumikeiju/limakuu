# Contributing to Limakuu

Read [AGENTS.md](AGENTS.md) and the relevant component README. See [development setup](README.md#development) for prerequisites.

## Changes

1. Branch from `main` using `type/scope/short-description`. Use [Conventional Commits](https://www.conventionalcommits.org/), for example `feat(seedeeps): display party kills`.
2. Keep each mod under `mods/<id>/`. Register it in [the catalog](catalog/components.json) with a unique lower-kebab-case path and an install directory prefixed with `Limakuu`. Keep the mod independent of sibling installations. Record the approved copyright and license in [REUSE.toml](REUSE.toml). Include the applicable license text and notices in each distributable package.
3. Add component tests and update its README when behavior changes. Use the component changelog for releases and the root changelog for shared work. Leave headers alone until a version and date are known.
4. Run `just check`. For HUD changes, check readability, contrast, keyboard and controller behavior. Meet WCAG 2.2 AA where applicable.
5. Open a pull request against `main`. Identify affected components, user impact, offline checks, game build and live tests performed or outstanding.

## Releases

Version mods individually using [Semantic Versioning](https://semver.org/). The planned manual workflow builds one component from `main`, tests the checksummed ZIP in `beta`, then promotes those exact bytes to `stable` after approval. Reserve those branches for release outputs. Release automation will follow the first packageable mod.

## Reporting issues

Use [GitHub Issues](https://github.com/lumikeiju/limakuu/issues) for bugs and feature requests. Include the component, game and loader versions, and whether you were host or guest. Keep personal data, game assets and secrets out of reports. Report security concerns privately to the maintainer.
