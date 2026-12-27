"""Check the skip-intro manual-install package contents."""

import hashlib
import json
import subprocess
import sys
from zipfile import ZipFile

from scripts.package_skip_intro import FILES


def test_package_contains_component_files(tmp_path):
    output = tmp_path / "skip-intro.zip"
    subprocess.run(
        [
            sys.executable,
            "scripts/package_skip_intro.py",
            "--output",
            str(output),
        ],
        check=True,
    )

    with ZipFile(output) as archive:
        assert set(archive.namelist()) == {
            "README.md",
            "assets/skip-intro-header.png",
            "manage-skip-intro.ps1",
            "skip-intro-paths.ps1",
            "skip-intro-package.json",
            "LimakuuSkipIntro/LICENSE.txt",
            "LimakuuSkipIntro/enabled.txt",
            "LimakuuSkipIntro/Scripts/main.lua",
        }
        for entry, source in FILES.items():
            assert archive.read(entry) == source.read_bytes()
        assert json.loads(archive.read("skip-intro-package.json")) == [
            {
                "path": entry.split("/", 1)[1],
                "sha256": hashlib.sha256(source.read_bytes()).hexdigest(),
            }
            for entry, source in FILES.items()
            if entry.startswith("LimakuuSkipIntro/")
        ]
