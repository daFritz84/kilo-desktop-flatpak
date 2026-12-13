#!/bin/sh
# Build the Kilo Desktop Flatpak and export a bundle.
# Outputs: build/ (working dir), repo/ (ostree repo), dist/<bundle>.flatpak
set -eu
cd "$(dirname -- "$0")/.."

APP_ID=io.github.dafritz84.kilo-desktop
MANIFEST="packaging/${APP_ID}.yml"
VERSION=$(sed -n 's/^  version: "\([0-9][0-9.]*\)"$/\1/p' packaging/sources.yml | head -n 1)
if [ -z "$VERSION" ]; then
    echo "build: could not read upstream version from packaging/sources.yml" >&2
    exit 1
fi

# User remote: works without the system bus (needed inside distrobox/toolbox).
flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo

mkdir -p .cache dist
flatpak-builder build "$MANIFEST" \
    --install-deps-from=flathub \
    --force-clean \
    --repo=repo \
    --user \
    --disable-rofiles-fuse

flatpak build-bundle repo "dist/kilo-desktop-${VERSION}-x86_64.flatpak" \
    "$APP_ID" "$VERSION"

echo "build: exported dist/kilo-desktop-${VERSION}-x86_64.flatpak"