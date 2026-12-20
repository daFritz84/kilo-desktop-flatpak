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
   - `packaging/extract-rpm.sh` unpacks the RPM with `bsdtar` (libarchive,
     present in the SDK — deterministic, no `rpm2cpio` needed), probes known
     electron-builder layouts (a fixed candidate list, then any directory
     containing `resources/`), locates the ELF executable, copies the app
     tree to `/app/kilo`, generates the `/app/bin/kilo-desktop` launcher from
     `packaging/wrappers/kilo-desktop.sh`, installs the `/app/bin/git`
     host-git proxy and `/app/bin/kilo-host-shell` proxy, and installs the
     upstream icon under our app ID. If no layout matches, the build fails
     loudly with a directory dump — layout drift is caught at build time, not
     in users' hands.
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

## Git: host proxy with bundled fallback

Git operations are routed to the **host's** git through the `/app/bin/git`
proxy (`packaging/wrappers/kilo-host-git.sh`), so hooks, credential helpers,
the SSH agent and GPG signing behave as on the host. The proxy falls back to
a bundled git when host execution is unavailable or the cwd does not exist on
the host; that bundled git is built from tag `v2.56.1` + commit
`03b41523c576f26ad34085378717a0c1b287470f` (see `packaging/sources.yml`) and
installed as `/app/libexec/git` so it never shadows the proxy.

Build notes (verified against git's Makefile):

- git has no `--without-perl`-style configure flags; features are disabled
  with `NO_*` make variables: `NO_GETTEXT`, `NO_PERL`, `NO_TCLTK`,
  `NO_EXPAT`.
- `NO_RUST=YesPlease` keeps the build cargo-free (Sdk has no Rust
  toolchain). This is only valid because the pinned version is < 3.0; Git 3.0
  makes Rust mandatory, so bumping past 2.x requires a Rust-enabled build
  (add a cargo module or prebuilt static git).
- curl support is kept (https transports); the Sdk provides libcurl.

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
for Wayland. Audit of the packaging-relevant spawn paths (upstream source at
v1.0.x, shallow clone, 2026-12):

- **Integrated terminal honours `$SHELL`.** `plugins/terminal/src/main/sessions/shell-launch.ts`
  (`resolveShellCandidates`) tries `env["SHELL"]` first, then `/bin/zsh`,
  `/bin/bash`, `/bin/sh`. Our launcher's `SHELL=/app/bin/kilo-host-shell`
  therefore routes the terminal through the host proxy.
- **The app resolves the login shell's environment.** `apps/desktop/src/main/kernel/KernelApplication.ts`
  runs the npm `shell-env` package (which spawns `$SHELL`) and merges the
  result into `process.env`; daemons — including the agent server — inherit
  it. Our proxy therefore also hands the app the host's PATH/tool homes.
- **The agent's command tool is closed.** Command execution lives inside the
  bundled `kilo` CLI (`kilo serve` child, managed by
  `plugins/core/src/main/agent/KiloServerManager.ts`); its source is not in
  the public monorepo, so whether it spawns commands via `$SHELL` or a fixed
  `sh -c` cannot be verified statically. Desktop passes CLI config inline
  (`KILO_CONFIG_CONTENT`), but the existence of a shell override key is
  unverified; docs/troubleshooting.md documents the `kilo.jsonc` workaround
  on that assumption.
- Cancellation: both proxies pass `--watch-bus`, so host children die with
  the app; Ctrl+C propagation from the agent is a manual checklist item.

The integration test probes git, sandbox network, and config persistence; the
manual checklist in `docs/development.md` covers agent startup/shutdown,
workspace access and cancellation on a real desktop. Findings from probing
`/app/kilo/resources/` should be recorded here as they are confirmed.

## License

Upstream's `LICENSE.md` (read 2026-12) is the **Open Core Ventures Source
Available License (OCVSAL) 1.0**: production use requires a valid commercial
agreement from the copyright holder; modification, testing and publishing
modifications are free. The license is **silent on redistribution of
unmodified binaries**, and this bundle embeds the upstream RPM — a legal grey
zone that must be resolved before publishing releases. The plan's default
mitigation (download-at-install via `extra-data`, so the bundle never carries
the binary) is the safe fallback if redistribution cannot be confirmed.
End-user production use is upstream's concern, not this repository's; our
concern is only the redistribution in the bundle. This repository's MIT
license covers only the packaging materials (see `LICENSE` scope note).