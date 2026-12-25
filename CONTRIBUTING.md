# Contributing

## Getting started

See [README.md](README.md) for prerequisites, setup instructions, and development commands.

## Reporting issues

Use GitHub Issues for bug reports, feature requests, and suggestions.

Report security vulnerabilities privately to the maintainer. Never include credentials, secrets, or sensitive information in public reports.

## Development

- Keep changes focused and appropriately scoped.
- Follow existing code and formatting conventions.
- Name branches using `type/scope/short-description`.
- Follow [Conventional Commits](https://www.conventionalcommits.org/).
- Update relevant documentation and changelogs.
- Meet WCAG 2.2 Level AA for applicable user-facing interfaces.

## Pull requests

1. Target the `main` branch.
2. Run `just check` and resolve any failures.
3. Describe the changes, motivation, and validation performed.
4. Identify any breaking changes or additional setup requirements.

## Releases

Follow [Semantic Versioning](https://semver.org/) where applicable.

Projects using the `main` → `beta` → `stable` promotion workflow reserve `beta` and `stable` for release automation.
