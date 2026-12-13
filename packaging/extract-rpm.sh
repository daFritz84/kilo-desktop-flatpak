#!/bin/sh
# Extract the Kilo Desktop RPM into the Flatpak /app layout.
#
# Usage: extract-rpm.sh <rpm-file> <dest-dir>
#
# The upstream RPM is electron-builder output; its internal paths are not
# guaranteed stable across releases. This script probes known layouts and
# fails loudly (with a directory dump) if none match, so layout drift is
# caught at build time instead of producing a broken app.
set -eu

if [ "$#" -ne 2 ]; then
    echo "usage: $0 <rpm-file> <dest-dir>" >&2
    exit 2
fi

RPM=$1
DEST=$2
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

for tool in rpm2cpio cpio; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "extract-rpm: required tool not found: $tool" >&2
        exit 1
    }
done

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

rpm2cpio "$RPM" | (cd "$WORK" && cpio -idqm --quiet)

# Locate the Electron app directory: first candidate that contains resources/.
APP_DIR=
for cand in opt/Kilo opt/kilo-desktop usr/lib/kilo-desktop usr/share/kilo-desktop; do
    if [ -d "$WORK/$cand" ] && [ -d "$WORK/$cand/resources" ]; then
        APP_DIR=$WORK/$cand
        break
    fi
done
if [ -z "$APP_DIR" ]; then
    for d in "$WORK"/opt/* "$WORK"/usr/lib/* "$WORK"/usr/share/*; do
        if [ -d "$d/resources" ]; then
            APP_DIR=$d
            break
        fi
    done
fi
if [ -z "$APP_DIR" ]; then
    echo "extract-rpm: FATAL: could not locate the Electron app directory (no directory containing resources/ found)." >&2
    echo "extract-rpm: extracted top-level tree follows:" >&2
    find "$WORK" -maxdepth 3 -type d | sort >&2
    exit 1
fi

# Locate the Electron executable: an ELF file at the app dir root.
EXE=
for f in "$APP_DIR"/*; do
    if [ -f "$f" ] && [ -x "$f" ] && file "$f" 2>/dev/null | grep -q 'ELF'; then
        EXE=$f
        break
    fi
done
if [ -z "$EXE" ]; then
    echo "extract-rpm: FATAL: no ELF executable found in $APP_DIR" >&2
    ls -la "$APP_DIR" >&2
    exit 1
fi

mkdir -p "$DEST/kilo" "$DEST/bin" "$DEST/share/icons/hicolor/512x512/apps"
cp -a "$APP_DIR/." "$DEST/kilo/"

# Generate the launcher from the template, substituting the discovered path.
sed "s|__KILO_EXEC__|$DEST/kilo/$(basename "$EXE")|" \
    "$SCRIPT_DIR/wrappers/kilo-desktop.sh" > "$DEST/bin/kilo-desktop"
chmod +x "$DEST/bin/kilo-desktop"

# Install the upstream icon under our app ID (icon content is redistributed
# with the app at build time, never stored in this repository).
ICON=$(find "$WORK/usr/share/icons" -type f \( -name '*.png' -o -name '*.svg' \) 2>/dev/null | head -n 1 || true)
if [ -n "$ICON" ]; then
    ext=".${ICON##*.}"
    install -m644 "$ICON" "$DEST/share/icons/hicolor/512x512/apps/io.github.dafritz84.kilo-desktop${ext}"
else
    echo "extract-rpm: WARNING: no icon found in RPM; desktop entry will use a fallback icon" >&2
fi

echo "extract-rpm: installed app from $APP_DIR (executable: $(basename "$EXE"))"