# Architecture

How this repository packages Kilo Desktop as a Flatpak.

## Strategy: repackage the upstream RPM

Kilo Desktop is built with electron-builder. Upstream publishes RPM and DEB
packages per release. This project repackages the pinned x86_64 RPM rather
than building from source, because:

- The RPM is the official artifact; rebuilding from source would diverge from
  what upstream ships and from what users get on RPM systems.
- electron-builder output is self-contained (bundled Electron + node +
  resources), so extraction into `/app` needs no runtime from the host.

Building from source remains the fallback if redistribution of the RPM is ever
prohibited by the upstream license (see "License" below).

## Pipeline

1. `packaging/sources.yml` pins the upstream release: tag, asset URL, size,
   SHA-256. It is the single source of truth; `scripts/update-upstream.py`
   keeps the flatpak-builder manifest in sync (the manifest schema has no
   version key, so the Flatpak branch `default-branch` carries the upstream
   version).
2. `scripts/build.sh` runs `flatpak-builder` against
   `packaging/io.github.dafritz84.kilo-desktop.yml`:
   - The RPM is a `type: file` source with a mandatory `sha256` (the
     manifest schema rejects URL sources without a checksum), so a
     mismatched/tampered artifact aborts the build.
   - `packaging/extract-rpm.sh` unpacks the RPM with `rpm2cpio | cpio`,
     probes known electron-builder layouts (`opt/Kilo`, `opt/kilo-desktop`,
     `usr/lib/kilo-desktop`, `usr/share/kilo-desktop`, then any directory
     containing `resources/`), locates the ELF executable, copies the app
     tree to `/app/kilo`, generates the `/app/bin/kilo-desktop` launcher from
     `packaging/wrappers/kilo-desktop.sh`, and installs the upstream icon
     under our app ID. If no known layout matches, the build fails loudly
     with a directory dump — layout drift is caught at build time, not in
     users' hands.
   - `git` is bundled from a pinned tag+commit (see below).
3. Tests run against the installed app (see `tests/`), then a bundle is
   exported and published via the release workflow.

## Versioning

- Release tags: `v<upstream>+pkg<N>` (e.g. `v1.0.2+pkg.1`).
- Flatpak branch = upstream version (`1.0.2`), since the manifest schema has
  no version field. The release workflow asserts the installed ref matches
  the tag before publishing.
- `N` is the packaging revision for changes that don't change the upstream
  version (manifest fixes, permission changes, etc.).

## Bundled git

Kilo performs Git operations (status, diff, commits) inside the sandbox. The
`org.freedesktop.Platform` runtime does not ship git, so a pinned git is
built into the app (`/app/bin/git`) from tag `v2.56.1` + commit
`03b41523c576f26ad34085378717a0c1b287470f` (see `packaging/sources.yml`).

Build notes (verified against git's Makefile):

- git has no `--without-perl`-style configure flags; features are disabled
  with `NO_*` make variables: `NO_GETTEXT`, `NO_PERL`, `NO_TCLTK`,
  `NO_EXPAT`.
- `NO_RUST=YesPlease` keeps the build cargo-free (Sdk 24.08 has no Rust
  toolchain). This is only valid because the pinned version is < 3.0; Git 3.0
  makes Rust mandatory, so bumping past 2.x requires a Rust-enabled build
  (add a cargo module or prebuilt static git).
- curl support is kept (https transports); Sdk 24.08 provides libcurl.

## Checksum / provenance model

GitHub Releases exposes per-asset SHA-256 digests via its API, but upstream
does not sign artifacts with an independently verifiable key. Therefore:

- CI and builds verify SHA-256 strictly (`scripts/verify-artifact.sh`, and
  flatpak-builder's mandatory source checksums).
- SHA-256 from the GitHub API is **not** treated as an independent attestation
  (an attacker controlling the release could also control the API digest).
- New versions therefore require a human: the update workflow opens a PR with
  the metadata and a review checklist; a maintainer must independently verify
  the checksum (e.g. against a second network path or the upstream website)
  before merging. No release is ever produced from an unreviewed bump.

## Agent server / CLI

The Kilo CLI and agent server ship inside the app's `resources/` tree
(extracted with the app). The wrapper sets `ELECTRON_OZONE_PLATFORM_HINT=auto`
for Wayland. Agent-server internals were not reverse-engineered for v1; the
integration test probes bundled git, sandbox network, and config persistence,
and the manual checklist in `docs/development.md` covers agent startup/shutdown
and workspace access on a real desktop. Findings from probing
`/app/kilo/resources/` should be recorded here as they are confirmed.

## License

Upstream's license is reported as "Other" (NOASSERTION) by GitHub; the
authoritative text is `LICENSE.md` in the upstream repository. This
repository's MIT license covers only the packaging materials (see `LICENSE`
scope note). Before the first public release, confirm upstream's terms permit
redistributing the RPM as part of a Flatpak bundle; if not, switch to a
download-at-install design (out of scope for v1).