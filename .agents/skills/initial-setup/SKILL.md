---
name: initial-setup
description: Initialize a new repository created from Peruskivi. Use once to establish project identity, select tooling, configure checks, and verify the working project.
---

# Initial setup

Work directly in the new repository. Leave the original Peruskivi checkout intact.

## 1. Establish the project brief

- Read the README, AGENTS.md, and any relevant component instructions. Inspect Git status, remotes, and existing files. Preserve history, user changes, and project assets.
- Establish the name, purpose, ownership, visibility, licensing, supported environments, and intended deliverable. Ask only about decisions that block setup.
- Choose the simplest layout and dependencies that satisfy the project. For mixed repositories, decide what each component actually needs.

## 2. Set the project identity

- Update applicable metadata, links, agent instructions, and attribution.
- For public repositories, consider a project-specific social preview image that follows GitHub’s recommended dimensions, the project’s branding, and applicable licensing requirements.
- Rename `peruskivi.code-workspace` to match the repository. Keep paths relative and use a single root unless multiple roots help. Add only relevant extension recommendations and shared project settings. Leave personal preferences and machine-specific paths out.
- Keep the local README focused on purpose, prerequisites, setup, configuration, development, and validation. Keep contribution guidance and changelogs concise.
- Centralize longer documentation in Silmarin. Link to existing pages where relevant. Do not scaffold a separate documentation site.

## 3. Configure licensing

- Follow the [REUSE specification](https://reuse.software/spec/). Confirm copyright holders and authorized licenses for each component and asset group. Never assign a license without authorization.
- Use SPDX identifiers and store complete license texts in `LICENSES/`. Preserve third-party licenses, copyright notices, and attribution.
- Prefer `REUSE.toml` for grouped file annotations. Embed SPDX copyright and license information in independently distributed files where supported. Use adjacent `.license` files where needed.
- Document how to install the REUSE tool, make it available in CI, and include `reuse lint` in `just check` so local and CI validation agree.

## 4. Select tooling

Apply these preferences only where relevant. Follow platform or SDK requirements when they constrain the choice.

- **Web and TypeScript** — Use Bun for dependency management and scripts, TypeScript for source, and Prettier for formatting. Keep `bun.lock` current.
- **Python** — Use uv for environments and dependencies, Ruff for formatting and linting, and pytest for tests. Keep `uv.lock` current for uv projects.
- **Containers** — Prefer Podman when isolation, reproducibility, or service dependencies justify containers. Keep definitions Docker-compatible and independent of the hosting provider.

Prefer maintained upstream images. For custom images, use a portable `Dockerfile` and exclude unnecessary build inputs. Use standard `compose.yaml` features when coordinating services. Keep secrets, persistent data, and host-specific settings outside images. Document startup, shutdown, and storage where applicable.

## 5. Configure quality checks

Use a root `justfile` as the common interface across stacks. Keep recipes portable and include only applicable steps. Document prerequisites and commands in the README.

- **`just maintain`** — Update dependencies within declared constraints, audit and apply compatible fixes, synchronize local installs with the lockfile, and audit again. Fix formatting if needed, then run the same checks as CI. Report unresolved findings. Keep global tool upgrades separate and explicit.
- **`just check`** — Use locked installs. Audit dependencies and check formatting. Run linters, type checks, and other scans, then run tests and verify the build. Stop on failure and leave tracked files untouched. Run this recipe in CI on pull requests and pushes to `main`.
- **`just preview`** — Open the local preview of a successful build when applicable. Keep long-running servers separate from checks and maintenance. Use `just dev` for live development when distinct.
- Configure Dependabot for the ecosystems and directories the project uses. Keep the template schedule, cooldown, and commit conventions unless the project needs different settings. Give workflows only the permissions they need.
- For user interfaces, verify applicable WCAG 2.2 AA requirements, including keyboard access, semantics and contrast.

## 6. Plan releases

- Default to `main` → `beta` → `stable`. Keep source on `main`. Where there is a deployable artifact, build and validate it once, test it in beta and promote the exact approved artifact to stable without rebuilding. For images, identify the candidate by digest.
- Keep hosting, domains, and registry choices separate from the promotion process. Configure deployment only when the project has a target. Do not push, promote, or publish without explicit authorization.
- For versioned projects, synchronize release metadata and changelogs. Scope independent releases to the affected component.
- Preserve the changelog header and follow the [changelog conventions](../../../AGENTS.md#changelog) for release entries. Replace the sample block with the first release when its version and date are known. Otherwise, leave only the header and standards links.

## 7. Clean up and verify

- Remove unused template files, setup-only guidance, dependencies, and automation. Check for stale names, placeholders, broken links, and unrelated tooling.
- Review ignore rules. Provide a secret-free `.env.example` only when configuration is needed.
- Follow the README from a clean environment where practical. Run the configured checks and build. For containers, validate configuration and smoke-test startup. Report which engines were actually tested.
- Review repository visibility, enabled features, GitHub Actions permissions, branch protections, and deployment environments. Verify that configured workflows are permitted to run. Report any required repository-level configuration changes.
- Review the final diff. Summarize the setup, checks performed, any blockers, and outstanding decisions.
