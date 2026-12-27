set windows-shell := ["powershell.exe", "-NoProfile", "-NonInteractive", "-Command"]

prettier_files := "**/*.{md,json,yaml,yml}"

[private]
default:
    @just --list

# Install the locked development tools, including REUSE.
setup:
    uv sync --locked
    bun install --frozen-lockfile

# Run offline component checks without starting Goobies 2.
test:
    uv run --locked python -m pytest -q

# Validate the locked tools and repository without rewriting source.
check: setup audit check-format validate

# Upgrade dependencies, apply formatting, and run the full checks.
maintain: upgrade audit format validate

[private]
upgrade:
    uv sync --upgrade
    bun update

[private]
audit:
    uv audit --locked --preview-features audit-command
    bun audit

[private]
check-format:
    bun run prettier --check "{{prettier_files}}"
    uv run --no-sync ruff format --check scripts

[private]
format:
    bun run prettier --write "{{prettier_files}}"
    uv run --no-sync ruff format scripts

[private]
validate:
    uv run --no-sync ruff check scripts
    uv run --no-sync reuse lint
    uv run --no-sync python -m pytest -q
    git diff --check HEAD
