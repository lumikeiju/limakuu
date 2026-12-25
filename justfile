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
check: setup
    uv audit --locked --preview-features audit-command
    bun audit
    bun run prettier --check "{{prettier_files}}"
    uv run --no-sync ruff format --check scripts
    uv run --no-sync ruff check scripts
    uv run --no-sync reuse lint
    uv run --no-sync python -m pytest -q
    git diff --check HEAD

# Resolve compatible updates, including security fixes, then recheck.
maintain:
    uv lock --upgrade
    uv sync --locked
    uv audit --locked --preview-features audit-command
    bun update
    bun audit
    bun run prettier --write "{{prettier_files}}"
    uv run --no-sync ruff format scripts
    @just check
