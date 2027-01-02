"""Verify cooked package and Blueprint decoding with synthetic bytes."""

import importlib
import struct
from pathlib import Path
from types import SimpleNamespace

import pytest

SKILL_SCRIPTS = (
    Path(__file__).resolve().parents[2] / "skills" / "goobies-2-mechanics" / "scripts"
)


@pytest.fixture
def readers(monkeypatch):
    monkeypatch.syspath_prepend(str(SKILL_SCRIPTS))
    return importlib.import_module("game_data"), importlib.import_module("kismet")


def name_table():
    narrow = b"SampleFunction"
    wide = "Näyte".encode("utf-16-le")
    return (
        struct.pack("<II8x16x", 2, len(narrow) + len(wide))
        + struct.pack(">HH", len(narrow), 0x8000 | (len(wide) // 2))
        + narrow
        + wide
    )


def function_package(code, vm_size):
    names = name_table()
    body = bytes(18) + struct.pack("<II", vm_size, len(code)) + code + bytes(4)
    function_class = 0xC000000000000001
    export = struct.pack("<QQII8xQQQQ8x", 0, len(body), 0, 0, function_class, 0, 0, 0)
    commands = struct.pack("<4I", 0, 0, 0, 1)  # Create, then serialize the export.
    export_offset = 44 + len(names)
    bundle_offset = export_offset + len(export)
    header_size = bundle_offset + len(commands)
    header = struct.pack(
        "<11I",
        0,
        header_size,
        0,
        0,
        0,
        0,
        export_offset,
        export_offset,
        export_offset,
        bundle_offset,
        header_size,
    )
    return SimpleNamespace(native={function_class: "Function"}), (
        header + names + export + commands + body
    )


def test_package_decodes_numbered_name_and_vm_branch(readers):
    game_data, kismet = readers
    code = (
        b"\x07"
        + struct.pack("<I", 29)
        + b"\x28"  # Conditional jump on false.
        + b"\x46"
        + struct.pack("<i", 1)  # Call the local function.
        + b"\x21"
        + struct.pack("<II", 1, 3)
        + b"\x16"  # Numbered name argument.
        + b"\x53"  # End of script.
    )
    game, data = function_package(code, vm_size=30)
    package = game_data.Package(game, "/Synthetic/Fixture", data)

    assert kismet.functions(package) == {1: "SampleFunction"}
    assert kismet.decode(package, 1) == {
        0: "jump_if_not 0x1d false",
        6: "SampleFunction(Näyte#2)",
        29: "end",
    }


def test_names_reject_truncated_utf16_payload(readers):
    game_data, _ = readers
    with pytest.raises(ValueError, match="Truncated or unsupported name table"):
        game_data.names_at(name_table()[:-1], 0)


def test_decode_rejects_truncated_integer(readers):
    _, kismet = readers
    with pytest.raises(ValueError, match="Truncated expression at 0x1"):
        kismet.decode_body(b"\x1d\x01", 5, None)


def test_decode_rejects_branch_into_operand(readers):
    _, kismet = readers
    code = b"\x06" + struct.pack("<I", 2) + b"\x53"
    with pytest.raises(ValueError, match=r"unresolved jumps [{]2[}]"):
        kismet.decode_body(code, 6, None)
