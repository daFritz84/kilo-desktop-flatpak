#!/bin/sh
# Integration tests runnable in CI (no real desktop session required).
# Desktop-only behaviors (portal file chooser, integrated terminal, Wayland
# specifics, host execution UX) are covered by the manual checklist in
# docs/development.md.
# Usage: integration-test.sh <app-id> <version>
set -eu

APP_ID=${1:?usage: integration-test.sh <app-id> <version>}

fail() {
    echo "integration: FAIL: $*" >&2
    exit 1
}

run_in() {
    flatpak run --command=sh "$APP_ID" -c "$1"
}

echo "integration: git proxy works (host git, or bundled fallback when the host bus is unreachable)"
run_in 'git --version' | grep -q 'git version' || fail "git proxy not functional"

echo "integration: bundled fallback git is intact at /app/libexec/git"
run_in '/app/libexec/git --version' | grep -q 'git version' || fail "bundled fallback git not functional"

echo "integration: network access inside the sandbox"
run_in 'getent hosts github.com >/dev/null' || fail "no DNS/network inside sandbox"

echo "integration: config directory is writable and persists"
# Single quotes are intentional: $HOME must expand inside the sandbox, not here.
# shellcheck disable=SC2016
run_in 'mkdir -p "$HOME/.config/kilo-flatpak-probe" && echo ok > "$HOME/.config/kilo-flatpak-probe/marker"' \
    || fail "config dir not writable"
# shellcheck disable=SC2016
if run_in 'test -f "$HOME/.config/kilo-flatpak-probe/marker"'; then
    :
elif [ -f "$HOME/.var/app/$APP_ID/.config/kilo-flatpak-probe/marker" ]; then
    fail "config did not persist across runs"
else
    echo "integration: SKIP: sandbox home is not backed by the persist dir in this environment"
fi

echo "integration: host-shell proxy falls back to sandbox shell when opted out"
run_in 'KILO_HOST_SHELL=0 /app/bin/kilo-host-shell -c "echo sandbox-fallback-ok"' \
    | grep -q sandbox-fallback-ok || fail "KILO_HOST_SHELL=0 fallback broken"

# Soft probe: only meaningful where a host bus is reachable; never fails CI.
echo "integration: host-shell proxy host probe (warn-only)"
if run_in '/app/bin/kilo-host-shell -c "echo host-ok"' | grep -q host-ok; then
    echo "integration: host shell reachable via proxy"
else
    echo "integration: WARNING: host-shell probe did not echo host-ok (no host bus?)"
fi

echo "integration: PASS"