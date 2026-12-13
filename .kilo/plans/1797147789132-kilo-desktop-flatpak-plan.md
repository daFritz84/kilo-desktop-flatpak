# Plan: Kilo Desktop Flatpak (unofficial packaging)

App ID: `io.github.sseifried.kilo-desktop` (user-confirmed).
Host execution via `flatpak-spawn --host`: **enabled by default** (user-confirmed), security tradeoff documented in `docs/sandbox.md` and README.

## Context / research findings

- Upstream: `Kilo-Org/kilo-desktop` (TypeScript monorepo, electron-builder). Latest stable: **v1.0.2**; assets `kilo-desktop-1.0.2-1.x86_64.rpm`, `.arm64.rpm`, `.deb`, nupkg, exe, dmg. Preview releases use tags like `v1.0.3-preview-261211-18080` and are marked `prerelease: true` — **exclude prereleases** (filter on `prerelease == false`).
- GitHub Releases API supplies per-asset `sha256` digests, but no independent signatures → every version bump goes through a **maintainer-approved PR**; update workflow never releases.
- RPM is electron-builder output (app dir under `/opt/<Product>`, desktop file/icon in standard dirs). Paths may drift → extraction script must *discover* the app dir/executable and fail loudly on unexpected layout.
- Upstream license is "Other" (NOASSERTION). Packaging repo LICENSE = MIT for *our scripts/manifest only*; README states app binary/branding belong to Kilo and this is unofficial. Verify `LICENSE.md` redistribution terms before first public release.
- No existing Flatpak/Flathub app with a Kilo ID found.

## Decisions

1. **Repackage the pinned RPM** via a `flatpak-builder` script module (rpm2cpio/cpio). No from-source app build.
2. **Runtime**: `org.freedesktop.Platform` 24.08; `sdk` = `org.freedesktop.Sdk` 24.08 (build-time only). GPU via `org.freedesktop.Platform.GL.default` extension (automatic with `--device=dri`).
3. **finish-args** (least privilege + documented host-exec exception):
   - `--socket=wayland`, `--socket=fallback-x11`, `--device=dri`
   - `--share=network` (model APIs incl. localhost)
   - `--talk=name=org.freedesktop.Flatpak` (enables `flatpak-spawn --host`; this is the deliberate host-exec grant)
   - No blanket filesystem: project dirs come via xdg-desktop-portal OpenFolder (works on KDE Plasma via xdg-desktop-portal-kde). Config persists automatically under `~/.var/app/io.github.sseifried.kilo-desktop/`.
   - Explicitly NOT granted: `--filesystem=host`, `--filesystem=home`, `--device=all`, session-bus talk beyond Flatpak.
4. **Git**: bundle git (pinned source tarball built in Sdk, installed to `/app/bin`) so in-sandbox Git operations work; host git remains reachable via the terminal/host-exec path. **Verified against git's Makefile**: git builds with Makefile variables, not `--without-perl`-style configure flags — pass `NO_PERL=YesPlease NO_TCLTK=YesPlease NO_GETTEXT=YesPlease` (keep curl-enabled for https; Sdk 24.08 provides libcurl). Pin a git release < 3.0 and pass `NO_RUST=YesPlease` (Git 3.0 makes Rust mandatory; Sdk 24.08 has no cargo). Rationale documented in `docs/architecture.md`.
5. **Electron/Chromium sandbox**: keep enabled (Flatpak bubblewrap permits nested user namespaces on Fedora Atomic/Aurora; Chromium uses userns fallback inside Flatpak). Only add `--no-sandbox` if smoke test proves failure, with justification in `docs/sandbox.md`.
6. **Versioning**: release tags `v<upstream>+pkg<N>` (e.g. `v1.0.2+pkg.1`). `packaging/sources.yml` is the single source of truth for upstream version + artifact URL/size/sha256. **Verified against the flatpak-builder manifest JSON schema: there is NO top-level `version` key** (and `app-id` is deprecated in favor of `id`). The exported version must be encoded via `default-branch: <upstream version>` so the bundle ref becomes `io.github.sseifried.kilo-desktop/<version>`; the release job must assert the bundle ref matches the tag's upstream part and fail otherwise.
7. **Architectures**: x86_64 only initially; CI structured as a matrix so `arm64` (upstream RPM exists) can be added later without redesign. Do not claim ARM64 support until built+tested.

## Repository layout

```
.github/workflows/{ci.yml,check-upstream.yml,release.yml}
packaging/
  io.github.sseifried.kilo-desktop.yml   # flatpak-builder manifest
  sources.yml                            # pinned upstream version + artifacts (version, url, size, sha256)
  extract-rpm.sh                         # RPM -> /app with layout discovery
  wrappers/kilo-desktop.sh               # launcher env setup (installed as /app/bin/kilo-desktop)
  metadata/{io.github.sseifried.kilo-desktop.desktop,kilo-desktop.svg,kilo-desktop.metainfo.xml}
scripts/{update-upstream.py,verify-artifact.sh,build.sh,test.sh}
tests/{smoke/,integration/}
docs/{architecture.md,sandbox.md,development.md,troubleshooting.md}
README.md  LICENSE  .gitignore
```

## Ordered tasks

1. **Scaffold**: README (unofficial disclaimer, install/update/uninstall, limitations), MIT LICENSE (packaging only), `.gitignore` (`.flatpak/`, `repo/`, `build/`, `*.rpm`, `.cache/`), empty `docs/` files to be filled by task 9.
2. **Pin v1.0.2** in `packaging/sources.yml`: x86_64 RPM URL, size, sha256 (`9fc469c870b6e5c708db0fb609da5fbf394f4c03868b7add09d1c5b4e0e1582a` — re-verify by fresh download + `sha256sum`). `scripts/verify-artifact.sh <file> <sha256>`: strict compare, non-zero exit on mismatch, no bypass path.
3. **Manifest** `packaging/io.github.sseifried.kilo-desktop.yml` (schema-verified keys only; no `version` key exists):
   - `id: io.github.sseifried.kilo-desktop` (use `id`, not deprecated `app-id`), `default-branch: <upstream version>`, `runtime: org.freedesktop.Platform`, `runtime-version: '24.08'`, `sdk: org.freedesktop.Sdk`, `command: kilo-desktop`, `finish-args` per Decision 3.
   - Module `git`: `type: archive` source from pinned git release tarball URL + `sha256` (schema makes sha256 mandatory for URL sources — good); build with `make` + `NO_PERL/NO_TCLTK/NO_GETTEXT/NO_RUST` variables per Decision 4, `make install` into `/app`.
   - Module `kilo-desktop`: `buildsystem: simple` with a `type: shell` source running `extract-rpm.sh` against the RPM (fetch the RPM in CI/build.sh into a local `path:`/`url:` source with pinned sha256 so `flatpak-builder --download-only` works), then `post-install`: install desktop file/icon/metainfo into `/app/share`, copy `wrappers/kilo-desktop.sh` to `/app/bin/kilo-desktop`.
   - `cleanup:` list to strip docs/locales/tests from the extracted tree to shrink the bundle.
4. **`packaging/extract-rpm.sh`** algorithm: extract with `rpm2cpio | cpio -idm` into workdir; locate app dir by probing known electron-builder patterns in order (`opt/Kilo`, `opt/kilo-desktop`, `usr/lib/kilo-desktop`, `usr/share/kilo-desktop`) — first match containing the Electron executable + `resources/` wins; if none match, exit 1 with a diagnostic listing the extracted top-level tree (so layout drift is caught immediately, and `check-upstream.yml` surfaces it in the bump PR). Copy app dir to `/app/kilo`; resolve executable name from the desktop file's `Exec=` if it differs; generate `/app/bin/kilo-desktop` wrapper that exports `ELECTRON_OZONE_PLATFORM_HINT=auto` and execs the binary with `"$@"`.
5. **Scripts**: `build.sh` (ensures flathub remote + `--install-deps-from=flathub`, runs flatpak-builder with `--cache-dir`, then `flatpak build-bundle` to `dist/`); `test.sh` (runs `tests/smoke` then `tests/integration` when a built repo dir is available; skips desktop-only tests with a clear message).
6. **Tests**:
   - `tests/smoke/`: install bundle into temp `--user` remote; `desktop-file-validate` the desktop file; xmllint/`appstream-cli` check on metainfo; icon file present; launch under `xvfb-run` with `--verbose`, assert the process is alive after N seconds and exits cleanly on SIGTERM; grep logs for fatal patterns.
   - `tests/integration/`: config persistence (run twice, `~/.var/app/.../config` survives), in-sandbox `/app/bin/git --version`, network probe inside sandbox, agent-server startup probe if discoverable in app `resources/` (probe during first build and record findings in `docs/architecture.md`).
   - Real-desktop-only checks (portal file chooser, integrated terminal, Wayland specifics, host-exec behavior) → manual checklist in `docs/development.md`, clearly separated from automated tests.
7. **CI** `.github/workflows/ci.yml`: triggers `pull_request`, `push` (default branch), `workflow_dispatch`; top-level `permissions: contents: read`; concurrency group per ref; `timeout-minutes: 60`; jobs: (a) `validate` — YAML lint of manifest+workflows, `shellcheck` on scripts, `python -m py_compile` on update script; (b) `build` — ubuntu-24.04, apt-install flatpak/flatpak-builder/desktop-file-validate/xvfb, download+verify artifact via `verify-artifact.sh`, build via `build.sh`, run smoke tests, `flatpak build-bundle`, upload bundle + SHA256SUMS as artifact; (c) `integration` — runs integration tests against the built repo dir from job (b). Pin all third-party actions to commit SHAs. Cache only the flatpak-builder cache dir keyed on manifest hash (never trust cached artifacts without checksum re-verify).
8. **Update workflow** `.github/workflows/check-upstream.yml`: `schedule: cron '0 6 * * 1'` + `workflow_dispatch`; `permissions: contents: write, pull-requests: write`; runs `scripts/update-upstream.py` with `GITHUB_TOKEN`: fetch latest non-prerelease release; if version == `sources.yml` version → exit 0 (idempotent); else rewrite `sources.yml` (new version/URL/size/sha256 from API digests), commit on branch `bot/upstream-v<version>`, and open PR **only if none exists** for that branch (`gh pr list --head`); PR body: old/new version, release link, asset URLs, sizes, sha256s, release notes, and a diff of expected RPM layout assumptions. On API 403/rate-limit or missing RPM asset: print diagnostics, exit non-zero, no PR. Maintainer must independently verify checksums before merging; merge never triggers a release.
9. **Release workflow** `.github/workflows/release.yml`: `on: push: tags: ['v*+pkg*']`; `permissions: contents: write`; steps: checkout tag; assert `sources.yml` version == tag's upstream part; verify artifact checksum; build + run full test suite; `flatpak build-bundle`; assert the exported ref branch equals the tag's upstream version (manifest has no version key — branch is the only version carrier); generate SHA256SUMS; `gh release create` with bundle + SHA256SUMS. Matrix-ready for future `arm64`.
10. **Docs**:
    - `docs/architecture.md`: RPM layout findings, extraction strategy, agent-server/CLI findings (from task 6 probe), git decision, checksum/provenance model (GitHub digests are not independent → PR approval gate).
    - `docs/sandbox.md`: finish-args rationale, explicit host-exec tradeoff statement, Electron sandbox notes, portal usage.
    - `docs/development.md`: local build/test loop, manual desktop checklist.
    - `docs/troubleshooting.md`: Wayland/GPU issues, sandbox-denial diagnosis (`flatpak run --verbose`), host-exec notes.

## Out of scope (v1)

- Flathub submission (manifest follows Flathub conventions so it can be submitted later).
- aarch64 builds (matrix-ready, not built/tested).
- Building the app from source.
- Auto-merge of upstream bump PRs; any auto-release.

## Risks

- RPM layout drift → fail-loud extraction + PR-body layout diff.
- Upstream "Other" license may restrict binary redistribution → verify `LICENSE.md` before first public release; if prohibited, README must not ship binaries (fallback design is out of scope, flagged).
- Electron sandbox may need `--no-sandbox` on some hosts → only with evidence, documented.
- Version encoding via `default-branch` must be verified in the release job (assert bundle ref `io.github.sseifried.kilo-desktop/<version>` matches the tag; fail otherwise) — the manifest schema has no `version` key.
- CI cannot cover real desktop session → manual checklist is the acceptance path for portal/terminal/Wayland/host-exec behaviors.

## Validation

- `ci.yml` validate job: yamllint + shellcheck + py_compile; manifest checked against the flatpak-builder JSON schema (key set verified manually here: `id`, `branch`/`default-branch`, `runtime`, `runtime-version`, `sdk`, `command`, `finish-args`, `modules`; no `version` key).
- Smoke tests gate every PR; bundle install into temp `--user` remote proves installability without root.
- Release job self-check: tag/version/checksum consistency and exported ref branch == tag upstream version before publishing.

## Review notes (Code Skeptic pass, 2026-12-13)

Verified against primary sources and corrected:
1. **Manifest schema** (flatpak-builder `data/flatpak-manifest.schema.json`): no top-level `version` key; `app-id` deprecated in favor of `id`; URL sources require sha256; `type: shell`/`script` sources exist. Plan now uses `id` + `default-branch` for versioning.
2. **git build system** (git `Makefile`): Makefile-based with `NO_*` variables, not `--without-perl` configure flags; Rust mandatory from Git 3.0 → pin git < 3.0 + `NO_RUST=YesPlease`.
3. **Pinned sha256** `9fc469c8...e1582a` for the v1.0.2 x86_64 RPM matches the GitHub Releases API `digest` field fetched for `kilo-desktop-1.0.2-1.x86_64.rpm`; still requires fresh-download re-verification at implementation time (task 2).
4. Latest stable = v1.0.2 confirmed (`prerelease: false`); newer v1.0.3-preview is prerelease and excluded.
5. Remaining unverified assumptions (kept as explicit risks): electron-builder RPM internal layout, Chromium-sandbox behavior under Flatpak, agent-server internals, upstream LICENSE.md redistribution terms.