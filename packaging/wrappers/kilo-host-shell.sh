#!/bin/sh
# Host-shell proxy: execs the user's host shell via flatpak-spawn --host;
# falls back to the sandbox shell ($KILO_SANDBOX_SHELL, default /bin/sh) when
# host exec is unavailable. Opt out with KILO_HOST_SHELL=0.
set -eu

SANDBOX_SHELL=${KILO_SANDBOX_SHELL:-/bin/sh}

if [ "${KILO_HOST_SHELL:-1}" = "0" ]; then
    exec "$SANDBOX_SHELL" "$@"
fi

if ! flatpak-spawn --host true >/dev/null 2>&1; then
    exec "$SANDBOX_SHELL" "$@"
fi

HOST_SHELL=$(flatpak-spawn --host getent passwd "${USER:-$(id -un)}" 2>/dev/null | cut -d: -f7) || HOST_SHELL=
case "$HOST_SHELL" in
    /*) ;;
    *) HOST_SHELL=/bin/sh ;;
esac

# --watch-bus kills the host shell (and anything it leaves running) when the
# app exits, mirroring the cancellation contract in the plan's smoke tests.
SHELL="$HOST_SHELL" exec flatpak-spawn --host --watch-bus "$HOST_SHELL" "$@"
