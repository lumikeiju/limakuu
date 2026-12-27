"""Build the dps-meter ZIP from distributable source files."""

import argparse
import hashlib
import json
import os
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile

ROOT = Path(__file__).resolve().parents[1]
MOD = ROOT / "mods/dps-meter"
INSTALL = "LimakuuDpsMeter"
LAUNCHER_SOURCE = MOD / "windows/start-companion.c"
LAUNCHER_NAME = "dps-meter-launcher.dll"
FILES = {
    "INSTALL.md": MOD / "INSTALL.md",
    "manage-dps-meter.ps1": MOD / "windows/manage-dps-meter.ps1",
    "dps-meter-paths.ps1": MOD / "windows/dps-meter-paths.ps1",
    f"{INSTALL}/LICENSE.txt": ROOT / "LICENSES/AGPL-3.0-or-later.txt",
    f"{INSTALL}/enabled.txt": MOD / "enabled.txt",
    **{
        f"{INSTALL}/Scripts/{name}.lua": MOD / "Scripts" / f"{name}.lua"
        for name in (
            "main",
            "dps_meter_lobby",
            "dps_meter_party",
            "dps_meter_stats",
            "dps_meter_sync",
        )
    },
    **{
        f"{INSTALL}/Companion/{name}.ps1": MOD / "windows" / f"{name}.ps1"
        for name in (
            "dps-meter-dependency",
            "dps-meter-lobby",
            "dps-meter-transport",
            "start-pairing",
        )
    },
    LAUNCHER_SOURCE.name: LAUNCHER_SOURCE,
}


def build_launcher() -> bytes:
    with TemporaryDirectory() as directory:
        if os.name == "nt":
            command = ["cl", "/nologo", "/LD", "/MT", "/O2", "/W4", "/WX"]
            command += [str(LAUNCHER_SOURCE), f"/Fe:{LAUNCHER_NAME}"]
        else:
            command = ["x86_64-w64-mingw32-gcc", "-shared", "-O2", "-Wall", "-Werror"]
            command += [str(LAUNCHER_SOURCE), "-o", LAUNCHER_NAME]
        subprocess.run(command, cwd=directory, check=True)
        return (Path(directory) / LAUNCHER_NAME).read_bytes()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--output", type=Path, default=ROOT / "dist/dps-meter-manual-install.zip"
    )
    output = parser.parse_args().output
    contents = {entry: path.read_bytes() for entry, path in FILES.items()}
    contents[f"{INSTALL}/Companion/{LAUNCHER_NAME}"] = build_launcher()
    manifest = [
        {"path": entry.split("/", 1)[1], "sha256": hashlib.sha256(data).hexdigest()}
        for entry, data in contents.items()
        if entry.startswith(f"{INSTALL}/")
    ]
    contents["dps-meter-package.json"] = (
        json.dumps(manifest, indent=2) + "\n"
    ).encode()
    output.parent.mkdir(parents=True, exist_ok=True)
    with ZipFile(output, "w", compression=ZIP_DEFLATED) as archive:
        for entry, data in contents.items():
            archive.writestr(entry, data)
    print(output)


if __name__ == "__main__":
    main()
