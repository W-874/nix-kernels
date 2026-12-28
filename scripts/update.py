#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Check and update pinned Nixpkgs and BORE Scheduler revisions for nix-kernels.

Uses only the Python standard library. Set GITHUB_TOKEN in the environment to
avoid GitHub API rate limits (recommended in GitHub Actions).
"""

from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parent.parent
METADATA_PATH = REPO_ROOT / "kernels" / "metadata.json"
FLAKE_LOCK_PATH = REPO_ROOT / "flake.lock"

BORE_PATCH_RE = re.compile(
    r"^0001-linux(?P<kernel>\d+\.\d+)(?:\.\d+|-rc\d+)?-bore-(?P<bore>[0-9A-Za-z._-]+)\.patch$"
)


def github_get_json(url: str) -> Any:
    headers = {
        "Accept": "application/vnd.github+json",
        "User-Agent": "nix-kernels-updater",
    }
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token}"

    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.loads(resp.read().decode("utf-8"))


def download_bytes(url: str) -> bytes:
    headers = {"User-Agent": "nix-kernels-updater"}
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=60) as resp:
        return resp.read()


def sha256_sri(data: bytes) -> str:
    digest = hashlib.sha256(data).digest()
    return "sha256-" + base64.b64encode(digest).decode("ascii")


def load_json(path: Path) -> dict[str, Any]:
    with path.open("r", encoding="utf-8") as fh:
        return json.load(fh)


def write_json(path: Path, data: dict[str, Any]) -> None:
    path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")


def get_locked_nixpkgs_rev() -> str | None:
    if not FLAKE_LOCK_PATH.exists():
        return None
    lock = load_json(FLAKE_LOCK_PATH)
    return lock.get("nodes", {}).get("nixpkgs", {}).get("locked", {}).get("rev")


def get_upstream_nixpkgs_zen(rev: str) -> tuple[str, str]:
    """Read nixpkgs linux_zen version and modDirVersion suffix at a given rev."""
    url = (
        f"https://raw.githubusercontent.com/NixOS/nixpkgs/{rev}/"
        "pkgs/os-specific/linux/kernel/zen-kernels.nix"
    )
    content = download_bytes(url).decode("utf-8")
    ver_match = re.search(r'version\s*=\s*"([^"]+)"', content)
    suf_match = re.search(r'suffix\s*=\s*"([^"]+)"', content)
    if not ver_match or not suf_match:
        raise RuntimeError(f"Failed to parse version/suffix from zen-kernels.nix at {rev}")
    version = ver_match.group(1)
    suffix = suf_match.group(1)
    return version, f"{version}-{suffix}"


def find_bore_patch(
    owner: str, repo: str, rev: str, channel: str, kernel_major_minor: str
) -> tuple[str, str, str]:
    """Find the BORE patch matching kernel_major_minor in patches/<channel>."""
    entries = github_get_json(
        f"https://api.github.com/repos/{owner}/{repo}/contents/patches/{channel}?ref={rev}"
    )
    matches: list[tuple[str, str]] = []
    for entry in entries:
        name = entry.get("name", "")
        m = BORE_PATCH_RE.match(name)
        if m and m.group("kernel") == kernel_major_minor:
            matches.append((m.group("bore"), f"patches/{channel}/{name}"))

    if not matches:
        raise RuntimeError(
            f"No BORE patch found in {owner}/{repo} patches/{channel} at {rev} "
            f"for Linux {kernel_major_minor}"
        )

    matches.sort()
    bore_version, patch_path = matches[-1]
    raw_url = f"https://raw.githubusercontent.com/{owner}/{repo}/{rev}/{patch_path}"
    patch_hash = sha256_sri(download_bytes(raw_url))
    return bore_version, patch_path, patch_hash


def check_updates() -> dict[str, Any]:
    metadata = load_json(METADATA_PATH)
    locked_nixpkgs_rev = get_locked_nixpkgs_rev()

    nixpkgs_head = github_get_json(
        "https://api.github.com/repos/NixOS/nixpkgs/commits/nixos-unstable"
    )
    latest_nixpkgs_rev = nixpkgs_head["sha"]
    latest_zen_ver, latest_zen_moddir = get_upstream_nixpkgs_zen(latest_nixpkgs_rev)
    latest_major_minor = ".".join(latest_zen_ver.split(".")[:2])

    bore_meta = metadata["bore"]
    bore_owner = bore_meta["owner"]
    bore_repo = bore_meta["repo"]
    bore_channel = bore_meta["channel"]

    bore_head = github_get_json(
        f"https://api.github.com/repos/{bore_owner}/{bore_repo}/commits/main"
    )
    latest_bore_rev = bore_head["sha"]

    bore_version, bore_patch_path, bore_hash = find_bore_patch(
        bore_owner, bore_repo, latest_bore_rev, bore_channel, latest_major_minor
    )

    nixpkgs_changed = (
        locked_nixpkgs_rev != latest_nixpkgs_rev
        and latest_zen_ver != metadata["zen"]["testedVersion"]
    )
    bore_changed = (
        bore_hash != bore_meta["hash"]
        or bore_patch_path != bore_meta["patchPath"]
        or bore_version != bore_meta["version"]
    )

    return {
        "has_update": nixpkgs_changed or bore_changed,
        "nixpkgs_changed": nixpkgs_changed,
        "bore_changed": bore_changed,
        "current": {
            "nixpkgs_rev": locked_nixpkgs_rev,
            "zen_version": metadata["zen"]["testedVersion"],
            "zen_major_minor": metadata["zen"]["majorMinor"],
            "bore_version": bore_meta["version"],
            "bore_rev": bore_meta["rev"],
            "bore_patch_path": bore_meta["patchPath"],
            "bore_hash": bore_meta["hash"],
        },
        "latest": {
            "nixpkgs_rev": latest_nixpkgs_rev,
            "zen_version": latest_zen_ver,
            "zen_moddir": latest_zen_moddir,
            "zen_major_minor": latest_major_minor,
            "bore_version": bore_version,
            "bore_rev": latest_bore_rev,
            "bore_patch_path": bore_patch_path,
            "bore_hash": bore_hash,
        },
    }


def apply_updates(report: dict[str, Any]) -> None:
    if not report["has_update"]:
        print("No version changes detected; nothing to update.")
        return

    metadata = load_json(METADATA_PATH)
    latest = report["latest"]

    if report["nixpkgs_changed"]:
        subprocess.run(
            ["nix", "flake", "lock", "--override-input", "nixpkgs",
             f"github:NixOS/nixpkgs/{latest['nixpkgs_rev']}"],
            cwd=REPO_ROOT,
            check=True,
        )
        metadata["zen"]["majorMinor"] = latest["zen_major_minor"]
        metadata["zen"]["testedVersion"] = latest["zen_version"]
        metadata["zen"]["testedModDirVersion"] = latest["zen_moddir"]

    if report["bore_changed"]:
        metadata["bore"]["version"] = latest["bore_version"]
        metadata["bore"]["rev"] = latest["bore_rev"]
        metadata["bore"]["patchPath"] = latest["bore_patch_path"]
        metadata["bore"]["hash"] = latest["bore_hash"]

    write_json(METADATA_PATH, metadata)
    print("Updated kernels/metadata.json" + (" and flake.lock" if report["nixpkgs_changed"] else ""))

    # Verify the updated flake still passes evaluation and Kconfig checks.
    # Never allow a broken BORE patch update to pass silently.
    subprocess.run(
        ["nix", "build", "--no-link", ".#checks.x86_64-linux.zen-bore-config"],
        cwd=REPO_ROOT,
        check=True,
    )
    print("Verified zen-bore patch application and Kconfig generation.")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument(
        "--check",
        action="store_true",
        help="Check for upstream Zen/BORE version changes without modifying files.",
    )
    mode.add_argument(
        "--apply",
        action="store_true",
        help="Apply upstream updates to flake.lock and kernels/metadata.json, then verify.",
    )
    parser.add_argument(
        "--json",
        action="store_true",
        help="Emit machine-readable JSON output (with --check).",
    )
    args = parser.parse_args()

    try:
        report = check_updates()
    except (urllib.error.URLError, RuntimeError, KeyError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    if args.check:
        if args.json:
            print(json.dumps(report, indent=2))
        else:
            cur = report["current"]
            lat = report["latest"]
            print(f"Zen:  {cur['zen_version']} -> {lat['zen_version']} (changed={report['nixpkgs_changed']})")
            print(f"BORE: {cur['bore_version']} -> {lat['bore_version']} (changed={report['bore_changed']})")
            print(f"Update required: {report['has_update']}")
        return 0

    apply_updates(report)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
