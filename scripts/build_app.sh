#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

echo "==> Сборка release (Blackout + blackoutctl)"
swift build -c release --product Blackout
swift build -c release --product blackoutctl

BIN_DIR="$(swift build -c release --show-bin-path)"
DIST="$ROOT/dist"
APP="$DIST/Blackout.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Blackout" "$APP/Contents/MacOS/Blackout"
cp "$ROOT/Support/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Support/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"
cp "$BIN_DIR/blackoutctl" "$APP/Contents/Resources/blackoutctl"
chmod +x "$APP/Contents/MacOS/Blackout" "$APP/Contents/Resources/blackoutctl"

codesign --force --deep --sign - "$APP" >/dev/null
cp "$BIN_DIR/blackoutctl" "$DIST/blackoutctl"
chmod +x "$DIST/blackoutctl"

echo "==> Готово: $APP"
echo "==> CLI: $DIST/blackoutctl"
