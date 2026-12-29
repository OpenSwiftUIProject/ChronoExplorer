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

if [[ -z "${CHRONOARCHIVEKIT_OPENSWIFTUI_PATH:-}" && -f ../OpenSwiftUI/Package.swift && -f ../DarwinPrivateFrameworks/Package.swift ]]; then
    export CHRONOARCHIVEKIT_OPENSWIFTUI_PATH="$(cd ../OpenSwiftUI && pwd)"
fi

BUILD=(swift build -c "$CONFIG")
if [[ -n "${SWIFT_BUILD_SYSTEM:-}" ]]; then
    BUILD+=(--build-system "$SWIFT_BUILD_SYSTEM")
fi
"${BUILD[@]}" --product ChronoExplorer
"${BUILD[@]}" --product ChronoExplorerReader
BIN_DIR="$("${BUILD[@]}" --show-bin-path)"

mkdir -p "$ROOT_DIR/build"
STAGING="$(mktemp -d "$ROOT_DIR/build/.package.XXXXXX")"
trap 'rm -rf "$STAGING"' EXIT
APP_DIR="$STAGING/ChronoExplorer.app"
CONTENTS="$APP_DIR/Contents"
READER="$STAGING/ChronoExplorer Reader.app"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources" "$READER/Contents/MacOS"

cp App/Resources/Info.plist "$CONTENTS/Info.plist"
cp "$BIN_DIR/ChronoExplorer" "$CONTENTS/MacOS/"
cp Reader/Resources/Info.plist "$READER/Contents/Info.plist"
cp "$BIN_DIR/ChronoExplorerReader" "$READER/Contents/MacOS/"
mkdir -p "$READER/Contents/Resources"
swift Scripts/reader-icon.swift "$STAGING/Reader.iconset"
iconutil --convert icns "$STAGING/Reader.iconset" --output "$READER/Contents/Resources/Reader.icns"
find "$BIN_DIR" -maxdepth 1 -name "*.bundle" -exec cp -R {} "$CONTENTS/Resources/" \;

# A nested reader is attributed to the outer app by macOS. Sign a separate
# sibling and bind it to this host, even when using ad hoc development builds.
SIGNING_ID="${CODE_SIGN_IDENTITY:--}"
codesign --force --sign "$SIGNING_ID" "$APP_DIR"
HOST_REQUIREMENT="$(codesign -dr - "$APP_DIR" 2>&1 | sed -n 's/^.*designated => //p')"
[[ -n "$HOST_REQUIREMENT" ]]
plutil -insert ChronoExplorerHostRequirement -string "$HOST_REQUIREMENT" "$READER/Contents/Info.plist"
codesign --force --options runtime --sign "$SIGNING_ID" "$READER"
codesign --verify --deep --strict -R "=$HOST_REQUIREMENT" "$APP_DIR"
codesign --verify --deep --strict "$READER"

# Publish complete bundles without truncating running executables.
for BUNDLE in "$READER" "$APP_DIR"; do
    DEST="$ROOT_DIR/build/${BUNDLE##*/}"
    if [[ -d "$DEST" && ! -L "$DEST" ]]; then
        swift -e '
            import Darwin
            if renamex_np(CommandLine.arguments[1], CommandLine.arguments[2], UInt32(RENAME_SWAP)) != 0 {
                perror("Cannot replace app")
                exit(1)
            }
        ' "$BUNDLE" "$DEST"
    else
        [[ ! -e "$DEST" && ! -L "$DEST" ]]
        mv "$BUNDLE" "$DEST"
    fi
    echo "Packaged macOS app at $DEST"
done
