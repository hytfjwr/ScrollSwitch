#!/usr/bin/env bash
# Assemble and sign build/<config>/ScrollSwitch.app.
# Usage: scripts/build-app.sh [debug|release]
# Env:   ARCHS="arm64"  (space separated, e.g. "arm64 x86_64")
#        SIGN_IDENTITY="-"  (ad-hoc by default)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

CONFIG="${1:-release}"
case "$CONFIG" in
    debug | release) ;;
    *) echo "usage: $0 [debug|release]" >&2; exit 2 ;;
esac
ARCHS="${ARCHS:-arm64}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

build_args=(-c "$CONFIG" --product ScrollSwitch)
for arch in $ARCHS; do
    build_args+=(--arch "$arch")
done

swift build "${build_args[@]}"
BIN_DIR="$(swift build "${build_args[@]}" --show-bin-path)"

APP="$ROOT/build/$CONFIG/ScrollSwitch.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN_DIR/ScrollSwitch" "$APP/Contents/MacOS/ScrollSwitch"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
for resource in AppIcon.icns MenuBarIcon.png MenuBarIcon@2x.png; do
    cp "$ROOT/Resources/$resource" "$APP/Contents/Resources/$resource"
done
plutil -lint "$APP/Contents/Info.plist"

sign_args=(--force --options runtime --sign "$SIGN_IDENTITY")
if [ "$SIGN_IDENTITY" != "-" ]; then
    sign_args+=(--timestamp)
fi
codesign "${sign_args[@]}" "$APP"
codesign --verify --strict --verbose=2 "$APP"

echo "Built: $APP"
