#!/usr/bin/env python3
"""Open a maintainer-review PR when a new stable Kilo Desktop release appears.

Idempotent: if a PR already exists for the proposed version, the branch is
force-updated and the run exits 0 without creating a duplicate PR. Never
releases anything; a human must review checksums and merge.

Uses only the stdlib for API access and the `gh` CLI (authenticated via
GH_TOKEN) for git/PR operations.
"""

import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.request

REPO = "Kilo-Org/kilo-desktop"
API = f"https://api.github.com/repos/{REPO}/releases?per_page=30"
SOURCES = "packaging/sources.yml"
MANIFEST = "packaging/io.github.dafritz84.kilo-desktop.yml"
STABLE_TAG = re.compile(r"^v\d+\.\d+\.\d+$")


def fail(msg: str) -> None:
    print(f"update-upstream: {msg}", file=sys.stderr)
    sys.exit(1)


def fetch_releases():
    req = urllib.request.Request(API, headers={"Accept": "application/vnd.github+json"})
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            return json.load(resp)
    except urllib.error.HTTPError as exc:
        if exc.code in (403, 429):
            fail(f"GitHub API rate limit or forbidden ({exc.code}); not opening a PR")
        fail(f"GitHub API error: {exc.code} {exc.reason}")
    except urllib.error.URLError as exc:
        fail(f"network error talking to GitHub API: {exc.reason}")


def pick_release(releases):
    for rel in releases:
        if rel.get("prerelease") or rel.get("draft"):
            continue
        if not STABLE_TAG.match(rel.get("tag_name", "")):
            continue
        rpm = next(
            (a for a in rel.get("assets", []) if a["name"].endswith(".x86_64.rpm")),
            None,
        )
        if rpm is None:
            continue
        return rel, rpm
    fail("no stable release with an x86_64 RPM asset found")


def current_version() -> str:
    with open(SOURCES, encoding="utf-8") as fh:
        m = re.search(r'^  version: "([^"]+)"$', fh.read(), re.M)
    if not m:
        fail(f"could not read current version from {SOURCES}")
    return m.group(1)


def sha_of(asset: dict) -> str:
    digest = asset.get("digest", "")
    if not digest.startswith("sha256:"):
        fail(f"asset {asset['name']} has no sha256 digest from the API")
    return digest[len("sha256:"):]


def rewrite_sources(version: str, tag: str, asset: dict) -> None:
    sha = sha_of(asset)
    with open(SOURCES, encoding="utf-8") as fh:
        text = fh.read()
    text = re.sub(r'^  version: "[^"]+"$', f'  version: "{version}"', text, count=1, flags=re.M)
    text = re.sub(r"^  release_tag: .*$", f"  release_tag: {tag}", text, count=1, flags=re.M)
    text = re.sub(r"^    file: .*$", f"    file: {asset['name']}", text, count=1, flags=re.M)
    text = re.sub(
        r"^    url: .*$",
        f"    url: {asset['browser_download_url']}",
        text,
        count=1,
        flags=re.M,
    )
    text = re.sub(r"^    size: .*$", f"    size: {asset['size']}", text, count=1, flags=re.M)
    text = re.sub(r"^    sha256: .*$", f"    sha256: {sha}", text, count=1, flags=re.M)
    with open(SOURCES, "w", encoding="utf-8") as fh:
        fh.write(text)


def rewrite_manifest(version: str, asset: dict) -> None:
    sha = sha_of(asset)
    with open(MANIFEST, encoding="utf-8") as fh:
        text = fh.read()
    text = re.sub(
        r'^default-branch: "[^"]+"$',
        f'default-branch: "{version}"',
        text,
        count=1,
        flags=re.M,
    )
    text = re.sub(
        r"^        url: .*/kilo-desktop-.*\.rpm$",
        f"        url: {asset['browser_download_url']}",
        text,
        count=1,
        flags=re.M,
    )
    text = re.sub(
        r"^      - bsdtar -xf kilo-desktop-.*\.rpm$",
        f"      - bsdtar -xf {asset['name']}",
        text,
        count=1,
        flags=re.M,
    )
    text = re.sub(
        r"^        sha256: [0-9a-f]{64}$",
        f"        sha256: {sha}",
        text,
        count=1,
        flags=re.M,
    )
    with open(MANIFEST, "w", encoding="utf-8") as fh:
        fh.write(text)


def run(cmd: list[str]) -> str:
    result = subprocess.run(cmd, capture_output=True, text=True)
    if result.returncode != 0:
        fail(f"{' '.join(cmd)} failed: {result.stderr.strip()}")
    return result.stdout


def main() -> None:
    old = current_version()
    rel, asset = pick_release(fetch_releases())
    new = rel["tag_name"].lstrip("v")
    if new == old:
        print(f"update-upstream: already on {old}; nothing to do")
        return

    branch = f"bot/upstream-v{new}"
    rewrite_sources(new, rel["tag_name"], asset)
    rewrite_manifest(new, asset)

    run(["git", "checkout", "-B", branch])
    run(["git", "add", SOURCES, MANIFEST])
    run(["git", "commit", "-m", f"chore: propose Kilo Desktop {new}"])
    run(["git", "push", "--force", "-u", "origin", branch])

    existing = run(["gh", "pr", "list", "--head", branch, "--state", "open", "--json", "number"])
    if existing.strip() not in ("", "[]"):
        print(f"update-upstream: PR already exists for {branch}; updated branch only")
        return

    notes = (rel.get("body") or "(no release notes)")[:2000]
    body = "\n".join(
        [
            "## Proposed upstream update (requires maintainer review)",
            "",
            f"- **Previous version:** {old}",
            f"- **New version:** {new}",
            f"- **Upstream release:** {rel['html_url']}",
            f"- **Asset:** {asset['name']}",
            f"- **URL:** {asset['browser_download_url']}",
            f"- **Size:** {asset['size']} bytes",
            f"- **SHA-256 (from GitHub API, not independently signed):** {sha_of(asset)}",
            "",
            "### Release notes (excerpt)",
            "",
            notes,
            "",
            "### Review checklist",
            "",
            "- [ ] Independently verify the SHA-256 above against a fresh download",
            "- [ ] Confirm the RPM layout still matches packaging/extract-rpm.sh expectations",
            "- [ ] Review release notes for breaking changes",
            "",
            "_Do not merge without completing the checklist. GitHub API digests are not",
            "independently verifiable signatures; this PR is the approval gate._",
        ]
    )
    run(
        [
            "gh",
            "pr",
            "create",
            "--head",
            branch,
            "--title",
            f"chore: update Kilo Desktop to {new}",
            "--body",
            body,
        ]
    )
    print(f"update-upstream: opened update PR for {new}")


if __name__ == "__main__":
    main()