# Limakuu conventions

Read this file and CONTRIBUTING.md before making changes. Follow any applicable component-specific instructions.

## Development

- Keep changes focused, maintainable, and appropriately scoped.
- Follow existing project conventions.
- Avoid unnecessary dependencies, abstractions, and configuration.
- Preserve existing user changes.
- Follow the project's documented tooling and lockfile conventions.
- Never commit secrets, credentials, or machine-specific configuration.

## Quality

- Run `just check` before submitting changes.
- Report any checks that could not be completed.
- Update relevant documentation and changelogs.
- Meet WCAG 2.2 Level AA for applicable user-facing interfaces.

## Licensing

- In projects using REUSE, keep file annotations and license texts current as files change. Preserve third-party notices and attribution. Never assign or change licenses without explicit authorization.
- Where REUSE is configured, verify compliance through `just check`.

## Version control and releases

- Use Conventional Commits (`type(scope): description`).
- Name branches `type/scope/short-description`.
- Follow Semantic Versioning where applicable.
- Keep release metadata synchronized.
- Follow the main → beta → stable promotion workflow where configured.
- Never commit, push, publish, or deploy without explicit authorization.

## Changelog

- Keep the standards links and list releases newest first using `## [vX.Y.Z] (YYYY-MM-DD)`. Omit the Unreleased section.
- Use only Added, Changed, and Removed, in that order. Omit empty categories. Within each category, list the highest-impact changes first.
- Describe the net changes since the previous release. Exclude intermediate work and fixes for issues introduced and resolved during the same development cycle. Include fixes for previously released bugs under Changed.

## Component boundaries

- Each mod in `mods/<id>/` owns its source, tests, documentation, license notices, version and changelog. Keep work scoped to the requested component. Use the root changelog only for shared changes.
- Register each mod in `catalog/components.json`. Keep version values in the component. Release one component at a time and promote the tested beta bytes to stable without rebuilding.
- Share development tools in `scripts/`. Each mod must install independently without modifying another mod or the user's global UE4SS configuration.
- Keep game binaries, extracted assets, dumps, saves, player identifiers and local logs out of Git. Use synthetic fixtures for automated tests.
- Report live game tests separately from offline checks. For dps-meter, verify remote values on a guest before claiming party-wide support.
