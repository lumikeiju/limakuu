"""Check the DPS Meter release payload without a compiler or game installation."""

import hashlib
import json
import re
import sys
from zipfile import ZipFile

from scripts import package_dps_meter as package


def test_steam_package(tmp_path, monkeypatch):
    output = tmp_path / "dps-meter.zip"
    monkeypatch.setattr(sys, "argv", ["package_dps_meter", "--output", str(output)])
    monkeypatch.setattr(package, "build_bridge", lambda: b"synthetic Steam module")
    package.main()

    payload = {
        "enabled.txt",
        "LICENSE.txt",
        "Scripts/main.lua",
        "Scripts/dps_meter_lobby.lua",
        "Scripts/dps_meter_party.lua",
        "Scripts/dps_meter_stats.lua",
        "Scripts/dps_meter_steam.lua",
        "Scripts/dps_meter_sync.lua",
        "Scripts/dps-meter-steam.dll",
    }
    with ZipFile(output) as archive:
        assert set(archive.namelist()) == {
            "INSTALL.md",
            "manage-dps-meter.ps1",
            "dps-meter-paths.ps1",
            "dps-meter-package.json",
            "dps-meter-steam.c",
            *(f"LimakuuDpsMeter/{path}" for path in payload),
        }
        for entry, source in package.FILES.items():
            assert archive.read(entry) == source.read_bytes()
        manifest = json.loads(archive.read("dps-meter-package.json"))
        assert len(manifest) == len(payload)
        assert {entry["path"]: entry["sha256"] for entry in manifest} == {
            path: hashlib.sha256(archive.read(f"LimakuuDpsMeter/{path}")).hexdigest()
            for path in payload
        }
        for path in payload:
            data = archive.read(f"LimakuuDpsMeter/{path}").lower()
            assert b"wormhole" not in data and b"start-pairing" not in data


def test_loader_build_matches_installer():
    source = package.BRIDGE_SOURCE.read_text(encoding="utf-8")
    digest = source.split("unsigned char expected[] = {", 1)[1].split("}", 1)[0]
    loader_hash = "".join(re.findall(r"0x([a-f0-9]{2})", digest)).upper()
    assert len(loader_hash) == 64
    installer = package.FILES["manage-dps-meter.ps1"].read_text(encoding="utf-8")
    assert loader_hash in installer
