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

### Signed repository (recommended)

Add the Flathub remote (for the runtime dependency) and this repository's
signed OSTree repository, then install the `stable` branch:

```sh
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak remote-add --user --if-not-exists kilo-unofficial https://dafritz84.github.io/kilo-desktop-flatpak/index.flatpakrepo
flatpak install --user kilo-unofficial io.github.dafritz84.kilo-desktop//stable
```

The `--user` Flathub remote (or an existing system-installed
`org.freedesktop.Platform//25.08`) is required because user-installed apps
resolve runtime dependencies from the user's remotes; CI integration tests use
the same setup. No root privileges are required for the app install.

The repository descriptor embeds the repository GPG key, and `flatpak install`
validates repository and commit signatures. Do not use `--no-gpg-verify`.

Run it from your application menu ("Kilo Desktop (unofficial)") or:

```sh
flatpak run io.github.dafritz84.kilo-desktop//stable
```

### Bundle (alternative)

Download the bundle for a release from this repository's releases, then:

```sh
flatpak install --user io.github.dafritz84.kilo-desktop.flatpak
```

Bundles are static: they do not receive updates from the `kilo-unofficial`
remote.

### Migrating from a bundle

If you previously installed a versioned bundle branch (e.g. `1.0.3`), remove it
before installing from the repository so both branches are not left installed:

```sh
flatpak uninstall --user io.github.dafritz84.kilo-desktop//1.0.3
```

Application data persists under `~/.var/app/io.github.dafritz84.kilo-desktop/`.
If both branches are installed, use explicit `//stable` refs for `run`, `info`,
`update`, and `uninstall`.

## Update / uninstall

```sh
flatpak update --user                                        # update all user apps
flatpak update --user io.github.dafritz84.kilo-desktop//stable
flatpak info --user io.github.dafritz84.kilo-desktop//stable
flatpak uninstall --user io.github.dafritz84.kilo-desktop//stable
```

The in-app updater only links to upstream `.deb`/`.rpm` downloads; ignore it.
Updates come from the `kilo-unofficial` remote on GitHub Pages (branch
`stable`): `flatpak update` follows new commits across upstream versions.
Release bundles remain available for manual/offline installs.

## Verification

```sh
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak remote-add --user --if-not-exists kilo-unofficial https://dafritz84.github.io/kilo-desktop-flatpak/index.flatpakrepo
flatpak remote-info --user kilo-unofficial io.github.dafritz84.kilo-desktop//stable
flatpak install --user kilo-unofficial io.github.dafritz84.kilo-desktop//stable
flatpak run io.github.dafritz84.kilo-desktop//stable
flatpak update --user io.github.dafritz84.kilo-desktop//stable
flatpak remote-info --log --user kilo-unofficial io.github.dafritz84.kilo-desktop//stable
```

To verify updates, publish a release that actually produces a new OSTree commit,
run `flatpak update --user io.github.dafritz84.kilo-desktop//stable`, and
compare commit hashes from `flatpak info --user` and `flatpak remote-info --log`.
A `+pkg` tag that does not change the payload may not create a new commit and is
not sufficient to prove updates; use a real source/version change (or changed
metadata) for the update test.

A successful install/update without `--no-gpg-verify` confirms signature
verification; a wrong or missing signature fails with a GPG error.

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

## Maintainer setup

The signed repository is published to GitHub Pages by the "Publish Flatpak
repository" workflow (`.github/workflows/pages.yml`) using
[Flatter](https://github.com/andyholmes/flatter). It runs after a successful
`Release` workflow, or manually from `main` via `workflow_dispatch`.

One-time manual GitHub steps:

1. Generate a dedicated signing key **outside the repository** (never commit it
   or reuse a personal key). This creates a 10-year RSA-4096 signing key and
   prompts for a passphrase:

   ```sh
   mkdir -m 700 "$HOME/flatter-gpg"
   gpg --homedir "$HOME/flatter-gpg" --quick-gen-key 'Kilo Desktop Flatpak Repo <you@example.com>' rsa4096 sign 10y
   (umask 077; gpg --homedir "$HOME/flatter-gpg" --armor --export-secret-key 'Kilo Desktop Flatpak Repo <you@example.com>' > "$HOME/flatter-gpg/secret.asc")
   gh secret set GPG_PRIVATE_KEY < "$HOME/flatter-gpg/secret.asc"
   shred -u "$HOME/flatter-gpg/secret.asc"
   ```

   If the key has a passphrase, also add it: `gh secret set GPG_PASSPHRASE`
   (the signing preflight fails in the headless container without it). Export
   the public key and back up the entire `~/flatter-gpg` directory plus its
   revocation certificate offline. Never print the secret key to the terminal
   or paste it into issues/logs.

2. Repository → Settings → Secrets and variables → Actions: add
   `GPG_PRIVATE_KEY` (armored secret key export) and `GPG_PASSPHRASE` when the
   key has a passphrase. The UI can be used instead of `gh`.

3. Settings → Pages → Build and deployment → Source: **GitHub Actions**. The
   first successful run publishes to
   `https://dafritz84.github.io/kilo-desktop-flatpak/`.

4. Optionally restrict the `github-pages` environment to `main`/tags or use
   required reviewers for stricter protection.

5. Seed/republish: Actions → "Publish Flatpak repository" → Run workflow from
   `main`, or publish a `v<upstream>+pkg<N>` tag (the workflow runs after the
   Release workflow succeeds).

## Maintenance

- Keep the signing key backed up and renew/rotate it before the 10-year expiry.
  Rotating the key changes `index.flatpakrepo`, while existing remotes keep the
  old key. Users can accept a new key with
  `flatpak remote-modify --user --gpg-import=/path/newkey.asc kilo-unofficial`;
  to fully remove the old trust, uninstall/reinstall or delete and re-add the
  remote. Avoid rotation where possible.
- The workflow sets `cache-key: flatter` (Flatter's default) for the GitHub
  Actions cache that carries repository history between runs. Unused caches
  expire and the repository has a 10 GB cache limit; when the cache is evicted
  or the key is rotated, the published repository starts from the current build
  and old commits/objects may no longer be served (clients may re-download).
  Rotate `cache-key` (e.g. `flatter-2`) if the repository grows too large or
  needs a clean rebuild, and note GitHub Pages size/bandwidth guidance and
  Flatter's throttling warning.
- Upstream bumps continue via the existing `check-upstream` PR workflow;
  publishing a tag triggers Release and then Pages.
- The repository URL and remote name are fixed; do not rename them. If the
  manifest runtime version changes, update the Flatter container tag and digest
  in `pages.yml` (the workflow's runtime guard fails otherwise).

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