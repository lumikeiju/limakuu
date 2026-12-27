"""Build the skip-intro ZIP from distributable source files."""

import argparse
import hashlib
import json
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

ROOT = Path(__file__).resolve().parents[1]
MOD = ROOT / "mods/skip-intro"
INSTALL = "LimakuuSkipIntro"
FILES = {
    "README.md": MOD / "README.md",
    "assets/skip-intro-header.png": MOD / "assets/skip-intro-header.png",
    "manage-skip-intro.ps1": MOD / "windows/manage-skip-intro.ps1",
    "skip-intro-paths.ps1": MOD / "windows/skip-intro-paths.ps1",
    f"{INSTALL}/LICENSE.txt": ROOT / "LICENSES/AGPL-3.0-or-later.txt",
    f"{INSTALL}/enabled.txt": MOD / "enabled.txt",
    f"{INSTALL}/Scripts/main.lua": MOD / "Scripts/main.lua",
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "dist/skip-intro.zip")
    output = parser.parse_args().output
    contents = {entry: path.read_bytes() for entry, path in FILES.items()}
    manifest = [
        {
            "path": entry.split("/", 1)[1],
            "sha256": hashlib.sha256(data).hexdigest(),
        }
        for entry, data in contents.items()
        if entry.startswith(f"{INSTALL}/")
    ]
    contents["skip-intro-package.json"] = (
        json.dumps(manifest, indent=2) + "\n"
    ).encode()
    output.parent.mkdir(parents=True, exist_ok=True)
    with ZipFile(output, "w", compression=ZIP_DEFLATED) as archive:
        for entry, data in contents.items():
            archive.writestr(entry, data)
    print(output)


if __name__ == "__main__":
    main()
