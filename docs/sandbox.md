# Sandbox design and security tradeoffs

## Permissions granted (`finish-args`)

| Permission | Why |
|---|---|
| `--socket=wayland` | Primary display server target (Aurora/KDE Plasma, Wayland). |
| `--socket=fallback-x11` | X11 fallback for legacy tooling and some portals. |
| `--device=dri` | GPU access for hardware acceleration (Electron/Chromium rendering). |
| `--share=network` | Model APIs: cloud providers, localhost inference servers (Ollama, LM Studio, vLLM), LAN servers. |
| `--talk=name=org.freedesktop.Flatpak` | Enables `flatpak-spawn --host` for host command execution. **See below.** |

Not granted: `--filesystem=host`, `--filesystem=home`, `--device=all`,
session-bus talk beyond Flatpak, `--socket=session-bus`.

## Filesystem

Project directories are opened through the xdg-desktop-portal file chooser
(`org.freedesktop.portal.OpenURI`/`OpenFolder`), which grants per-directory
access for the session. Application configuration persists automatically under
`~/.var/app/io.github.dafritz84.kilo-desktop/`. No blanket filesystem access
is granted.

Consequence: files Kilo edits must be reachable — either via the portal
chooser or via host-executed commands (below). This is the intended model for
a coding agent.

## Host command execution — the deliberate tradeoff

Kilo is an AI coding agent. Its core value proposition is running development
commands (builds, tests, git, package managers) in the user's real development
environment — including inside distrobox/toolbx containers, which live on the
host. Inside the Flatpak sandbox there is no toolchain, no user PATH, and no
access to host containers.

Therefore this package grants `--talk=name=org.freedesktop.Flatpak` by
default, which permits the app to invoke `flatpak-spawn --host` and run
arbitrary commands as the user on the host.

**Security implications (read this):**

- Anything the app can run via host exec can do anything you can do: read
  `~/.ssh`, modify dotfiles, install packages, touch the immutable base only
  via ostree (layering still requires your password for rpm-ostree).
- The Flatpak sandbox does not protect you from the app's host-exec
  capability; it only constrains what happens *without* it.
- A malicious or compromised update could exploit this exactly like a
  malicious local script you chose to run.

**Mitigations and user choice:**

- `flatpak override` can only *add* permissions, not remove baked-in ones, so
  this cannot be toggled per-install. Users who do not want host execution at
  all must build a variant manifest without the `--talk` line (copy
  `packaging/io.github.dafritz84.kilo-desktop.yml`, delete that line, build).
- The app's own behavior regarding when to use host exec is upstream's; this
  package only grants the capability.

This was an explicit product decision (enabled by default), documented here
per the project requirements.

## Electron / Chromium sandbox

Electron's Chromium sandbox is left **enabled** (no `--no-sandbox`). Inside
Flatpak, Chromium falls back to its user-namespace sandbox; Flatpak's
bubblewrap allows nested user namespaces on Fedora Atomic/Aurora/Bluefin
(unprivileged userns is enabled there). If a smoke test ever proves the
Chromium sandbox cannot start on a target distro, the fallback would be
`--no-sandbox` in the wrapper — which must be justified here with evidence
before being added. It is not added today.

GPU: `--device=dri` plus the runtime's GL extension; Electron uses
`ELECTRON_OZONE_PLATFORM_HINT=auto` (set by the wrapper) for Wayland-native
GPU compositing.

## Network

`--share=network` is required for model APIs. Localhost services
(Ollama/LM Studio on 127.0.0.1) work because the sandbox shares the network
namespace; LAN services work normally. No port forwarding is needed.

## Known gaps

- Audio (`--socket=pulseaudio`) is not granted; add only if a feature needs it.
- Notifications use the portal; no extra permission needed.
- Host exec inside distrobox/toolbx containers depends on the host having
  those containers configured; the sandbox neither provides nor blocks them.