# Sandbox design and security tradeoffs

## Permissions granted (`finish-args`)

| Permission | Why |
|---|---|
| `--socket=wayland` | Primary display server target (Aurora/KDE Plasma, Wayland). |
| `--socket=fallback-x11` | X11 fallback for legacy tooling and some portals. |
| `--device=dri` | GPU access for hardware acceleration (Electron/Chromium rendering). |
| `--share=network` | Model APIs: cloud providers, localhost inference servers (Ollama, LM Studio, vLLM), LAN servers. |
| `--talk-name=org.freedesktop.Flatpak` | Enables `flatpak-spawn --host` for host command execution. **See below.** |
| `--filesystem=home` | Workspaces keep their real host paths, so host shell/git and the app see identical absolute paths. **See below.** |
| `--talk-name=org.freedesktop.secrets` | Keyring access so credentials survive restarts. |

Not granted: `--filesystem=host` (whole filesystem), `--device=all`,
session-bus talk beyond Flatpak, `--socket=session-bus`.

## Filesystem

`--filesystem=home` grants the user's whole home directory at its real path.
This is deliberate: host-executed shell and git commands run on the host, and
they can only open files under paths that exist there. Portal-granted
directories (`/run/user/<uid>/doc/<id>`) exist only inside the sandbox, so
with portal-only access the host shell silently falls back to the sandbox
shell for those windows and host-side git cannot see the workspace at all.

The xdg-desktop-portal file chooser still works and remains available for
granting access outside `$HOME`; with `--filesystem=home` it is no longer
required for the common case. Application configuration persists under
`~/.var/app/io.github.dafritz84.kilo-desktop/`.

**Narrowing:** `flatpak override` can only *add* permissions, so a baked-in
grant cannot be removed per-install. Users who want less than `$HOME` must
build a variant manifest with a narrower `--filesystem=` line (e.g. explicit
`~/src`, `~/work` entries) — copy the manifest, edit that line, build.

## Host command execution — the deliberate tradeoff

Kilo is an AI coding agent. Its core value proposition is running development
commands (builds, tests, git, package managers) in the user's real development
environment — including inside distrobox/toolbx containers, which live on the
host. Inside the Flatpak sandbox there is no toolchain, no user PATH, and no
access to host containers.

Therefore this package grants `--talk-name=org.freedesktop.Flatpak` by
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

### Host shell proxy (`/app/bin/kilo-host-shell`)

The integrated terminal and the agent shell default to the user's **host**
shell. The launcher exports `SHELL=/app/bin/kilo-host-shell`, a small proxy
installed next to the launcher that resolves the host user's login shell via
`flatpak-spawn --host getent passwd` and execs it through
`flatpak-spawn --host`.

- **Graceful degradation:** the proxy preflights with `flatpak-spawn --host
  true`, which fails both when the host bus is unreachable and when the
  sandbox cwd does not exist on the host (e.g. the portal doc dir). On any
  failure it execs the sandbox shell (`$KILO_SANDBOX_SHELL`, set by the
  launcher from the pre-export `$SHELL`, default `/bin/sh`), so the terminal
  keeps working.
- **Env forwarding caveat:** `flatpak-spawn --host` forwards the sandbox
  environment (PATH `/app/bin:/usr/bin`, `KILO_*` vars) to the host shell.
  Host shells therefore see a non-host PATH unless they reset it. This is a
  documented tradeoff: host exec is already an intentional capability.
- **No controlling terminal:** `flatpak-spawn --host` cannot give the host
  process a controlling terminal — the sandbox PTY's `/dev/pts` entries do not
  exist in the host namespace. Interactive host shells therefore run without
  job control (Ctrl-Z/fg/bg), and programs that open `/dev/tty` (sudo password
  prompts, rpm-ostree progress) fail; host login scripts (e.g. Bazzite's
  `profile.d` MOTD and image checks) may print cosmetic errors. Commands still
  run on the host normally. Use the opt-out below if you need a fully
  interactive shell.
- **Cancellation:** both proxies pass `--watch-bus`, so host children are
  killed when the app exits (plan smoke test: quit during a long command and
  the host process must be gone).
- **Opt-out:** `flatpak override --user --env=KILO_HOST_SHELL=0
  io.github.dafritz84.kilo-desktop` makes the proxy (and hence terminal and
  agent) use the sandbox shell. Removing the override restores host shell
  defaults. The opt-out is about interactive shells only; git routing is
  independent (below).

### Host git proxy (`/app/bin/git`)

Git operations are routed to the **host's** git through
`flatpak-spawn --host`, so hooks, credential helpers, the SSH agent, GPG
signing and worktrees behave exactly as on the host. Like the shell proxy it
preflights with `flatpak-spawn --host true` and falls back to the bundled git
(`/app/libexec/git`, built from a pinned tag+commit) when host execution is
unavailable or the working directory does not exist on the host (portal doc
dirs), so sandbox-only git keeps working. The bundled git also keeps working
for variant manifests built without the Flatpak talk name.

Tradeoff: with host git, in-sandbox credentials are irrelevant — git uses the
host's `~/.gitconfig`, `~/.ssh` and credential helpers. That is the point
(G4), but it means sandbox and host git state are no longer independent.

Agent propagation of `SHELL` is best-effort: the Kilo CLI may set its own
`SHELL` before spawning. If agent commands still run in the sandbox, set
`"shell": "/app/bin/kilo-host-shell"` in `kilo.jsonc` (see
docs/troubleshooting.md).

## Electron / Chromium sandbox

The launcher passes `--no-sandbox` (this is what Electron Flatpaks
conventionally do). Chromium's internal sandbox cannot start inside a
Flatpak: Flatpak's default seccomp policy blocks `unshare`/`clone` with
`CLONE_NEWUSER` ("Don't allow subnamespace setups"), so the zygote dies with
`FATAL: No usable sandbox!` (a SIGTRAP core dump). The setuid
`chrome-sandbox` helper is not an option in a user installation (nosuid
mounts), and Chromium aborts when the helper is present but misconfigured, so
`packaging/extract-rpm.sh` removes it from the extracted tree. Isolation is
still provided by the Flatpak bubblewrap sandbox; `--no-sandbox` only disables
Chromium's *nested* sandbox. CI smoke tests additionally retry once without
`--no-sandbox` when the runner restricts unprivileged user namespaces.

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
- The agent's *command tool* shell is not verifiable from public source (the
  bundled `kilo` CLI is closed); see docs/architecture.md "Agent server / CLI"
  for the audit and the `kilo.jsonc` workaround if it ever misbehaves.