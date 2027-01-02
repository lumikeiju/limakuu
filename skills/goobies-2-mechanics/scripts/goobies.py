"""Inspect gameplay data from the local Goobies 2 Steam installation."""

import argparse
import re
import struct
import subprocess
import sys

from game_data import Game, Package, check, names_at
from kismet import decode, event_stubs, functions


def normalized(text):
    return "".join(ch for ch in text.casefold() if ch.isalnum())


def find(game, args):
    key = normalized(args.query)
    check(key, "Specify a name or part of one.")
    paths = sorted(p for p in game.paths if p.lower().startswith(args.folder.lower()))
    hits = {p: "path" for p in paths if key in normalized(p)}
    skipped = 0
    if args.inside:
        for start in range(0, len(paths), 256):
            for path, data in game.read_many(paths[start : start + 256]):
                try:
                    names, _ = names_at(data, 44)
                    text = next(
                        (t for t in Package.texts_from(data) if key in normalized(t)),
                        None,
                    )
                    if text:
                        hits[path] = "text " + repr(text[:150])
                    elif path not in hits:
                        match = next((n for n in names if key in normalized(n)), None)
                        if match:
                            hits[path] = "name " + repr(match[:150])
                except (ValueError, struct.error, IndexError):
                    skipped += 1
    for path in sorted(hits):
        print(f"{path}  [{hits[path]}]")
    print(f"{len(hits)} matches in {len(paths)} gameplay packages. {skipped} skipped.")


def show(pkg, args):
    print(pkg.path)
    if pkg.parent_id is not None:
        print("Parent class", pkg.resolve_id(pkg.parent_id) or "unresolved")
    for text in dict.fromkeys(pkg.texts()):
        print("Text candidate", repr(text))
    names = functions(pkg)
    if names:
        print("Script functions", ", ".join(sorted(names.values())))
    for key, kind, value in pkg.defaults():
        print(f"Local default (partial) {key} [{kind}] = {value}")
    for n in pkg.names:
        if args.names:
            if args.names.search(n):
                print("Name", repr(n))
        elif n.startswith("/Game/") and n[6:] in pkg.game.paths and n[6:] != pkg.path:
            print("Name reference", n[6:])


def annotate_stats(rows, stats):
    def annotate(m):
        return m[0] + " [" + stats.get(int(m[1]), "unknown stat") + "]"

    return {
        pc: re.sub(r"\bGetStat\((\d+)(?=[,)])", annotate, s) for pc, s in rows.items()
    }


def scan(game, args):
    """Search actual function bodies for possible readers, writers, and callers."""
    check(args.limit > 0, "Supply a positive result limit")
    stats = game.package("E_Stat").stats()
    paths = list(game.paths)
    packages = []
    # Index public names once to avoid a decompression subprocess per dependency.
    for start in range(0, len(paths), 128):
        for path, data in game.read_many(paths[start : start + 128]):
            pkg = Package(game, path, data)
            game.symbols[path] = pkg.public
            if path.startswith("Blueprints/") and path.lower().startswith(
                args.folder.lower()
            ):
                packages.append(pkg)
    total = matches = skipped = 0
    for pkg in sorted(packages, key=lambda p: p.path):
        for i in sorted(pkg.function_ids):
            total += 1
            try:
                rows = annotate_stats(decode(pkg, i), stats)
            except (
                ValueError,
                IndexError,
                KeyError,
                struct.error,
                RecursionError,
            ) as err:
                skipped += 1
                print(f"Skipped {pkg.path} / {pkg.ref(i)} ({err})", file=sys.stderr)
                continue
            for pc, line in rows.items():
                if args.pattern.search(line):
                    matches += 1
                    if matches <= args.limit:
                        print(f"{pkg.path} / {pkg.ref(i)} {pc:#06x}  {line}")
    print(
        f"Showing {min(matches, args.limit)} of {matches} matches. Checked {total - skipped} of {total} functions across {len(packages)} packages. {skipped} skipped."
    )


def trace(pkg, args):
    available = functions(pkg)
    key = args.function
    ids = [
        i
        for i, n in available.items()
        if (n.lower() == key.lower() if key else n.startswith("ExecuteUbergraph_"))
    ]
    check(
        len(ids) == 1, f"Select an exact --function from {sorted(available.values())}"
    )
    i = ids[0]
    rows = decode(pkg, i)
    print(f"{pkg.path} / {available[i]} ({len(rows)} decoded statements)")
    if available[i].startswith("ExecuteUbergraph_"):
        for addr, name in sorted(event_stubs(pkg, i, rows)):
            print(f"Entry {addr:#x}  {name}")
    if any("GetStat(" in s for s in rows.values()):
        try:
            stats = pkg.game.package("E_Stat").stats()
        except (ValueError, IndexError, struct.error) as err:
            print(f"Warning, no stat labels available ({err})", file=sys.stderr)
        else:
            rows = annotate_stats(rows, stats)
    lines = [f"{pc:#06x}  {s}" for pc, s in rows.items()]
    selected = set()
    if args.match:
        for j, line in enumerate(lines):
            if args.match.search(line):
                selected.update(
                    range(
                        max(0, j - args.context), min(len(lines), j + args.context + 1)
                    )
                )
        if not selected:
            print("No matching statements in this function.")
    prev = -1
    for j, line in enumerate(lines):
        if args.match and j not in selected:
            continue
        if j > prev + 1:
            print("...")
        print(line)
        prev = j


def pattern(s):
    try:
        return re.compile(s, re.IGNORECASE)
    except re.error as exc:
        raise argparse.ArgumentTypeError(str(exc)) from exc


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--game", help="Game install root, overrides GOOBIES2_DIR and Steam detection"
    )
    commands = parser.add_subparsers(dest="command", required=True)
    search = commands.add_parser(
        "find", help="Search package paths and optionally names and display text"
    )
    search.add_argument("query")
    search.add_argument(
        "--inside",
        action="store_true",
        help="Also inspect name tables and localized source text",
    )
    search.add_argument(
        "--folder",
        default="",
        help="Restrict to a path prefix such as Blueprints or DataAssets",
    )
    commands.add_parser("stats", help="List the serialized E_Stat IDs and labels")
    info = commands.add_parser(
        "show",
        help="Identify scripts, gameplay references, text, and supported local defaults",
    )
    info.add_argument("asset", help="Unique package stem or path returned by find")
    info.add_argument(
        "--names",
        type=pattern,
        metavar="REGEX",
        help="Search all name-table entries instead of showing gameplay references",
    )
    flow = commands.add_parser("trace", help="Read one function without executing it")
    flow.add_argument("asset")
    flow.add_argument(
        "--function",
        "-f",
        help="Exact function name. Defaults to the shared event graph",
    )
    flow.add_argument(
        "--match",
        "-m",
        type=pattern,
        metavar="REGEX",
        help="Case-insensitive expression or VM offset filter",
    )
    flow.add_argument(
        "--context",
        "-C",
        type=int,
        default=0,
        help="Number of adjacent statements to include per match",
    )
    sweep = commands.add_parser(
        "scan", help="Search decoded Blueprint statements for callers and assignments"
    )
    sweep.add_argument(
        "pattern",
        type=pattern,
        metavar="REGEX",
        help="Case-insensitive statement pattern",
    )
    sweep.add_argument(
        "--folder",
        default="Blueprints/",
        help="Restrict to a path prefix under Blueprints/",
    )
    sweep.add_argument(
        "--limit",
        default=40,
        type=int,
        help="Maximum number of matching statements printed",
    )
    args = parser.parse_args()
    game = Game(args.game)
    print(
        f"Goobies 2 | Steam build {game.build} | {len(game.paths)} gameplay packages",
        flush=True,
    )
    if args.command == "find":
        find(game, args)
    elif args.command == "scan":
        scan(game, args)
    elif args.command == "stats":
        for number, label in game.package("E_Stat").stats().items():
            print(f"{number:3}  {label}")
    elif args.command == "show":
        show(game.package(args.asset), args)
    elif args.command == "trace":
        check(args.context >= 0, "Context must be nonnegative")
        trace(game.package(args.asset), args)


if __name__ == "__main__":
    try:
        main()
    except (
        ValueError,
        IndexError,
        KeyError,
        OSError,
        struct.error,
        subprocess.SubprocessError,
        RecursionError,
    ) as err:
        sys.exit(
            f"Could not verify this data: {err}. Check the installation, format, and command. Do not infer a negative result."
        )
