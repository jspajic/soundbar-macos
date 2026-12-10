#!/bin/zsh
# Builds a Release version of SoundBar and installs it to /Applications,
# replacing (and relaunching) any running copy. No Xcode window needed.
#
#     ./scripts/install.sh
#
# Run it again whenever you've pulled or changed the code.
set -euo pipefail

cd "$(dirname "$0")/.."              # repo root, wherever we're called from
BUILD_DIR="build"                    # git-ignored
APP_NAME="SoundBar.app"
DEST="/Applications/$APP_NAME"

echo "▸ Building Release…"
# -quiet: only warnings and errors. The full log is kept in case it fails.
if ! xcodebuild -project SoundBar.xcodeproj -scheme SoundBar -configuration Release \
        -derivedDataPath "$BUILD_DIR" -quiet build > "$BUILD_DIR.log" 2>&1; then
    echo "✘ Build failed — last lines of $BUILD_DIR.log:"
    tail -20 "$BUILD_DIR.log"
    exit 1
fi
BUILT="$BUILD_DIR/Build/Products/Release/$APP_NAME"

# Quit the running copy politely (so it closes the Bluetooth channel), then
# make sure it's gone before we replace the files.
if pgrep -xq SoundBar; then
    echo "▸ Quitting running SoundBar…"
    osascript -e 'quit app "SoundBar"' 2>/dev/null || true
    for _ in {1..20}; do pgrep -xq SoundBar || break; sleep 0.25; done
    pkill -x SoundBar 2>/dev/null || true
fi

echo "▸ Installing to $DEST…"
rm -rf "$DEST"
ditto "$BUILT" "$DEST"               # ditto keeps the code signature intact

echo "▸ Launching…"
open "$DEST"
echo "✔ SoundBar installed. Tick “Open at login” in its popover to start it automatically."
