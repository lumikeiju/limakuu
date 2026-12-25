set windows-shell := ["powershell.exe", "-NoProfile", "-NonInteractive", "-Command"]

[private]
default:
    @just --list

# Update compatible dependencies, fix advisories and format before validation.
maintain:
    bun update
    bun audit fix
    bun run prettier --write .
    @just check

# Verify the locked install, dependencies and formatting without editing source.
check:
    bun install --frozen-lockfile
    bun audit
    bun run prettier --check .
