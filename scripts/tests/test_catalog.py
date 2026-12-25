"""Check the component registry without a game installation."""

import json
import re
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]


def validate_catalog(catalog, root):
    assert catalog["schemaVersion"] == 1
    assert catalog["components"]
    seen_ids = set()
    seen_folders = set()
    for mod in catalog["components"]:
        component = mod["id"]
        assert re.fullmatch(r"mods/[a-z0-9]+(?:-[a-z0-9]+)*", component), component
        assert component not in seen_ids, f"Duplicate component: {component}"
        seen_ids.add(component)
        assert mod["kind"] == "ue4ss-lua"
        folder = mod["installDirectory"]
        assert re.fullmatch(r"Limakuu[A-Za-z0-9]+", folder), folder
        assert folder.casefold() not in seen_folders, f"Install collision: {folder}"
        seen_folders.add(folder.casefold())
        for filename in ("README.md", "CHANGELOG.md"):
            path = root / component / filename
            assert path.is_file(), path
    assert seen_ids == {
        p.relative_to(root).as_posix() for p in (root / "mods").iterdir() if p.is_dir()
    }


def test_registered_components():
    data = (ROOT / "catalog/components.json").read_text(encoding="utf-8")
    validate_catalog(json.loads(data), ROOT)


@pytest.mark.parametrize(
    ("other_id", "other_folder", "error"),
    [
        ("mods/first", "LimakuuSecond", "Duplicate component"),
        ("mods/second", "LimakuuFIRST", "Install collision"),
        ("mods/../other", "LimakuuOther", "other"),
    ],
)
def test_reject_unsafe_components(tmp_path, other_id, other_folder, error):
    first = tmp_path / "mods/first"
    first.mkdir(parents=True)
    for name in ("README.md", "CHANGELOG.md"):
        (first / name).touch()
    mods = [
        {"id": "mods/first", "installDirectory": "LimakuuFirst", "kind": "ue4ss-lua"},
        {"id": other_id, "installDirectory": other_folder, "kind": "ue4ss-lua"},
    ]
    with pytest.raises(AssertionError, match=error):
        validate_catalog({"schemaVersion": 1, "components": mods}, tmp_path)
