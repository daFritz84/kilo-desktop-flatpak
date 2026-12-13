#!/bin/sh
# Launcher for Kilo Desktop (unofficial Flatpak).
# The __KILO_EXEC__ token is substituted by packaging/extract-rpm.sh at build
# time with the discovered path of the upstream Electron executable.
set -eu
export ELECTRON_OZONE_PLATFORM_HINT="${ELECTRON_OZONE_PLATFORM_HINT:-auto}"
# Chromium's internal sandbox cannot start inside a Flatpak: flatpak's default
# seccomp policy blocks unshare/clone(CLONE_NEWUSER) ("Don't allow
# subnamespace setups"), so the zygote dies with FATAL "No usable sandbox!"
# (SIGTRAP core dump). The setuid chrome-sandbox helper is not an option in a
# user installation. The Flatpak sandbox itself still provides the isolation;
# --no-sandbox is what Electron Flatpaks conventionally do.
exec __KILO_EXEC__ --no-sandbox "$@"