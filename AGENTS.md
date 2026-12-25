# Repository conventions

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

## Initial setup

When initializing a new project from this template, follow `.agents/skills/initial-setup/SKILL.md`.
