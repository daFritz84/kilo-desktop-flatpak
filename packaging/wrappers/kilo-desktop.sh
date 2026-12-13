#!/bin/sh
# Launcher for Kilo Desktop (unofficial Flatpak).
# The __KILO_EXEC__ token is substituted by packaging/extract-rpm.sh at build
# time with the discovered path of the upstream Electron executable.
set -eu
export ELECTRON_OZONE_PLATFORM_HINT="${ELECTRON_OZONE_PLATFORM_HINT:-auto}"
exec __KILO_EXEC__ "$@"