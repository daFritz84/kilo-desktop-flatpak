# Troubleshooting

## Diagnosing sandbox problems

Always reproduce with verbose logging first:

```sh
flatpak run --verbose io.github.dafritz84.kilo-desktop
```

For portal/GPU issues, check the session bus and portal service:

```sh
busctl --user list | grep -i portal
journalctl --user -u xdg-desktop-portal -b --no-pager | tail -50
```

## App does not start / crashes immediately

- **Chromium sandbox errors** (`No usable sandbox!`, setuid helper failures):
  the shipped launcher always passes `--no-sandbox` (Chromium's nested
  sandbox cannot start inside a Flatpak; rationale in docs/sandbox.md) and
  `extract-rpm.sh` removes the `chrome-sandbox` helper, so these errors
  indicate a custom build or a stale bundle.
- **GPU/rendering glitches**: try `flatpak run --disable-version-check`? No —
  first try forcing software rendering by unsetting the GL extension:
  `flatpak run --env=__EGL_VENDOR_LIBRARY_FILENAMES= io.github.dafritz84.kilo-desktop`
  or check `glxinfo`/`vulkaninfo` on the host.
- **Blank window on Wayland**: verify `ELECTRON_OZONE_PLATFORM_HINT` handling;
  the wrapper sets `auto`. Try `ELECTRON_OZONE_PLATFORM_HINT=x11` to confirm
  the X11 path works.

## "Permission denied" opening project folders

The app is granted `--filesystem=home`, so anything under your home
directory opens directly by path. The xdg-desktop-portal file chooser is
only needed for locations outside `$HOME`; if it never appears,
`xdg-desktop-portal` (and `xdg-desktop-portal-kde` on Plasma) is missing or
crashed — install/restart it. Files opened via the chooser are granted for
the session only; reopening the folder after a restart re-prompts. Note
that portal-granted dirs do not exist on the host, so the host shell/git
proxies fall back to sandbox mode for them.

## Git operations use the wrong git / credentials missing

`/app/bin/git` is a proxy: the **host's** git when the host bus and the
current directory are reachable on the host, otherwise the bundled git
(`/app/libexec/git`). Hooks, credential helpers, the SSH agent and GPG
signing come from the host when the proxy succeeds — that is the point.
Diagnose with:

```sh
flatpak run --command=sh io.github.dafritz84.kilo-desktop \
  -c 'git --version; /app/libexec/git --version'
```

Both must print a version. To tell which git served a command, compare
`git --exec-path` against the host's `git --exec-path`. If the bundled git
is missing, the build's git module was altered — see docs/architecture.md.

## Terminal / host commands not working

Host execution requires the `--talk-name=org.freedesktop.Flatpak` permission
(baked in by default). If you built a custom variant without it, or the app
reports it cannot spawn host processes, verify:

```sh
flatpak info --show-permissions io.github.dafritz84.kilo-desktop
flatpak run io.github.dafritz84.kilo-desktop --command=sh -c 'flatpak-spawn --host echo ok'
```

If `flatpak-spawn --host echo ok` fails from a plain shell too, the problem
is the host Flatpak installation, not this package.

The terminal and agent shell default to the host via the
`/app/bin/kilo-host-shell` proxy. Diagnose the proxy directly:

```sh
flatpak run --command=sh io.github.dafritz84.kilo-desktop \
  -c '/app/bin/kilo-host-shell -c "echo ok"'
```

- This must print `ok`. Both the host path and the sandbox fallback print
  `ok`; to tell them apart, run something host-specific, e.g.
  `-c '/app/bin/kilo-host-shell -c "hostname"'` and compare with the host's
  `hostname` (`ls /run/flatpak` exists only inside the sandbox).
- If the proxy is missing or not executable, the command errors instead.
- `KILO_HOST_SHELL=0` forces the sandbox shell (set via
  `flatpak override --user --env=KILO_HOST_SHELL=0 ...`); unset the override
  to get host shell defaults back.
- If the **agent** still runs commands in the sandbox even though the terminal
  works, the Kilo CLI is not honoring `SHELL`. Set `"shell":
  "/app/bin/kilo-host-shell"` in `kilo.jsonc` (the app config) to route agent
  commands through the proxy explicitly.

### Expected terminal noise: no controlling terminal

Opening the terminal may print errors such as:

```
bash: cannot set terminal process group (-1): Inappropriate ioctl for device
bash: no job control in this shell
tty: no such device or address
Error: invalid argument "-" for "-w, --width" flag: ...
rpm-ostree: Failed to open /dev/tty: ...
```

These are expected and cosmetic. `flatpak-spawn --host` cannot provide a host
side controlling terminal (the sandbox PTY is not in the host's `/dev/pts`
namespace), so the host shell runs without job control. Consequences:

- Ctrl-Z / `fg` / `bg` do not work in the terminal.
- Programs that open `/dev/tty` fail — notably **sudo cannot prompt for its
  password** inside the terminal. Run sudo from a normal terminal, or use the
  `KILO_HOST_SHELL=0` opt-out above.
- Host login scripts (e.g. Bazzite's MOTD via `glow` and the image check via
  `rpm-ostree`) print errors for the same reason; they are harmless.

Commands themselves run on the host normally. If you need a fully interactive
shell, set the `KILO_HOST_SHELL=0` override (sandbox shell; no host tooling).

## Local inference servers unreachable

`--share=network` is granted, so localhost and LAN services should work. If a
service binds only to `127.0.0.1` on the host and the app cannot reach it,
check for host firewalls (`firewall-cmd --list-all`) blocking the sandbox's
network path; Fedora zones often need nothing extra for loopback.

## Build failures

- **Checksum mismatch**: the pinned artifact changed upstream. Do not update
  the pin by hand from the API alone — follow the update-PR process in
  docs/architecture.md.
- **`extract-rpm: FATAL: could not locate the Electron app directory`**:
  upstream changed the RPM layout. Inspect the dump printed by the build,
  extend the probe list in `packaging/extract-rpm.sh`, and note the change in
  the next update PR.
- **git build fails after a version bump**: Git >= 3.0 requires Rust; see
  docs/architecture.md "Bundled git".

## Reporting issues upstream

Packaging bugs: this repository. Kilo Desktop application bugs:
https://github.com/Kilo-Org/kilo-desktop/issues (this project is unofficial
and cannot fix application behavior).