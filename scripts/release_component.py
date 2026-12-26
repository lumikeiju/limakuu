"""Publish one maintainer-approved Limakuu component release."""

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
REPOSITORY = "lumikeiju/limakuu"
METADATA = "provenance.json"
VERSION = r"(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)"


def run(*args, cwd=None, input_text=None):
    return subprocess.run(
        args,
        cwd=cwd or ROOT,
        input=input_text,
        encoding="utf-8",
        stdout=subprocess.PIPE,
        check=True,
    ).stdout.strip()


def read_component(component_id):
    catalog = json.loads((ROOT / "catalog/components.json").read_text(encoding="utf-8"))
    if not re.fullmatch(r"mods/[a-z0-9]+(?:-[a-z0-9]+)*", component_id):
        raise ValueError("Use a component ID from catalog/components.json.")
    component = next(
        (mod for mod in catalog["components"] if mod["id"] == component_id), None
    )
    if component is None:
        raise ValueError(f"Unknown component {component_id}.")
    if not re.fullmatch(r"scripts/[a-z0-9_]+\.py", component["packager"]):
        raise ValueError("Invalid packager path.")
    if not re.fullmatch(r"[a-z0-9-]+\.zip", component["artifact"]):
        raise ValueError("Invalid artifact name.")
    return component


def read_changelog(text):
    release = re.search(
        rf"^## \[v({VERSION})\] \(\d{{4}}-\d{{2}}-\d{{2}}\)$", text, re.MULTILINE
    )
    if not release:
        raise ValueError("Add the component version and release date to CHANGELOG.md.")
    notes = re.split(r"^## ", text[release.end() :], maxsplit=1, flags=re.MULTILINE)[
        0
    ].strip()
    if not notes:
        raise ValueError("The component release needs changelog notes.")
    return release[1], notes


def checksum(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def artifact_metadata(component, version, candidate, source, folder):
    path = folder / component["artifact"]
    with ZipFile(path) as archive:
        if archive.testzip() is not None:
            raise ValueError("The release ZIP is corrupt.")
    return {
        "component": component["id"],
        "version": version,
        "candidateTag": candidate,
        "sourceCommit": source,
        "artifact": path.name,
        "sha256": checksum(path),
    }


def release_view(tag):
    result = subprocess.run(
        [
            "gh",
            "release",
            "view",
            tag,
            "-R",
            REPOSITORY,
            "--json",
            "isDraft,isPrerelease",
        ],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    if result.returncode and "release not found" in result.stderr.lower():
        return None
    if result.returncode:
        raise ValueError(f"Could not inspect release {tag}. {result.stderr.strip()}")
    return json.loads(result.stdout)


def download(tag, component, folder):
    folder.mkdir()
    run(
        "gh",
        "release",
        "download",
        tag,
        "-R",
        REPOSITORY,
        "--dir",
        str(folder),
        "--pattern",
        component["artifact"],
        "--pattern",
        METADATA,
    )


def fetch_ref(ref):
    if not run("git", "ls-remote", "--refs", "origin", ref):
        return None
    run("git", "fetch", "--no-tags", "origin", ref)
    return run("git", "rev-parse", "FETCH_HEAD^{commit}")


def verify_candidate(tag, component, folder):
    prefix = f"{component['id']}/v"
    match = re.fullmatch(
        rf"{re.escape(prefix)}({VERSION})-beta\.[1-9][0-9]*\.[1-9][0-9]*", tag
    )
    if not match:
        raise ValueError("Enter an exact beta tag for the selected component.")
    release = release_view(tag)
    if not release or release["isDraft"] or not release["isPrerelease"]:
        raise ValueError("The candidate must be a published beta prerelease.")
    source = fetch_ref(f"refs/tags/{tag}")
    if source is None:
        raise ValueError("The beta tag is missing from origin.")
    run("git", "merge-base", "--is-ancestor", source, "HEAD")
    download(tag, component, folder)
    recorded = json.loads((folder / METADATA).read_text(encoding="utf-8"))
    checked = artifact_metadata(component, match[1], tag, source, folder)
    if recorded != checked:
        raise ValueError("Candidate ZIP and release provenance do not match.")

    # Anchor release assets to the record written when the beta was staged.
    head = fetch_ref("refs/heads/beta")
    record_path = f"{component['id']}/{METADATA}"
    commit = head and run(
        "git",
        "log",
        "-1",
        "--format=%H",
        f"--grep=^Release {re.escape(tag)}$",
        head,
        "--",
        record_path,
    )
    if (
        not commit
        or json.loads(run("git", "show", f"{commit}:{record_path}")) != checked
    ):
        raise ValueError("Candidate provenance does not match the beta feed.")
    return checked


def publish_feed(channel, tag, component, folder, metadata, scratch):
    head = fetch_ref(f"refs/heads/{channel}")
    if head is None:
        empty = run("git", "mktree", input_text="")
        head = run(
            "git", "commit-tree", empty, "-m", f"Initialize {channel} output branch"
        )
    worktree = scratch / "feed"
    run("git", "worktree", "add", "--detach", str(worktree), head)
    try:
        target = worktree / component["id"]
        for directory in (target.parent, target):
            if directory.is_symlink():
                raise ValueError("A release feed directory is linked.")
        files = [component["artifact"], METADATA]
        if any((target / name).is_symlink() for name in files):
            raise ValueError("A release feed file is linked.")
        current = target / METADATA
        if channel == "stable" and current.exists():
            previous = json.loads(current.read_text(encoding="utf-8"))
            if (
                previous == metadata
                and checksum(target / component["artifact"]) == metadata["sha256"]
            ):
                return
            if tuple(map(int, previous["version"].split("."))) >= tuple(
                map(int, metadata["version"].split("."))
            ):
                raise ValueError(
                    "Stable publication requires a newer version than the current feed."
                )
        target.mkdir(parents=True, exist_ok=True)
        for name in files:
            (target / name).write_bytes((folder / name).read_bytes())
        run("git", "add", "--", *(str(target / name) for name in files), cwd=worktree)
        run("git", "commit", "-m", f"Release {tag}", cwd=worktree)
        run("git", "push", "origin", f"HEAD:refs/heads/{channel}", cwd=worktree)
    finally:
        run("git", "worktree", "remove", "--force", str(worktree))


def publish_release(channel, tag, component, folder, metadata, notes, scratch):
    prerelease = channel == "beta"
    tag_commit = fetch_ref(f"refs/tags/{tag}")
    if tag_commit is not None and tag_commit != metadata["sourceCommit"]:
        raise ValueError(
            "The existing release tag points to a different source commit."
        )
    current = release_view(tag)
    if current:
        if current["isPrerelease"] != prerelease:
            raise ValueError("The GitHub release is on a different channel.")
        previous = scratch / "existing"
        download(tag, component, previous)
        if (
            json.loads((previous / METADATA).read_text(encoding="utf-8")) != metadata
            or checksum(previous / component["artifact"]) != metadata["sha256"]
        ):
            raise ValueError("The existing GitHub release has different assets.")
        if not current["isDraft"]:
            print(f"{tag} is already published.")
            return
    else:
        notes_file = scratch / "notes.md"
        notes_file.write_text(notes + "\n", encoding="utf-8")
        run(
            "gh",
            "release",
            "create",
            tag,
            "-R",
            REPOSITORY,
            "--draft",
            "--latest=false",
            "--target",
            metadata["sourceCommit"],
            "--title",
            tag,
            "--notes-file",
            str(notes_file),
            *(["--prerelease"] if prerelease else []),
            str(folder / component["artifact"]),
            str(folder / METADATA),
        )
    publish_feed(channel, tag, component, folder, metadata, scratch)
    run(
        "gh",
        "release",
        "edit",
        tag,
        "-R",
        REPOSITORY,
        "--draft=false",
        "--latest=false",
    )
    print(f"Published {tag} with SHA-256 {metadata['sha256']}.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("channel", choices=("beta", "stable"))
    parser.add_argument("component")
    parser.add_argument("--candidate", default="")
    args = parser.parse_args()
    if (
        os.environ.get("GITHUB_REPOSITORY") != REPOSITORY
        or os.environ.get("GITHUB_REF") != "refs/heads/main"
    ):
        raise ValueError("Releases must be dispatched from Limakuu main.")
    if (
        os.environ.get("GITHUB_ACTOR") != "lumikeiju"
        or os.environ.get("GITHUB_TRIGGERING_ACTOR") != "lumikeiju"
    ):
        raise ValueError("Release dispatch and reruns are reserved for lumikeiju.")
    if args.channel == "stable" and os.environ.get("CONFIRM_STABLE") != "true":
        raise ValueError(
            "Stable promotion requires confirmation of the exact tested beta."
        )

    component = read_component(args.component)
    with TemporaryDirectory(prefix="limakuu-release-") as directory:
        scratch = Path(directory)
        assets = scratch / "assets"
        if args.channel == "beta":
            version, notes = read_changelog(
                (ROOT / args.component / "CHANGELOG.md").read_text(encoding="utf-8")
            )
            source = run("git", "rev-parse", "HEAD")
            build = int(os.environ["GITHUB_RUN_NUMBER"])
            attempt = int(os.environ["GITHUB_RUN_ATTEMPT"])
            tag = f"{args.component}/v{version}-beta.{build}.{attempt}"
            run(
                sys.executable,
                component["packager"],
                "--output",
                str(assets / component["artifact"]),
            )
            metadata = artifact_metadata(component, version, tag, source, assets)
            (assets / METADATA).write_text(
                json.dumps(metadata, indent=2) + "\n", encoding="utf-8"
            )
        else:
            metadata = verify_candidate(args.candidate, component, assets)
            tag = f"{args.component}/v{metadata['version']}"
            changelog = run(
                "git",
                "show",
                f"{metadata['sourceCommit']}:{args.component}/CHANGELOG.md",
            )
            version, notes = read_changelog(changelog)
            if version != metadata["version"]:
                raise ValueError("Candidate source lacks the matching release heading.")
        publish_release(args.channel, tag, component, assets, metadata, notes, scratch)


if __name__ == "__main__":
    main()
