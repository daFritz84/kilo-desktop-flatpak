#!/usr/bin/env python3
"""Open a maintainer-review PR when a new stable Kilo Desktop release appears.

Idempotent: if a PR already exists for the proposed version, the branch is
force-updated and the run exits 0 without creating a duplicate PR. Never
releases anything; a human must review checksums and merge.

Uses only the stdlib for API access (authenticated with GH_TOKEN when
present) and the `gh` CLI (authenticated via GH_TOKEN) for git/PR
operations.
"""

import datetime
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request

REPO = "Kilo-Org/kilo-desktop"
API = f"https://api.github.com/repos/{REPO}/releases?per_page=30"
SOURCES = "packaging/sources.yml"
MANIFEST = "packaging/io.github.dafritz84.kilo-desktop.yml"
METADATA = "packaging/metadata/io.github.dafritz84.kilo-desktop.metainfo.xml"
STABLE_TAG = re.compile(r"^v\d+\.\d+\.\d+$")


def fail(msg: str) -> None:
    print(f"update-upstream: {msg}", file=sys.stderr)
    sys.exit(1)


def fetch_releases():
    headers = {"Accept": "application/vnd.github+json"}
    token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(API, headers=headers)
    last = "unknown error"
    for attempt in range(3):
        try:
            with urllib.request.urlopen(req, timeout=60) as resp:
                data = json.load(resp)
            if not isinstance(data, list):
                fail(f"unexpected API response: {data}")
            return data
        except urllib.error.HTTPError as exc:
            if exc.code in (403, 429, 500, 502, 503, 504):
                last = f"GitHub API returned {exc.code}"
            else:
                fail(f"GitHub API error: {exc.code} {exc.reason}")
        except (urllib.error.URLError, OSError, json.JSONDecodeError) as exc:
            last = f"network error talking to GitHub API: {exc}"
        if attempt < 2:
            time.sleep(5 * (attempt + 1))
    fail(f"{last} after 3 attempts; not opening a PR")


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


def update_metainfo(version: str) -> None:
    with open(METADATA, encoding="utf-8") as fh:
        text = fh.read()
    if re.search(rf'<release version="{re.escape(version)}"', text):
        return
    date = datetime.date.today().isoformat()
    entry = (
        f'    <release version="{version}" date="{date}">\n'
        f"      <description>\n"
        f"        <p>Packaged upstream release {version}.</p>\n"
        f"      </description>\n"
        f"    </release>\n"
    )
    updated, count = re.subn(
        r"^(  <releases>\n)",
        lambda m: m.group(1) + entry,
        text,
        count=1,
        flags=re.M,
    )
    if count != 1:
        fail(f"could not find <releases> block in {METADATA}")
    with open(METADATA, "w", encoding="utf-8") as fh:
        fh.write(updated)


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
    update_metainfo(new)

    run(["git", "checkout", "-B", branch])
    run(["git", "add", SOURCES, MANIFEST, METADATA])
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
            "- [ ] Confirm the AppStream metainfo release entry lists the new version first",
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