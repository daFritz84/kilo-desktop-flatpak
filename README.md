# Kilo Desktop — unofficial Flatpak packaging

**Unofficial.** This repository packages [Kilo Desktop](https://github.com/Kilo-Org/kilo-desktop)
as a Flatpak. It is not affiliated with, endorsed by, or maintained by the
Kilo project. "Kilo" and the Kilo branding belong to their respective owners.
The application binary is fetched from upstream GitHub Releases at build time
and is not stored in this repository.

Kilo Desktop is an Electron-based AI coding application. Upstream provides RPM
and DEB packages but no Flatpak; this project fills that gap for Flatpak-
compatible Linux distributions (primary target: Aurora / Fedora Atomic with
KDE Plasma on Wayland).

## Install

Download the bundle for the latest release, then:

```sh
flatpak install --user io.github.dafritz84.kilo-desktop.flatpak
```

Run it from your application menu ("Kilo Desktop (unofficial)") or:

```sh
flatpak run io.github.dafritz84.kilo-desktop
```

No root privileges are required for install, update, or removal.

## Update / uninstall

```sh
flatpak update --user io.github.dafritz84.kilo-desktop   # update
flatpak uninstall --user io.github.dafritz84.kilo-desktop # uninstall
```

Application data persists under `~/.var/app/io.github.dafritz84.kilo-desktop/`.

The in-app updater only links to upstream `.deb`/`.rpm` downloads; ignore it.
Updates for this package come from `flatpak update` and new bundles in this
repository's releases.

## Security note: host command execution

Kilo is a coding agent: to be useful it must run development commands in your
real development environment. This package therefore grants
`--talk-name=org.freedesktop.Flatpak`, which lets the app use
`flatpak-spawn --host` to execute commands on the host **by default**. This is
a deliberate tradeoff, not a sandbox bug: anything the app runs as you can do
as you on the host. `flatpak override` can only add permissions, not remove
baked-in ones, so users who do not want host execution must build a variant
manifest without that line (see [docs/sandbox.md](docs/sandbox.md) and
[docs/development.md](docs/development.md)).

The app also sees your whole home directory (`--filesystem=home`) so
workspaces keep their real host paths, and git operations are routed to your
**host** git (hooks, credential helpers, SSH agent, GPG signing) via the
`/app/bin/git` proxy. Both follow from the same tradeoff: the app acts as you
on the host.

The integrated terminal and the agent shell default to your **host** shell via
the `/app/bin/kilo-host-shell` proxy (a `flatpak-spawn --host` wrapper that
falls back to the sandbox shell when host execution is unavailable). To keep
using the sandbox shell, opt out with:

```sh
flatpak override --user --env=KILO_HOST_SHELL=0 io.github.dafritz84.kilo-desktop
```

## Building from source

Requirements: Fedora/RHEL-like host with `flatpak`, `flatpak-builder`, and the
Flathub remote (CI uses `ubuntu-24.04` with apt-installed equivalents).

```sh
scripts/build.sh          # builds build/ + repo/ and exports dist/*.flatpak
scripts/test.sh smoke     # install + smoke tests
scripts/test.sh all       # smoke + integration tests
```

See [docs/development.md](docs/development.md).

## Versioning

Release tags are `v<upstream-version>+pkg<N>` (e.g. `v1.0.2+pkg.1`). The
Flatpak branch encodes the upstream version (`1.0.2`); `N` is the packaging
revision. Pinned upstream artifacts (URL, size, SHA-256) live in
[packaging/sources.yml](packaging/sources.yml) and are only changed via
maintainer-reviewed pull requests opened by the upstream-check workflow.

## Limitations

- x86_64 only for now (an aarch64 upstream RPM exists; a CI matrix entry can be
  added after it is built and tested — no ARM64 support is claimed yet).
- CI smoke tests cannot cover a real desktop session; portal file chooser,
  integrated terminal, and Wayland-specific behavior are covered by the manual
  checklist in docs/development.md.
- Upstream license is OCVSAL 1.0 (source-available): production use requires a
  commercial agreement from the copyright holder, and redistribution of the
  binary is not clearly granted. This bundle embeds the upstream RPM; resolve
  that question (see docs/architecture.md "License") before publishing
  releases.

## Documentation

- [docs/architecture.md](docs/architecture.md) — packaging design, RPM layout, findings
- [docs/sandbox.md](docs/sandbox.md) — permissions and security tradeoffs
- [docs/development.md](docs/development.md) — build/test loop, manual checklist
- [docs/troubleshooting.md](docs/troubleshooting.md) — common issues