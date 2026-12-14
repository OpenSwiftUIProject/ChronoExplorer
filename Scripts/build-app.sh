#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${1:-debug}"

cd "$ROOT_DIR"

export OPENSWIFTUI_USE_LOCAL_DEPS="${OPENSWIFTUI_USE_LOCAL_DEPS:-1}"
export OPENRENDERBOX_USE_LOCAL_DEPS="${OPENRENDERBOX_USE_LOCAL_DEPS:-1}"
export OPENATTRIBUTEGRAPH_USE_LOCAL_DEPS="${OPENATTRIBUTEGRAPH_USE_LOCAL_DEPS:-1}"
export OPENSWIFTUI_OPENATTRIBUTESHIMS_ATTRIBUTEGRAPH="${OPENSWIFTUI_OPENATTRIBUTESHIMS_ATTRIBUTEGRAPH:-1}"
export OPENSWIFTUI_SYMBOL_LOCATOR="${OPENSWIFTUI_SYMBOL_LOCATOR:-0}"

swift build -c "$CONFIG" --product ChronoExplorer
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

APP_DIR="$ROOT_DIR/build/ChronoExplorer.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$ROOT_DIR/App/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"
cp "$BIN_DIR/ChronoExplorer" "$MACOS_DIR/ChronoExplorer"

# Copy any SwiftPM resource bundles produced alongside the executable
find "$BIN_DIR" -maxdepth 1 -name "*.bundle" -exec cp -R {} "$RESOURCES_DIR/" \;

codesign --force --sign - "$APP_DIR" >/dev/null 2>&1 || true

echo "Packaged macOS app at: $APP_DIR"
