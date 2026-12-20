#!/bin/sh
# Lay out the Kilo Desktop Flatpak /app tree from an extracted RPM.
#
# Usage: extract-rpm.sh <src-root> <dest-dir>
#
# The manifest unpacks the pinned RPM with bsdtar, so <src-root> is the
# build dir already containing the RPM payload (usr/..., opt/...). Upstream
# paths are not guaranteed stable
# across releases: this script probes known electron-builder layouts and
# fails loudly (with a directory dump) if none match, so layout drift is
# caught at build time instead of producing a broken app.
set -eu

if [ "$#" -ne 2 ]; then
    echo "usage: $0 <src-root> <dest-dir>" >&2
    exit 2
fi

SRC=$1
DEST=$2
SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)

# Locate the Electron app directory: first candidate that contains resources/.
# bsdtar keeps the /usr prefix, but probe both stripped and full layouts so
# the script also works with other unpackers.
APP_DIR=
for cand in "$SRC/lib/kilo-desktop" "$SRC/usr/lib/kilo-desktop" "$SRC/opt/Kilo" "$SRC/opt/kilo-desktop" "$SRC/lib/Kilo" "$SRC/opt/kilo" "$SRC/share/kilo-desktop" "$SRC/usr/share/kilo-desktop"; do
    if [ -d "$cand" ] && [ -d "$cand/resources" ]; then
        APP_DIR=$cand
        break
    fi
done
if [ -z "$APP_DIR" ]; then
    for d in "$SRC"/lib/* "$SRC"/opt/* "$SRC"/usr/lib/* "$SRC"/usr/share/* "$SRC"/share/*; do
        if [ -d "$d/resources" ]; then
            APP_DIR=$d
            break
        fi
    done
fi
if [ -z "$APP_DIR" ]; then
    echo "extract-rpm: FATAL: could not locate the Electron app directory (no directory containing resources/ found)." >&2
    echo "extract-rpm: extracted top-level tree follows:" >&2
    find "$SRC" -maxdepth 3 -type d | sort >&2
    exit 1
fi

# Locate the Electron executable. Prefer the name from the upstream desktop
# file's Exec= line; fall back to the largest ELF at the app dir root
# (excluding known helper binaries such as chrome_crashpad_handler).
EXE=
DESKTOP=$(find "$SRC/share/applications" "$SRC/usr/share/applications" -name '*.desktop' 2>/dev/null | head -n 1 || true)
if [ -n "$DESKTOP" ]; then
    EXEC_LINE=$(sed -n 's/^Exec=//p' "$DESKTOP" | head -n 1)
    EXEC_NAME=$(basename "${EXEC_LINE%% *}")
    case "$EXEC_NAME" in
        "" | *[!A-Za-z0-9._-]*) EXEC_NAME= ;;
    esac
fi
if [ -n "$EXEC_NAME" ] && [ -x "$APP_DIR/$EXEC_NAME" ] && file "$APP_DIR/$EXEC_NAME" 2>/dev/null | grep -q 'ELF'; then
    EXE=$APP_DIR/$EXEC_NAME
fi
if [ -z "$EXE" ]; then
    EXE=$(find "$APP_DIR" -maxdepth 1 -type f -executable 2>/dev/null | while read -r f; do
        file "$f" 2>/dev/null | grep -q 'ELF' || continue
        case "$(basename "$f")" in
            chrome_crashpad_handler | chrome-sandbox) continue ;;
        esac
        echo "$(stat -c %s "$f") $f"
    done | sort -rn | head -n 1 | cut -d ' ' -f 2-)
fi
if [ -z "$EXE" ]; then
    echo "extract-rpm: FATAL: no ELF executable found in $APP_DIR" >&2
    ls -la "$APP_DIR" >&2
    exit 1
fi

mkdir -p "$DEST/kilo" "$DEST/bin" "$DEST/share/icons/hicolor/512x512/apps"
cp -a "$APP_DIR/." "$DEST/kilo/"

# Electron's SUID sandbox helper can never be root:4755 inside a Flatpak
# (user install, nosuid mounts), and Chromium aborts when it is present but
# misconfigured. Flatpak's own bubblewrap sandbox provides the isolation, so
# drop the helper; Electron then runs without its internal SUID sandbox.
rm -f "$DEST/kilo/chrome-sandbox"

# Generate the launcher from the template, substituting the discovered path.
sed "s|__KILO_EXEC__|$DEST/kilo/$(basename "$EXE")|" \
    "$SCRIPT_DIR/wrappers/kilo-desktop.sh" > "$DEST/bin/kilo-desktop"
chmod +x "$DEST/bin/kilo-desktop"

install -m755 "$SCRIPT_DIR/wrappers/kilo-host-shell.sh" "$DEST/bin/kilo-host-shell"
# Host-git proxy (see wrappers/kilo-host-git.sh): /app/bin/git shadows both
# the bundled git (moved to /app/libexec/git by the git module) and any
# runtime git, routing git operations to the host's git.
install -m755 "$SCRIPT_DIR/wrappers/kilo-host-git.sh" "$DEST/bin/git"

# Install the upstream icon under our app ID (icon content is redistributed
# with the app at build time, never stored in this repository). electron-builder
# RPMs keep icons in share/icons/hicolor and/or share/pixmaps.
ICON=$(find "$SRC/share/icons" "$SRC/usr/share/icons" "$SRC/share/pixmaps" "$SRC/usr/share/pixmaps" -type f \( -name '*.png' -o -name '*.svg' \) 2>/dev/null | head -n 1 || true)
if [ -n "$ICON" ]; then
    ext=".${ICON##*.}"
    maxdim=0
    case "$ICON" in
        *.svg) size_dir=scalable ;;
        *)
            dims=$(file "$ICON" | sed -n 's/.*[Ii]mage data, \([0-9]\+\) x \([0-9]\+\).*/\1x\2/p')
            size_dir=${dims:-512x512}
            maxdim=${dims%%x*}
            ;;
    esac
    # Flatpak export rejects icons larger than 512x512; downscale oversized
    # bitmaps instead of installing them.
    if [ "$maxdim" -gt 512 ] && [ -f "$SCRIPT_DIR/png-downscale.py" ]; then
        if python3 "$SCRIPT_DIR/png-downscale.py" "$ICON" "$DEST.tmp-icon-512.png" 512; then
            install -Dm644 "$DEST.tmp-icon-512.png" "$DEST/share/icons/hicolor/512x512/apps/io.github.dafritz84.kilo-desktop.png"
            rm -f "$DEST.tmp-icon-512.png"
        else
            echo "extract-rpm: WARNING: icon downscale failed; installing original (export may reject it)" >&2
            install -Dm644 "$ICON" "$DEST/share/icons/hicolor/$size_dir/apps/io.github.dafritz84.kilo-desktop${ext}"
        fi
    else
        install -Dm644 "$ICON" "$DEST/share/icons/hicolor/$size_dir/apps/io.github.dafritz84.kilo-desktop${ext}"
    fi
else
    echo "extract-rpm: WARNING: no icon found in RPM; desktop entry will use a fallback icon" >&2
fi

echo "extract-rpm: installed app from $APP_DIR (executable: $(basename "$EXE"))"