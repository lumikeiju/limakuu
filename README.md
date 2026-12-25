# Peruskivi

_Peruskivi_ means “foundation stone” in Finnish. This lightweight, opinionated GitHub repository template gives new projects a consistent starting point for tooling, development conventions, and automation.

## Getting started

1. Select **Use this template** on GitHub.
2. Create and clone your new repository.
3. Open the repository in your preferred editor.
4. Describe what you want to build and ask your coding agent to follow the [initial-setup skill](.agents/skills/initial-setup/SKILL.md).

## Defaults

| Area                      | Preference                       |
| ------------------------- | -------------------------------- |
| JavaScript and TypeScript | Bun, TypeScript, and Prettier    |
| Python                    | uv, Ruff, and pytest             |
| Containers                | Podman with Docker compatibility |
| Task automation           | just                             |
| Continuous integration    | GitHub Actions                   |
| Release promotion         | `main` → `beta` → `stable`       |
| Licensing                 | [REUSE](https://reuse.software/) |
| Documentation             | Silmarin                         |

Apply only the tooling appropriate to each project.

## Maintenance

Install [Bun](https://bun.com/) and [just](https://just.systems/).

| Command | Purpose |
| --- | --- |
| `just` | List available commands |
| `just check` | Verify the locked installation, audit dependencies, and check formatting |
| `just maintain` | Update dependencies, apply compatible security fixes, format files, and run `just check` |

Update Bun separately with `bun upgrade`.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).
