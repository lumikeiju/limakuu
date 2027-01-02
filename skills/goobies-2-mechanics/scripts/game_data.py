"""Read gameplay packages from the Windows Steam release of Goobies 2 in memory."""

import os
import re
import struct
import subprocess
from functools import cached_property
from pathlib import Path

HERE = Path(__file__).resolve().parent
MANIFEST = "appmanifest_3565090.acf"
PAKS = Path("swords/Content/Paks")
MAIN = "swords-Windows"
MAGIC = b"-==--==--==--==-"


def check(condition, message):
    if not condition:
        raise ValueError(message)


def libraries():
    # The Steam registry key may be unavailable to a sandboxed agent.
    roots = {
        Path(os.environ.get("ProgramFiles(x86)", "C:/Program Files (x86)")) / "Steam",
    }
    if os.environ.get("STEAM_PATH"):
        roots.add(Path(os.environ["STEAM_PATH"]))
    if os.name == "nt":
        import winreg

        try:
            with winreg.OpenKey(
                winreg.HKEY_CURRENT_USER, r"Software\Valve\Steam"
            ) as key:
                roots.add(Path(winreg.QueryValueEx(key, "SteamPath")[0]))
        except OSError:
            pass
    for root in roots.copy():
        vdf = root / "steamapps/libraryfolders.vdf"
        if vdf.is_file():
            for value in re.findall(
                r'"path"\s+"([^"]+)"', vdf.read_text(encoding="utf-8-sig")
            ):
                roots.add(Path(value.replace("\\\\", "\\")))
    return sorted(p / "steamapps" for p in roots)


def manifest(folder):
    path = folder / MANIFEST
    if not path.is_file():
        return {}
    return dict(
        re.findall(
            r'"(buildid|installdir)"\s+"([^"]+)"', path.read_text(encoding="utf-8-sig")
        )
    )


def installation(game):
    game = game or os.environ.get("GOOBIES2_DIR")
    if game:
        root = Path(game).expanduser().resolve()
        info = manifest(root.parent.parent)
        build = info.get("buildid") if info.get("installdir") == root.name else None
    else:
        matches = {}
        for folder in libraries():
            info = manifest(folder)
            if "installdir" in info:
                location = folder / "common" / info["installdir"]
                if (location / PAKS / (MAIN + ".utoc")).is_file():
                    matches[location.resolve()] = info.get("buildid")
        check(
            len(matches) == 1,
            f"Found {len(matches)} installations. Supply --game with the Goobies 2 installation folder.",
        )
        root, build = next(iter(matches.items()))
    check(
        (root / PAKS / (MAIN + ".utoc")).is_file(),
        f"Goobies 2 content not found under {root}",
    )
    return root / PAKS, build or "unknown"


def u32(data, pos):
    return struct.unpack_from("<I", data, pos)[0]


def names_at(data, pos):
    count, length = struct.unpack_from("<II", data, pos)
    hdr = pos + 16 + count * 8
    cursor = hdr + count * 2
    end = cursor + length
    check(end <= len(data), "Truncated or unsupported name table")
    names = []
    for i in range(count):
        code = struct.unpack_from(">H", data, hdr + 2 * i)[0]
        width = 1 + (code >> 15)
        stop = cursor + (code & 32767) * width
        names.append(data[cursor:stop].decode("utf-16-le" if width == 2 else "utf-8"))
        cursor = stop
    check(cursor == end, "Name table size mismatch")
    return names, end


def index(data):
    check(
        data[:16] == MAGIC and data[16] == 5 and u32(data, 20) == 144,
        "Unsupported IoStore version",
    )
    n, blocks, entry, methods, width, unit, size = struct.unpack_from("<7I", data, 24)
    flags = data[80]
    check(not flags & 2, "Encrypted containers are unsupported")
    check(
        flags & 8 and entry == 12 and unit == 65536 and u32(data, 52) == 1,
        "Unsupported container layout",
    )
    block_pos = 144 + n * 22 + 4 * (u32(data, 84) + u32(data, 96))
    codec_pos = block_pos + blocks * entry
    check(
        methods == 1 and data[codec_pos : codec_pos + width].rstrip(b"\0") == b"Oodle",
        "Unsupported compression",
    )
    p = codec_pos + methods * width
    if flags & 4:
        p += 4 + 2 * u32(data, p) + 20 * blocks
    end = p + size
    check(end <= len(data), "Truncated container index")
    p += 4 + u32(data, p)
    dirs = u32(data, p)
    dir_pos = p + 4
    p = dir_pos + 16 * dirs
    files = u32(data, p)
    file_pos = p + 4
    p = file_pos + 12 * files
    count = u32(data, p)
    p += 4
    names = []
    for _ in range(count):
        length = u32(data, p)
        p += 4
        check(
            0 < length <= end - p and data[p + length - 1] == 0,
            "Invalid directory name",
        )
        names.append(data[p : p + length - 1].decode())
        p += length
    check(p == end, "Unexpected directory index size")

    missing = 0xFFFFFFFF
    pending = [(0, "")]
    visited, seen = set(), set()
    entries, ids = {}, {}

    def bounds(chunk):
        off = 144 + n * 12 + 10 * chunk
        start = int.from_bytes(data[off : off + 5], "big")
        length = int.from_bytes(data[off + 5 : off + 10], "big")
        check(
            0 < length <= 32 * 1024 * 1024 and start + length <= blocks * unit,
            "Unsupported chunk bounds",
        )
        return start, length

    prefix = "swords/Content/"
    while pending:
        ident, parent = pending.pop()
        check(ident < dirs and ident not in visited, "Invalid directory link")
        visited.add(ident)
        name, child, sibling, fi = struct.unpack_from("<4I", data, dir_pos + 16 * ident)
        folder = parent if name == missing else parent + names[name] + "/"
        if sibling != missing:
            pending.append((sibling, parent))
        if child != missing:
            pending.append((child, folder))
        while fi != missing:
            check(fi < files and fi not in seen, "Invalid file link")
            seen.add(fi)
            fn, fi, chunk = struct.unpack_from("<3I", data, file_pos + 12 * fi)
            path = (folder + names[fn]).removeprefix(prefix)
            if (
                folder.startswith(prefix)
                and path.startswith(
                    ("Blueprints/", "DataAssets/", "Structs/", "Enums/", "Curves/")
                )
                and path.endswith(".uasset")
            ):
                check(chunk < n and path[:-7] not in entries, "Ambiguous asset index")
                entries[path[:-7]] = bounds(chunk)
                ids[struct.unpack_from("<Q", data, 144 + 12 * chunk)[0]] = path[:-7]
    check(len(seen) == files and entries, "Incomplete asset directory")
    headers = [i for i in range(n) if data[144 + 12 * i + 11] == 6]
    check(len(headers) == 1 and len(ids) == len(entries), "Unexpected package IDs")
    return entries, block_pos, unit, ids, bounds(headers[0])


def decompress(buf):
    check(
        (HERE / "node_modules/ooz-wasm/index.js").is_file(),
        "Missing ooz-wasm. See the setup instructions in SKILL.md.",
    )
    return subprocess.run(
        ["node", "--permission", f"--allow-fs-read={HERE}", str(HERE / "inflate.mjs")],
        cwd=HERE,
        input=buf,
        stdout=subprocess.PIPE,
        check=True,
        timeout=60,
        env={
            k: v
            for k, v in os.environ.items()
            if k.upper() not in ("NODE_OPTIONS", "NODE_PATH")
        },
    ).stdout


class Game:
    def __init__(self, game=None):
        self.paks, self.build = installation(game)
        self.toc = (self.paks / (MAIN + ".utoc")).read_bytes()
        self.paths, self.block_pos, self.unit, self.by_id, self.header = index(self.toc)
        self.symbols = {}

    def resolve(self, name):
        name = name.replace("\\", "/").removesuffix(".uasset").lower()
        matches = [
            p for p in self.paths if p.lower() == name or p.lower().endswith("/" + name)
        ]
        check(
            len(matches) == 1,
            f"Expected one asset for {name!r}. Use find and specify the exact stem or path. {matches[:5]}",
        )
        return matches[0]

    def read_many(self, paths, entries=None):
        """Decode short batches in one node invocation. Never save game data."""
        entries = self.paths if entries is None else entries
        packed = bytearray()
        pieces = {}
        expect = 0
        with (self.paks / (MAIN + ".ucas")).open("rb") as stream:
            for path in paths:
                start, size = entries[path]
                pieces[path] = []
                for j in range(start // self.unit, (start + size - 1) // self.unit + 1):
                    pos = self.block_pos + 12 * j
                    offset, cs, us, mode = (
                        int.from_bytes(self.toc[pos + a : pos + b], "little")
                        for a, b in ((0, 5), (5, 8), (8, 11), (11, 12))
                    )
                    check(
                        0 < cs <= self.unit and 0 < us <= self.unit and mode in (0, 1),
                        "Bad block header",
                    )
                    stream.seek(offset)
                    payload = stream.read(cs)
                    check(len(payload) == cs, "Truncated archive block")
                    if mode:
                        packed.extend(struct.pack("<II", cs, us))
                        packed.extend(payload)
                        pieces[path].append(slice(expect, expect + us))
                        expect += us
                    else:
                        check(cs == us, "Invalid raw block size")
                        pieces[path].append(payload)
        raw = decompress(packed) if packed else b""
        check(len(raw) == expect, "Unexpected decompressed length")
        for path, parts in pieces.items():
            start, size = entries[path]
            start %= self.unit
            payload = b"".join(raw[x] if isinstance(x, slice) else x for x in parts)
            check(len(payload) >= start + size, "Incomplete gameplay asset")
            yield path, payload[start : start + size]

    def package(self, name):
        path, data = next(self.read_many([self.resolve(name)]))
        return Package(self, path, data)

    @cached_property
    def dependencies(self):
        """Link imported package indices through the v2 IoContainerHeader."""
        _, data = next(self.read_many(["header"], {"header": self.header}))
        check(data[:4] == b"nCoI" and u32(data, 4) == 2, "Unsupported container header")
        count = u32(data, 16)
        start = 24 + count * 8
        end = start + u32(data, start - 4)
        check(start + count * 24 <= end <= len(data), "Invalid package store")
        result = {}
        for i, (key,) in enumerate(struct.iter_unpack("<Q", data[20 : start - 4])):
            if key not in self.by_id:
                continue
            pos = start + i * 24 + 8
            n, rel = struct.unpack_from("<II", data, pos)
            pos += rel
            check(pos + 8 * n <= end, "Invalid reference list")
            result[self.by_id[key]] = [
                self.by_id.get(v)
                for (v,) in struct.iter_unpack("<Q", data[pos : pos + 8 * n])
            ]
        return result

    def link(self, path):
        deps = self.dependencies[path]
        missing = {p for p in deps if p and p not in self.symbols}
        for target, data in self.read_many(missing):
            self.symbols[target] = Package(self, target, data).public
        return [self.symbols.get(p, {}) for p in deps]

    @cached_property
    def native(self):
        toc = (self.paks / "global.utoc").read_bytes()
        check(
            toc[:16] == MAGIC and toc[16] == 5 and not toc[80] & 3,
            "Unsupported global package",
        )
        data = (self.paks / "global.ucas").read_bytes()
        names, p = names_at(data, 0)
        count = u32(data, p)
        p += 4
        check(0 <= len(data) - p - count * 32 < 16, "Unexpected global name layout")
        return {
            idx: names[ni & 0x3FFFFFFF]
            for ni, _, idx, _, _ in struct.iter_unpack(
                "<IIQQQ", data[p : p + count * 32]
            )
        }


class Package:
    def __init__(self, game, path, data):
        self.game, self.path, self.data = game, path, data
        version, header, _, _, _, _, hashes, imports, exports, bundles, graph = (
            struct.unpack_from("<11I", data)
        )
        self.names, end = names_at(data, 44)
        check(
            not version
            and end
            <= hashes
            <= imports
            <= exports
            <= bundles
            <= graph
            <= header
            <= len(data),
            "Unsupported cooked package layout",
        )
        check((bundles - exports) % 72 == 0, "Unrecognized export record size")
        self.imports = [v for (v,) in struct.iter_unpack("<Q", data[imports:exports])]
        self.hashes = [v for (v,) in struct.iter_unpack("<Q", data[hashes:imports])]
        self.objects = []
        self.public = {}
        self.function_ids = set()
        self.parent_id = None
        self.bodies = {}
        cursor = header
        for off in range(exports, bundles, 72):
            _, size, name, number = struct.unpack_from("<QQII", data, off)
            label = self.name(name, number)
            self.objects.append((label, size))
            cls, parent, _, key = struct.unpack_from("<4Q", data, off + 32)
            stem = path.rsplit("/", 1)[-1]
            if key:
                self.public[key] = (
                    label if label in (stem, stem + "_C") else stem + "::" + label
                )
            if game.native.get(cls) == "Function":
                self.function_ids.add(len(self.objects))
            if label == stem + "_C":
                self.parent_id = parent
        for i, command in struct.iter_unpack("<II", data[bundles:graph]):
            check(command in (0, 1), "Unknown export command")
            if command == 1:
                label, size = self.objects[i]
                self.bodies[i + 1] = data[cursor : cursor + size]
                cursor += size
        check(
            cursor == len(data) and len(self.bodies) == len(self.objects),
            "Export coverage mismatch",
        )

    def name(self, i, number=0):
        return self.names[i] + (f"#{number - 1}" if number else "")

    def ref(self, i):
        if i == 0:
            return "null"
        if i > 0:
            return self.objects[i - 1][0]
        return self.resolve_id(self.imports[-i - 1]) or f"import[{i}]"

    @cached_property
    def linked(self):
        return self.game.link(self.path)

    def resolve_id(self, value):
        if value >> 62 == 2:
            index = (value >> 32) & 0x3FFFFFFF
            key = self.hashes[value & 0xFFFFFFFF]
            return self.linked[index].get(key)
        return self.game.native.get(value)

    def stats(self):
        """Resolve the actual serialized enum order rather than NewEnumerator numbers."""
        data = self.bodies[1]
        labels = {}
        p = 10
        for _ in range(u32(data, 6)):
            key = self.names[u32(data, p)]
            p += 13
            for _ in range(2):
                p += 4 + u32(data, p)
            size = u32(data, p)
            check(0 < size <= len(data) - p - 4, "Unsupported stat label")
            labels[key] = data[p + 4 : p + 3 + size].decode()
            p += 4 + size
        count = u32(data, p + 4)
        p += 8
        result = {}
        for i in range(count):
            key, _, number = struct.unpack_from("<IIQ", data, p + i * 16)
            field = self.names[key].split("::")[-1]
            if field != "E_MAX":
                result[number] = labels[field]
        check(len(result) == len(labels) > 0, "Incomplete stat enum")
        return result

    def texts(self):
        return self.texts_from(self.data)

    @staticmethod
    def texts_from(data):
        """Candidates from FText source strings following localization keys."""
        for match in re.finditer(rb"\x21\x00\x00\x00[0-9A-Fa-f]{32}\x00", data):
            p = match.end()
            if p + 4 > len(data):
                continue
            n = struct.unpack_from("<i", data, p)[0]
            width = 2 if n < 0 else 1
            end = p + 4 + abs(n) * width
            if (
                1 < abs(n) <= 16384
                and end <= len(data)
                and data[end - width : end] == bytes(width)
            ):
                yield data[p + 4 : end - width].decode(
                    "utf-16-le" if width == 2 else "utf-8", errors="replace"
                )

    def defaults(self):
        """Conservative prefix of local Blueprint defaults, never guess inherited offsets."""
        cname = self.path.rsplit("/", 1)[-1] + "_C"
        lookup = {n: self.bodies[i] for i, (n, _) in enumerate(self.objects, 1)}
        cls = lookup.get(cname)
        data = lookup.get("Default__" + cname)
        if not cls or not data:
            return
        # Recognize the declaration sequence beginning with the generated frame.
        if "StructProperty" not in self.names or "UberGraphFrame" not in self.names:
            return
        first = struct.pack(
            "<IIII",
            self.names.index("StructProperty"),
            0,
            self.names.index("UberGraphFrame"),
            0,
        )
        pos = cls.find(first)
        if pos < 4 or cls.count(first) != 1:
            return
        count = u32(cls, pos - 4)
        if not 1 <= count <= len(cls) // 47:
            return
        fields = []
        layouts = {
            "FloatProperty": "f",
            "DoubleProperty": "d",
            "ByteProperty": "B",
            "IntProperty": "i",
            "Int64Property": "q",
            "BoolProperty": "?",
        }
        for index in range(count):
            if pos + 47 > len(cls):
                return
            typ, tn, key, kn, _, dim, size = struct.unpack_from("<7I", cls, pos)
            if tn or dim != 1 or typ >= len(self.names) or key >= len(self.names):
                break
            kind = self.names[typ]
            if not index:
                width = 51
            elif kind in layouts and size == struct.calcsize("<" + layouts[kind]):
                width = {"ByteProperty": 51, "BoolProperty": 53}.get(kind, 47)
            elif kind == "ObjectProperty" and size == 8:
                width = 51
            else:
                break
            fields.append((self.name(key, kn), kind))
            pos += width
        # An unversioned property header contains skip/count fragments and optional zero masks.
        p = slot = 0
        slots = []
        while True:
            fragment = struct.unpack_from("<H", data, p)[0]
            p += 2
            if fragment & 128:
                return
            slot += fragment & 127
            slots.extend(range(slot, min(len(fields), slot + (fragment >> 9))))
            slot += fragment >> 9
            if fragment & 256:
                break
        for index in slots:
            key, kind = fields[index]
            if index == 0:
                if data[p : p + 2] != b"\0\x01":
                    return
                p += 2
            elif kind == "ObjectProperty":
                p += 4
            else:
                fmt = "<" + layouts[kind]
                value = struct.unpack_from(fmt, data, p)[0]
                p += struct.calcsize(fmt)
                yield key, kind, value
