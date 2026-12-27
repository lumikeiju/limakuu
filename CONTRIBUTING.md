# Contributing to Limakuu

Read [AGENTS.md](AGENTS.md) and the relevant component README. See [development setup](README.md#development) for prerequisites.

## Changes

1. Branch from `main` using `type/scope/short-description`. Use [Conventional Commits](https://www.conventionalcommits.org/), for example `feat(dps-meter): display party kills`.
2. Keep each mod under `mods/<id>/`. Register it in [the catalog](catalog/components.json) with a unique lower-kebab-case path and an install directory prefixed with `Limakuu`. Keep the mod independent of sibling installations. Record the approved copyright and license in [REUSE.toml](REUSE.toml). Include the applicable license text and notices in each distributable package.
3. Add component tests and update its README when behavior changes. Use the component changelog for releases and the root changelog for shared work. Leave headers alone until a version and date are known.
4. Run `just check`. For HUD changes, check readability, contrast, keyboard and controller behavior. Meet WCAG 2.2 AA where applicable.
5. Open a pull request against `main`. Identify affected components, user impact, offline checks, game build and live tests performed or outstanding.

## Releases

Version each mod independently using [Semantic Versioning](https://semver.org/). The newest release heading in the component changelog supplies the version and release notes. The catalog identifies its packager and ZIP name.

1. Merge the reviewed component and its release changelog into `main`. From `main`, Lumikeiju dispatches [Component release](.github/workflows/component-release.yml) with action `beta` and the component ID, such as `mods/dps-meter`. After checks pass, the workflow builds one ZIP and creates a GitHub prerelease with the ZIP and its SHA-256 provenance. It updates that component's files on the output-only `beta` branch.
2. Test the ZIP from the prerelease, including the component's live checks. To publish, Lumikeiju dispatches the workflow from `main` with action `stable`, selects the same component, enters the exact beta tag, and checks the confirmation box.
3. The workflow verifies the published candidate, source commit, and checksum against the beta feed. It publishes those exact ZIP bytes to the output-only `stable` branch and a component-specific GitHub Release. Existing releases and sibling feed paths are preserved.

The workflow publishes to GitHub. Beta tags use `<component>/v<version>-beta.<run>.<attempt>`, and stable tags use `<component>/v<version>`. The `beta` and `stable` environments allow dispatches from `main`, and GitHub branch and tag rules must allow the workflow token to create release outputs.

DPS Meter’s earlier beta tags remain under `mods/seedeeps`. A stable DPS Meter release requires a beta tagged under `mods/dps-meter`.

## Mod image lettering

The [font exporter](scripts/font-master.ps1) saves Goobies 2’s Font_Master Bold as a transparent PNG. It requires UE4SS v4.0.0 and [ImageMagick](https://imagemagick.org/script/download.php) on your PATH.

```powershell
$game = 'C:\path\to\SteamLibrary\steamapps\common\Goobies 2'
.\scripts\font-master.ps1 -GamePath $game -Install
.\scripts\font-master.ps1 -GamePath $game -Text 'Skip Intro' -Output .\skip-intro.png
```

Install with the game closed and export from the main menu. Remove `swords\Binaries\Win64\ue4ss\Mods\LimakuuFontExport` to uninstall the exporter.

## Reporting issues

Use [GitHub Issues](https://github.com/lumikeiju/limakuu/issues) for bugs and feature requests. Include the component, game and loader versions, and whether you were host or guest. Keep personal data, game assets and secrets out of reports. Report security concerns privately to the maintainer.
