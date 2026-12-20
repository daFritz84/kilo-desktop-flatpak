# Development

## Local build loop

Requirements: `flatpak`, `flatpak-builder`, `rpm2cpio`, `cpio`, plus
`desktop-file-validate`, `xmllint`, `shellcheck`, `yamllint`, `xvfb` for
tests. On Fedora/Aurora: `sudo dnf install flatpak flatpak-builder rpm2cpio
cpio desktop-file-validate libxml2 ShellCheck xvfb-run python3-pip` (skip
what your distro packages elsewhere).

```sh
scripts/build.sh        # -> build/, repo/, dist/kilo-desktop-<ver>-x86_64.flatpak
scripts/test.sh smoke   # install into a throwaway remote + smoke tests
scripts/test.sh all     # smoke + CI-runnable integration tests
```

The build downloads the pinned RPM (checksum-verified by flatpak-builder) and
the git source tarball; first build is slow, subsequent builds reuse
`~/.cache/flatpak`.

Iterating on the manifest:

```sh
flatpak-builder build packaging/io.github.dafritz84.kilo-desktop.yml \
  --install-deps-from=flathub --user --force-clean
```

## Releasing

1. Merge the upstream-bump PR (after independently verifying the SHA-256).
2. Tag: `git tag v<upstream>+pkg<N> && git push origin v<upstream>+pkg<N>`
   (e.g. `v1.0.3+pkg.1`). The release workflow verifies tag == sources.yml,
   builds, tests, and publishes the bundle + SHA256SUMS.

## Updating the git bundle

Bump `bundled.git` in `packaging/sources.yml` and the `tag`/`commit` in the
manifest's git module together (keep them < 3.0 unless you add Rust support;
see docs/architecture.md).

## Manual desktop test checklist

CI cannot cover a real desktop session. Before releasing a version, run these
on Aurora/Silverblue + KDE Plasma (Wayland):

- [ ] App launches from the application menu; icon appears.
- [ ] Window renders correctly on Wayland (no blur/scaling artifacts);
      `flatpak run` logs show no fatal errors.
- [ ] X11 fallback: `flatpak run --socket=fallback-x11` style session or
      forced X11 still works.
- [ ] Open a project folder via the file chooser (portal); files list, edit,
      and save work.
- [ ] Git operations inside Kilo (status/diff/commit) work using the bundled
      git.
- [ ] Terminal panel executes commands; with host exec enabled, commands run
      in the host environment (test with `echo $PATH`, `uname -a`).
- [ ] Terminal panel opens the **host** shell by default: `echo $SHELL` shows
      `/app/bin/kilo-host-shell` and `ps -p $$` resolves to the host shell.
- [ ] Agent runs host commands (discriminator: `ls /run/flatpak` — the path
      exists only in the sandbox; if the agent sees it, it is still sandboxed.
      If so, set `"shell": "/app/bin/kilo-host-shell"` in `kilo.jsonc`).
- [ ] Opt-out restores the sandbox shell:
      `flatpak override --user --env=KILO_HOST_SHELL=0 io.github.dafritz84.kilo-desktop`,
      relaunch, terminal uses the sandbox shell; remove the override to undo.
- [ ] Distrobox/toolbx: commands intended for a container reach it.
- [ ] Agent server: start a session, run a tool call, shut down; no orphan
      processes after exit (`flatpak ps`).
- [ ] Local inference: connect to an OpenAI-compatible server on localhost
      and on a LAN machine.
- [ ] Config persists across restarts (settings, recent projects).
- [ ] App exits cleanly; no leftover processes.

Record findings in docs/architecture.md (especially agent-server/CLI
internals discovered in `/app/kilo/resources/`).