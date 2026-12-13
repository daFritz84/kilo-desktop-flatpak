#!/bin/sh
# Run the test suites against a built bundle.
# Usage: test.sh [smoke|integration|all]   (default: all)
# Expects scripts/build.sh to have been run (dist/*.flatpak present).
set -eu
cd "$(dirname -- "$0")/.."

APP_ID=io.github.dafritz84.kilo-desktop
VERSION=$(sed -n 's/^  version: "\([0-9][0-9.]*\)"$/\1/p' packaging/sources.yml | head -n 1)
BUNDLE="dist/kilo-desktop-${VERSION}-x86_64.flatpak"
SUITE=${1:-all}

if [ ! -f "$BUNDLE" ]; then
    echo "test: $BUNDLE not found; run scripts/build.sh first" >&2
    exit 1
fi

# Install the bundle into an isolated per-run user remote.
REMOTE="kilo-test-$$"
flatpak --user remote-add --if-not-exists --no-gpg-verify "$REMOTE" "$PWD/repo"

# A checkout left over in .removed/ (e.g. by an interrupted uninstall) makes
# the next uninstall of the same ref fail: flatpak's rename retry only
# handles G_IO_ERROR_EXISTS, so a non-empty target aborts with ENOTEMPTY.
purge_stale_removed() {
    rm -rf "${XDG_DATA_HOME:-$HOME/.local/share}/flatpak/.removed/${APP_ID}-"* 2>/dev/null || true
}

cleanup() {
    purge_stale_removed
    flatpak --user uninstall -y "$APP_ID" >/dev/null 2>&1 \
        || echo "test: WARNING: cleanup uninstall failed for $APP_ID" >&2
    flatpak --user remote-delete "$REMOTE" >/dev/null 2>&1 || true
}
trap cleanup EXIT

# Start from a clean slate (CI and repeated local runs).
purge_stale_removed
flatpak --user uninstall -y "$APP_ID" >/dev/null 2>&1 || true
flatpak --user install -y "$REMOTE" "$APP_ID"

case "$SUITE" in
    smoke)
        tests/smoke/smoke-test.sh "$APP_ID" "$VERSION"
        ;;
    integration)
        tests/integration/integration-test.sh "$APP_ID" "$VERSION"
        ;;
    all)
        tests/smoke/smoke-test.sh "$APP_ID" "$VERSION"
        tests/integration/integration-test.sh "$APP_ID" "$VERSION"
        ;;
    *)
        echo "usage: $0 [smoke|integration|all]" >&2
        exit 2
        ;;
esac