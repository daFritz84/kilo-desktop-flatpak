#!/bin/sh
# Host-git proxy installed as /app/bin/git: runs the host's git via
# flatpak-spawn --host so hooks, credential helpers, the SSH agent and GPG
# signing behave exactly as on the host.
#
# Falls back to the bundled git (/app/libexec/git) when host execution is
# unavailable (no host bus, variant manifest without the Flatpak talk name)
# or when the working directory does not exist on the host (e.g. portal doc
# dirs), so sandbox-only git keeps working.
set -eu

BUNDLED_GIT=/app/libexec/git

# Preflight fails both when the host bus is unreachable and when the sandbox
# cwd does not exist on the host; either way the bundled git is the working
# choice for this invocation.
if ! flatpak-spawn --host true >/dev/null 2>&1; then
    exec "$BUNDLED_GIT" "$@"
fi

# --watch-bus kills the host git when the app exits, mirroring the
# terminal/agent cancellation contract.
exec flatpak-spawn --host --watch-bus git "$@"