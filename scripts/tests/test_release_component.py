"""Exercise release verification and output branches entirely in local fixtures."""

import json
import shutil
import subprocess
import sys
from zipfile import ZipFile

import pytest

from scripts import release_component as release


@pytest.fixture
def local_repository(tmp_path, monkeypatch):
    source = tmp_path / "source"
    source.mkdir()
    monkeypatch.setattr(release, "ROOT", source)
    release.run("git", "init", "-q", "-b", "main")
    release.run("git", "config", "user.email", "test@example.invalid")
    release.run("git", "config", "user.name", "Local fixture")
    release.run("git", "config", "commit.gpgsign", "false")
    release.run("git", "config", "tag.gpgsign", "false")
    release.run("git", "commit", "-q", "--allow-empty", "-m", "Synthetic source")
    git_command = release.run

    def fetch_local_ref(ref):
        query = subprocess.run(
            ["git", "rev-parse", "--verify", "--quiet", f"{ref}^{{commit}}"],
            cwd=source,
            capture_output=True,
            text=True,
            check=False,
        )
        return query.stdout.strip() if query.returncode == 0 else None

    def local_commands(*args, cwd=None, input_text=None):
        if args[:3] == ("git", "push", "origin"):
            _, ref = args[3].split(":", 1)
            commit = git_command("git", "rev-parse", "HEAD", cwd=cwd)
            return git_command("git", "update-ref", ref, commit)
        return git_command(*args, cwd=cwd, input_text=input_text)

    monkeypatch.setattr(release, "run", local_commands)
    monkeypatch.setattr(release, "fetch_ref", fetch_local_ref)
    return source


def test_promotes_exact_bytes_and_preserves_sibling(
    tmp_path, local_repository, monkeypatch
):
    source = release.run("git", "rev-parse", "HEAD")
    component = {"id": "mods/dps-meter", "artifact": "dps-meter.zip"}
    sibling = {"id": "mods/sibling", "artifact": "sibling.zip"}
    candidate = "mods/dps-meter/v0.1.0-beta.1.1"
    beta = tmp_path / "beta-asset"
    beta.mkdir()

    with ZipFile(beta / component["artifact"], "w") as archive:
        archive.writestr("fixture.txt", "exact beta bytes")
    expected = release.artifact_metadata(component, "0.1.0", candidate, source, beta)
    (beta / release.METADATA).write_text(json.dumps(expected), encoding="utf-8")
    (beta / sibling["artifact"]).write_bytes(b"sibling content")

    release.publish_feed("beta", candidate, component, beta, expected, tmp_path)
    release.run("git", "tag", candidate, source)
    monkeypatch.setattr(
        release, "release_view", lambda _: {"isDraft": False, "isPrerelease": True}
    )
    monkeypatch.setattr(
        release, "download", lambda _tag, _component, path: shutil.copytree(beta, path)
    )

    downloaded = tmp_path / "downloaded"
    assert release.verify_candidate(candidate, component, downloaded) == expected
    release.publish_feed(
        "stable", "mods/sibling/v0.1.0", sibling, beta, expected, tmp_path
    )
    stable = "mods/dps-meter/v0.1.0"
    release.publish_feed("stable", stable, component, downloaded, expected, tmp_path)
    release.publish_feed("stable", stable, component, downloaded, expected, tmp_path)

    def stable_bytes(path):
        return subprocess.check_output(
            ["git", "-C", str(local_repository), "show", f"stable:{path}"]
        )

    assert (
        stable_bytes("mods/dps-meter/dps-meter.zip")
        == (beta / "dps-meter.zip").read_bytes()
    )
    assert stable_bytes("mods/sibling/sibling.zip") == b"sibling content"

    with ZipFile(beta / component["artifact"], "w") as archive:
        archive.writestr("fixture.txt", "changed after beta publication")
    changed = release.artifact_metadata(component, "0.1.0", candidate, source, beta)
    (beta / release.METADATA).write_text(json.dumps(changed), encoding="utf-8")
    with pytest.raises(ValueError, match="beta feed"):
        release.verify_candidate(candidate, component, tmp_path / "tampered")


def test_uses_newest_component_changelog_entry():
    version, notes = release.read_changelog(
        "# Changelog\n\n## [v0.2.0] (2026-12-26)\n\n- New\n\n"
        "## [v0.1.0] (2026-12-25)\n\n- Old\n"
    )
    assert (version, notes) == ("0.2.0", "- New")


def test_stable_requires_maintainer_dispatch_and_confirmation(monkeypatch):
    monkeypatch.setattr(sys, "argv", ["release", "stable", "mods/dps-meter"])
    monkeypatch.setenv("GITHUB_REPOSITORY", release.REPOSITORY)
    monkeypatch.setenv("GITHUB_REF", "refs/heads/main")
    monkeypatch.setenv("GITHUB_ACTOR", "lumikeiju")
    monkeypatch.setenv("GITHUB_TRIGGERING_ACTOR", "another-user")
    with pytest.raises(ValueError, match="reserved for lumikeiju"):
        release.main()
    monkeypatch.setenv("GITHUB_TRIGGERING_ACTOR", "lumikeiju")
    monkeypatch.setenv("CONFIRM_STABLE", "false")
    with pytest.raises(ValueError, match="requires confirmation"):
        release.main()
