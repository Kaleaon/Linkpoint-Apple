#!/usr/bin/env python3
"""Helper CLI for syncing versioned linkpoint-design releases into Linkpoint-Apple.

Subcommands:
  apply           Verify manifest.json + SHA-256 checksums and apply bundles into repo.
  verify-manifest Verify vendored resources match pinned LinkpointTests/Resources/release-manifest.json.
  check-drift     Compare pinned release-manifest.json against latest release tag & main HEAD.
  check-echo-loop Exit 0 if commit should dispatch upstream, or print skip=true if bot/sync commit.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
RESOURCES_DIR = REPO_ROOT / "LinkpointTests" / "Resources"
DEFAULT_MANIFEST_PATH = RESOURCES_DIR / "release-manifest.json"
DEFAULT_CANONICAL_TOKENS_PATH = RESOURCES_DIR / "canonical-tokens.json"

REQUIRED_BUNDLE_FILES: tuple[str, ...] = (
    "canonical-tokens.json",
    "icon-registry.v1.json",
    "navigation-taxonomy.v1.json",
    "screen-catalog.json",
)

OPTIONAL_BUNDLE_FILES: tuple[str, ...] = (
    "skin-contracts.v2.json",
)

BOT_AUTHORS = {
    "github-actions[bot]",
    "github-actions",
    "dependabot[bot]",
}

SYNC_TRAILERS = (
    "Design-Sync-Origin: linkpoint-design",
    "Design-Sync-Direction: downstream",
    "Skip-Design-Upstream-Sync: true",
)

_COMMIT_SHA_RE = re.compile(r"^[0-9a-fA-F]{7,40}$")
_RELEASE_TAG_RE = re.compile(r"^[A-Za-z0-9._/@+][A-Za-z0-9._/@+-]*$")
_SHA256_RE = re.compile(r"^[0-9a-f]{64}$")


def validate_latest_head(latest_head: str) -> str:
    normalized = (latest_head or "").strip()
    if not normalized:
        raise ValueError("--latest-head must be a non-empty Git commit SHA.")
    if not _COMMIT_SHA_RE.fullmatch(normalized):
        raise ValueError(
            f"--latest-head must be a 7-40 character hexadecimal Git commit SHA (got {latest_head!r})."
        )
    return normalized


def validate_latest_tag(latest_tag: str) -> str:
    normalized = (latest_tag or "").strip()
    if not normalized:
        return ""
    if (
        normalized.startswith(("{", "[", "-", "/"))
        or ".." in normalized
        or not _RELEASE_TAG_RE.fullmatch(normalized)
    ):
        raise ValueError(
            f"--latest-tag must be empty or a valid Git release tag (got {latest_tag!r})."
        )
    return normalized


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verify_and_apply(bundle_dir: Path, repo_root: Path = REPO_ROOT) -> dict:
    manifest_path = bundle_dir / "manifest.json"
    if not manifest_path.is_file():
        raise FileNotFoundError(f"Missing manifest.json in {bundle_dir}")

    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    bundles = manifest.get("bundles")
    if not isinstance(bundles, dict):
        raise ValueError("manifest.json is missing a 'bundles' object")

    resources_dir = repo_root / "LinkpointTests" / "Resources"
    applied_bundles: dict[str, dict] = {}

    for filename in REQUIRED_BUNDLE_FILES:
        if filename not in bundles:
            raise ValueError(f"manifest.json is missing required bundle '{filename}'")
        _verify_and_copy_bundle(bundle_dir, resources_dir, filename, bundles[filename])
        applied_bundles[filename] = bundles[filename]

    for filename in OPTIONAL_BUNDLE_FILES:
        if filename in bundles and (bundle_dir / filename).is_file():
            _verify_and_copy_bundle(bundle_dir, resources_dir, filename, bundles[filename])
            applied_bundles[filename] = bundles[filename]

    pinned_manifest = resources_dir / "release-manifest.json"
    pinned_manifest.parent.mkdir(parents=True, exist_ok=True)
    apple_manifest = {
        "schemaVersion": manifest.get("schemaVersion", 1),
        "sourceRepository": manifest.get("sourceRepository", "Kaleaon/linkpoint-design"),
        "sourceCommit": manifest.get("sourceCommit"),
        "releaseTag": manifest.get("releaseTag"),
        "bundles": applied_bundles,
    }
    pinned_manifest.write_text(json.dumps(apple_manifest, indent=2) + "\n", encoding="utf-8")

    return apple_manifest


def _verify_and_copy_bundle(
    bundle_dir: Path,
    resources_dir: Path,
    filename: str,
    entry: dict,
) -> None:
    if not isinstance(entry, dict):
        raise ValueError(f"manifest.json bundle entry for '{filename}' must be an object")
    src = bundle_dir / filename
    if not src.is_file():
        raise FileNotFoundError(f"Missing bundle file '{filename}' in {bundle_dir}")

    expected_sha = entry.get("sha256")
    actual_sha = sha256_file(src)
    if expected_sha != actual_sha:
        raise ValueError(
            f"SHA-256 mismatch for {filename}: expected {expected_sha}, got {actual_sha}"
        )
    expected_bytes = entry.get("bytes")
    if isinstance(expected_bytes, int) and src.stat().st_size != expected_bytes:
        raise ValueError(
            f"Byte-length mismatch for {filename}: expected {expected_bytes}, got {src.stat().st_size}"
        )
    # Ensure valid JSON before copying
    json.loads(src.read_text(encoding="utf-8"))

    dest = resources_dir / filename
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(src, dest)


def verify_manifest(
    manifest_path: Path = DEFAULT_MANIFEST_PATH,
    repo_root: Path = REPO_ROOT,
) -> dict:
    if not manifest_path.is_file():
        raise FileNotFoundError(f"Missing release manifest at {manifest_path}")

    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    if manifest.get("schemaVersion") != 1:
        raise ValueError(f"Unsupported release-manifest schemaVersion: {manifest.get('schemaVersion')!r}")

    source_commit = manifest.get("sourceCommit")
    if not isinstance(source_commit, str) or not _COMMIT_SHA_RE.fullmatch(source_commit):
        raise ValueError(f"Invalid sourceCommit in release-manifest.json: {source_commit!r}")

    bundles = manifest.get("bundles")
    if not isinstance(bundles, dict) or "screen-catalog.json" not in bundles:
        raise ValueError("release-manifest.json must declare a 'screen-catalog.json' bundle entry")

    resources_dir = repo_root / "LinkpointTests" / "Resources"
    for filename, entry in bundles.items():
        if not isinstance(entry, dict):
            raise ValueError(f"Bundle entry '{filename}' must be an object")
        target = resources_dir / filename
        if not target.is_file():
            raise FileNotFoundError(f"Missing vendored resource '{filename}' at {target}")
        expected_sha = entry.get("sha256")
        if not isinstance(expected_sha, str) or not _SHA256_RE.fullmatch(expected_sha):
            raise ValueError(f"Invalid sha256 for '{filename}': {expected_sha!r}")
        actual_sha = sha256_file(target)
        if actual_sha != expected_sha:
            raise ValueError(
                f"SHA-256 mismatch for {filename}: expected {expected_sha}, got {actual_sha}"
            )
        expected_bytes = entry.get("bytes")
        if isinstance(expected_bytes, int) and target.stat().st_size != expected_bytes:
            raise ValueError(
                f"Byte-length mismatch for {filename}: expected {expected_bytes}, got {target.stat().st_size}"
            )
        json.loads(target.read_text(encoding="utf-8"))

    return manifest


def evaluate_drift(
    manifest_path: Path,
    canonical_tokens_path: Path,
    latest_tag: str,
    latest_head: str,
) -> dict:
    normalized_tag = validate_latest_tag(latest_tag)
    normalized_head = validate_latest_head(latest_head)

    pinned_tag = None
    pinned_commit = None

    if manifest_path.is_file():
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        pinned_tag = manifest.get("releaseTag")
        pinned_commit = manifest.get("sourceCommit")
    elif canonical_tokens_path.is_file():
        tokens = json.loads(canonical_tokens_path.read_text(encoding="utf-8"))
        pinned_commit = tokens.get("sourceCommit")

    release_drifted = bool(normalized_tag) and pinned_tag != normalized_tag
    head_drifted = pinned_commit != normalized_head

    if not pinned_tag and normalized_tag:
        status = "unpinned"
    elif release_drifted:
        status = "stale_release"
    elif head_drifted:
        status = "behind_main_head"
    else:
        status = "in_sync"

    return {
        "status": status,
        "pinned_tag": pinned_tag or "none",
        "latest_tag": normalized_tag or "none",
        "pinned_commit": pinned_commit or "unknown",
        "latest_head": normalized_head,
        "release_drifted": release_drifted,
        "head_drifted": head_drifted,
    }


def render_drift_markdown(report: dict) -> str:
    icon = "PASS" if report["status"] == "in_sync" else "DRIFT"
    lines = [
        f"### Linkpoint-Apple Design Contract Parity ({icon}: `{report['status']}`)",
        "",
        "| Metric | Pinned (Apple) | Latest (`linkpoint-design`) |",
        "| --- | --- | --- |",
        f"| Release tag | `{report['pinned_tag']}` | `{report['latest_tag']}` |",
        f"| Source commit | `{report['pinned_commit'][:12]}` | `{report['latest_head'][:12]}` |",
        "",
    ]
    if report["status"] != "in_sync":
        lines.append(
            "Action: wait for or trigger the `Sync Design Tokens` workflow to open/update the rolling sync PR."
        )
    return "\n".join(lines) + "\n"


def is_echo_loop_commit(author: str, message: str) -> tuple[bool, str]:
    normalized_author = (author or "").strip()
    if normalized_author in BOT_AUTHORS:
        return True, f"bot author '{normalized_author}'"
    lower_msg = (message or "").lower()
    for trailer in SYNC_TRAILERS:
        if trailer.lower() in lower_msg:
            return True, f"sync trailer '{trailer}'"
    return False, ""


def write_github_outputs(values: dict[str, str]) -> None:
    out_path = os.environ.get("GITHUB_OUTPUT")
    if not out_path:
        return
    with open(out_path, "a", encoding="utf-8") as fh:
        for k, v in values.items():
            fh.write(f"{k}={v}\n")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Apple linkpoint-design release sync helper")
    sub = parser.add_subparsers(dest="cmd", required=True)

    apply_p = sub.add_parser("apply", help="Verify and apply a downloaded release bundle directory")
    apply_p.add_argument("--bundle-dir", type=Path, required=True)
    apply_p.add_argument("--repo-root", type=Path, default=REPO_ROOT)

    verify_p = sub.add_parser("verify-manifest", help="Verify vendored resources against release-manifest.json")
    verify_p.add_argument("--manifest", type=Path, default=DEFAULT_MANIFEST_PATH)
    verify_p.add_argument("--repo-root", type=Path, default=REPO_ROOT)

    drift_p = sub.add_parser("check-drift", help="Compare pinned release metadata against latest release/HEAD")
    drift_p.add_argument("--manifest", type=Path, default=DEFAULT_MANIFEST_PATH)
    drift_p.add_argument("--canonical-tokens", type=Path, default=DEFAULT_CANONICAL_TOKENS_PATH)
    drift_p.add_argument("--latest-tag", default="")
    drift_p.add_argument("--latest-head", default="")
    drift_p.add_argument("--summary-file", type=Path, default=None)
    drift_p.add_argument("--fail-on-drift", action="store_true")

    echo_p = sub.add_parser("check-echo-loop", help="Check whether a commit is a bot/downstream sync commit")
    echo_p.add_argument("--commit", default="HEAD")
    echo_p.add_argument("--author", default=None)
    echo_p.add_argument("--message", default=None)

    args = parser.parse_args(argv)

    if args.cmd == "apply":
        manifest = verify_and_apply(args.bundle_dir, repo_root=args.repo_root)
        release_tag = manifest.get("releaseTag") or "untagged"
        source_commit = (manifest.get("sourceCommit") or "unknown")[:12]
        print(
            f"[sync-design-release] Applied {release_tag} "
            f"({source_commit}) with {len(manifest['bundles'])} verified bundles."
        )
        write_github_outputs(
            {
                "release_tag": manifest.get("releaseTag") or "",
                "source_commit": manifest.get("sourceCommit") or "",
            }
        )
        return 0

    if args.cmd == "verify-manifest":
        try:
            manifest = verify_manifest(manifest_path=args.manifest, repo_root=args.repo_root)
        except (FileNotFoundError, ValueError, json.JSONDecodeError) as exc:
            print(f"[sync-design-release] ERROR: {exc}", file=sys.stderr)
            return 1
        print(
            f"[sync-design-release] OK: verified {len(manifest['bundles'])} vendored bundle(s) "
            f"against {args.manifest} (sourceCommit={manifest['sourceCommit'][:12]})."
        )
        return 0

    if args.cmd == "check-drift":
        try:
            report = evaluate_drift(
                args.manifest,
                args.canonical_tokens,
                latest_tag=args.latest_tag.strip(),
                latest_head=args.latest_head.strip(),
            )
        except ValueError as exc:
            print(f"[sync-design-release] ERROR: {exc}", file=sys.stderr)
            return 2
        md = render_drift_markdown(report)
        print(md)
        if args.summary_file:
            args.summary_file.parent.mkdir(parents=True, exist_ok=True)
            with args.summary_file.open("a", encoding="utf-8") as fh:
                fh.write(md)
        write_github_outputs(
            {
                "status": report["status"],
                "release_drifted": str(report["release_drifted"]).lower(),
                "head_drifted": str(report["head_drifted"]).lower(),
            }
        )
        if args.fail_on_drift and report["status"] != "in_sync":
            return 1
        return 0

    if args.cmd == "check-echo-loop":
        author = args.author
        message = args.message
        if author is None:
            author = subprocess.check_output(
                ["git", "log", "-1", "--format=%an", args.commit], text=True
            ).strip()
        if message is None:
            message = subprocess.check_output(
                ["git", "log", "-1", "--format=%B", args.commit], text=True
            )
        skip, reason = is_echo_loop_commit(author, message)
        write_github_outputs({"skip": str(skip).lower(), "reason": reason})
        if skip:
            print(f"[sync-design-release] Skipping upstream dispatch: {reason}")
        else:
            print(f"[sync-design-release] Eligible for upstream dispatch (author={author}).")
        return 0

    return 2


if __name__ == "__main__":
    sys.exit(main())
