"""Read a subset of cooked UE Blueprint expressions. No game code is executed."""

import re
import struct

from game_data import check, u32


def scripts(body):
    """Locate the UStruct script size pair and end marker before a UFunction trailer."""
    for trailer in range(4, min(40, len(body) - 1)):
        end = len(body) - trailer
        if body[end - 1] != 0x53:
            continue
        # A length pair can also occur in property declarations or the code itself.
        for i in range(18, end - 8):
            if u32(body, i + 4) == end - (i + 8) and u32(body, i) > 0:
                yield body[i + 8 : end], u32(body, i)


def functions(pkg):
    return {
        i: pkg.ref(i)
        for i, b in pkg.bodies.items()
        if i in pkg.function_ids and next(scripts(b), None)
    }


def event_stubs(pkg, graph, addresses):
    """Event wrapper calls into a shared graph have a literal VM entry address."""
    call = re.compile(re.escape(pkg.ref(graph)) + r"\((\d+)\)")
    prefix = b"\x46" + struct.pack("<i", graph) + b"\x1d"
    for i, name in functions(pkg).items():
        if graph == i or prefix not in pkg.bodies[i]:
            continue
        for statement in decode(pkg, i).values():
            match = call.fullmatch(statement)
            if match and int(match[1]) in addresses:
                yield int(match[1]), name


def decode(pkg, i):
    """Return VM offsets and expression descriptions, retaining branch targets."""
    results = []
    failure = "No supported function body"
    for code, vm_size in scripts(pkg.bodies[i]):
        try:
            results.append(decode_body(code, vm_size, pkg))
        except (IndexError, ValueError, struct.error) as err:
            failure = str(err)
    check(results, f"{pkg.ref(i)}: {failure}")
    check(len(results) == 1, f"Ambiguous script for {pkg.ref(i)}")
    return results[0]


def decode_body(code, vm_size, pkg):
    p = pc = 0
    targets = set()

    def read(n=4, w=None, s=False):
        # Serialized pointers and names have different widths in the runtime VM.
        nonlocal p, pc
        check(p + n <= len(code), f"Truncated expression at {pc:#x}")
        p += n
        pc += n if w is None else w
        return int.from_bytes(code[p - n : p], "little", signed=s)

    def name(width=12):
        return pkg.name(read(4, width), read(4, 0))

    def field():
        count = read()
        check(count <= 32, f"Unexpected field path length at {pc:#x}")
        parts = [name(0) for _ in range(count)]
        read(4, 4, True)  # declaring scope
        return ".".join(parts) or "<no-field>"

    def ref():
        return pkg.ref(read(4, 8, True))

    def args(op):
        result = []
        while p < len(code) and code[p] != op:
            result.append(token())
        read(1)
        return ", ".join(result)

    def token():
        at = pc
        t = read(1)
        if t in (0, 1, 2, 0x48, 0x33):
            return field()
        if t in (0x06, 0x07, 0x4C, 0x5B):
            label = {6: "jump", 7: "jump_if_not", 76: "push", 91: "skip_offset"}[t]
            target = read()
            if t != 0x5B:
                targets.add(target)
            return f"{label} {target:#x}" + (" " + token() if t == 7 else "")
        if t in (4, 0x4E, 0x4F, 0x51, 0x5D):
            return (
                {
                    4: "return",
                    0x4E: "computed_jump",
                    0x4F: "pop_if_not",
                    0x51: "interface",
                    0x5D: "clear_delegate",
                }[t]
                + " "
                + token()
            )
        if t in (0x5C, 0x62):
            return (
                ("add_delegate " if t == 0x5C else "remove_delegate ")
                + token()
                + " "
                + token()
            )
        if t in (0xF, 0x14, 0x5F, 0x60, 0x43, 0x44):
            if t == 0xF:
                field()
            return token() + " = " + token()
        if t == 0x6B:
            return token() + "[" + token() + "]"
        if t in (0x19, 0x1A, 0x12):
            obj = token()
            read()
            field()
            return obj + "." + token()
        if t in (0x1B, 0x45, 0x1C, 0x46, 0x68, 0x63):
            f = name() if t in (0x1B, 0x45) else ref()
            if t == 0x63:
                f = token() + "." + f
            return f + "(" + args(0x16) + ")"
        if t == 0x20:
            return ref()
        if t == 0x67:
            return "soft_object(" + token() + ")"
        if t == 0x29:
            kind = read(1)
            check(kind in (0, 1, 2, 3), f"Unsupported text literal {kind} at {at:#x}")
            strings = [token() for _ in range((0, 3, 1, 1)[kind])]
            return "text(" + (strings[0] if strings else "") + ")"
        if t in (0x1D, 0x35, 0x36):
            return str(read(4 if t == 0x1D else 8, s=t != 0x36))
        if t in (0x21, 0x4B):
            return name()
        if t in (0x24, 0x2C):
            return str(read(1))
        if t in (0x22, 0x23, 0x2B, 0x41):
            label, fmt = {
                0x22: ("rot", "3d"),
                0x23: ("vec", "3d"),
                0x2B: ("transform", "10d"),
                0x41: ("vec", "3f"),
            }[t]
            start = p
            read(struct.calcsize("<" + fmt))
            return label + str(struct.unpack_from("<" + fmt, code, start))
        if t == 0x2F:
            cls = ref()
            read()
            return cls + "{" + args(0x30) + "}"
        if t in (0x2E, 0x52, 0x54, 0x55, 0x13):
            return "cast<" + ref() + ">(" + token() + ")"
        if t in (0xB, 0x17, 0x25, 0x26, 0x27, 0x28, 0x2A, 0x2D, 0x4D, 0x53):
            return {
                0xB: "void",
                0x17: "self",
                0x25: "0",
                0x26: "1",
                0x27: "true",
                0x28: "false",
                0x2A: "null",
                0x2D: "null_interface",
                0x4D: "pop",
                0x53: "end",
            }[t]
        if t in (0x37, 0x1E):
            start = p
            read(8 if t == 0x37 else 4)
            return format(
                struct.unpack_from("<d" if t == 0x37 else "<f", code, start)[0], ".9g"
            )
        if t == 0x38:
            return f"cast[{read(1):#x}](" + token() + ")"
        if t == 0x42:
            member = field()
            return token() + "." + member
        if t == 0x61:
            return "bind " + name() + " " + token() + " " + token()
        if t == 0x64:
            return field() + " = " + token()
        if t == 0x69:
            count = read(2)
            read()
            choice = token()
            branches = []
            for _ in range(count):
                key = token()
                read()
                branches.append(key + ": " + token())
            return (
                "switch("
                + choice
                + ", "
                + ", ".join(branches)
                + ", default: "
                + token()
                + ")"
            )
        if t == 0x1F:
            start = p
            read(code.index(0, p) - p + 1)
            return repr(code[start : p - 1].decode("utf-8", errors="replace"))
        if t == 0x31:
            return token() + " = [" + args(0x32) + "]"
        if t in (0x39, 0x3B):
            target = token()
            read()
            return target + " = {" + args(t + 1) + "}"
        if t in (0x65, 0x3D, 0x3F):
            if t == 0x3F:
                field()
            field()
            read()
            return "[" + args(t + 1) + "]"
        raise ValueError(f"Unsupported Blueprint opcode {t:#x} at VM offset {at:#x}")

    result = {}
    while p < len(code):
        addr = pc
        result[addr] = token()
    check(
        pc == vm_size and result.get(addr) == "end" and targets.issubset(result),
        f"Script verification failed (VM size {pc} vs {vm_size}, unresolved jumps {targets.difference(result)})",
    )
    return result
