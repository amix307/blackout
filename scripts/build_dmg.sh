#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

"$ROOT/scripts/build_app.sh"

DIST="$ROOT/dist"
APP="$DIST/Blackout.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="$DIST/Blackout-$VERSION.dmg"
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/blackout-dmg.XXXXXX")"
CONTENT_DIR="$STAGE/content"
RW_IMAGE="$STAGE/Blackout-rw.dmg"
VOLUME_NAME="Blackout"
# Mount the writable image under a private unique volume name, so a copy of the published
# "Blackout" volume already open in Finder never blocks a rebuild. It is renamed to
# VOLUME_NAME after the Finder layout is saved and before compression.
BUILD_VOLUME_NAME="BlackoutBuild-$$"
RW_MOUNT="/Volumes/$BUILD_VOLUME_NAME"
RENAME_MOUNT="$STAGE/rename"
RO_MOUNT="$STAGE/verify"
LAYOUT_OK=0

cleanup() {
    hdiutil detach "$RW_MOUNT" >/dev/null 2>&1 || true
    hdiutil detach "$RENAME_MOUNT" >/dev/null 2>&1 || true
    hdiutil detach "$RO_MOUNT" >/dev/null 2>&1 || true
    rm -rf "$STAGE"
}
trap cleanup EXIT

echo "==> Подготовка содержимого DMG: Blackout.app + ярлык Applications"
mkdir -p "$CONTENT_DIR"
ditto "$APP" "$CONTENT_DIR/Blackout.app"
ln -s /Applications "$CONTENT_DIR/Applications"

echo "==> Создание промежуточного образа"
hdiutil create \
    -volname "$BUILD_VOLUME_NAME" \
    -srcfolder "$CONTENT_DIR" \
    -format UDRW \
    -fs HFS+ \
    -ov \
    "$RW_IMAGE" >/dev/null

echo "==> Оформление тома: значок, фон и расположение значков"
hdiutil attach -nobrowse -readwrite "$RW_IMAGE" >/dev/null
test -d "$RW_MOUNT"
mkdir -p "$RW_MOUNT/.background"
cp "$ROOT/Support/DmgBackground.png" "$RW_MOUNT/.background/background.png"

if [ "${BLACKOUT_SKIP_DMG_LAYOUT:-0}" != "1" ]; then
    if osascript - "$BUILD_VOLUME_NAME" <<'APPLESCRIPT'
on run argv
    set volumeName to item 1 of argv
    tell application "Finder"
        tell disk volumeName
            open
            set current view of container window to icon view
            set toolbar visible of container window to false
            set statusbar visible of container window to false
            set bounds of container window to {200, 200, 860, 648}
            set viewOptions to the icon view options of container window
            set arrangement of viewOptions to not arranged
            set icon size of viewOptions to 128
            set background picture of viewOptions to file ".background:background.png"
            set position of item "Blackout.app" of container window to {160, 190}
            set position of item "Applications" of container window to {500, 190}
            update without registering applications
            delay 1
            close
        end tell
    end tell
end run
APPLESCRIPT
    then
        LAYOUT_OK=1
    else
        echo "Предупреждение: не удалось настроить окно Finder; том останется без фона и раскладки." >&2
    fi
fi

# Finder rewrites the root folder when it saves the window layout and clears its custom
# icon in the process, so the volume icon is applied after the layout step.
cp "$ROOT/Support/VolumeIcon.icns" "$RW_MOUNT/.VolumeIcon.icns"
SetFile -a C "$RW_MOUNT"

sync
sleep 0.5
hdiutil detach "$RW_MOUNT" >/dev/null

echo "==> Переименование тома в $VOLUME_NAME"
mkdir -p "$RENAME_MOUNT"
hdiutil attach -nobrowse -readwrite -mountpoint "$RENAME_MOUNT" "$RW_IMAGE" >/dev/null
diskutil rename "$RENAME_MOUNT" "$VOLUME_NAME" >/dev/null
SetFile -a C "$RENAME_MOUNT"
sync
sleep 0.5
hdiutil detach "$RENAME_MOUNT" >/dev/null

echo "==> Сжатие в $DMG"
rm -f "$DMG"
hdiutil convert "$RW_IMAGE" -format UDZO -o "$DMG" >/dev/null

echo "==> Значок файла DMG"
if command -v Rez >/dev/null && command -v DeRez >/dev/null && [ -f "$ROOT/Support/AppIcon-1024.png" ]; then
    cp "$ROOT/Support/AppIcon-1024.png" "$STAGE/dmg-icon.png"
    sips -i "$STAGE/dmg-icon.png" >/dev/null 2>&1 || true
    DeRez -only icns "$STAGE/dmg-icon.png" > "$STAGE/dmg-icon.rsrc"
    if [ -s "$STAGE/dmg-icon.rsrc" ]; then
        Rez -append "$STAGE/dmg-icon.rsrc" -o "$DMG"
        SetFile -a C "$DMG"
    fi
else
    echo "Предупреждение: Rez/DeRez недоступны — значок файла DMG не будет установлен (значок тома внутри образа остаётся)." >&2
fi

echo "==> Проверка образа"
mkdir -p "$RO_MOUNT"
hdiutil attach -nobrowse -readonly -mountpoint "$RO_MOUNT" "$DMG" >/dev/null
test -d "$RO_MOUNT/Blackout.app"
test -f "$RO_MOUNT/Blackout.app/Contents/Resources/AppIcon.icns"
test -L "$RO_MOUNT/Applications"
test "$(readlink "$RO_MOUNT/Applications")" = "/Applications"
test -f "$RO_MOUNT/.VolumeIcon.icns"
test -f "$RO_MOUNT/.background/background.png"
if [ "$LAYOUT_OK" = "1" ]; then
    test -f "$RO_MOUNT/.DS_Store"
fi
/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$RO_MOUNT/Blackout.app/Contents/Info.plist" >/dev/null
codesign --verify --deep --strict "$RO_MOUNT/Blackout.app"
if [[ "$(GetFileInfo -a "$RO_MOUNT")" != *C* ]]; then
    echo "Ошибка: у тома не установлен флаг пользовательского значка" >&2
    exit 1
fi
if [[ "$(GetFileInfo -a "$DMG")" != *C* ]]; then
    echo "Предупреждение: у файла DMG не установлен пользовательский значок" >&2
fi
hdiutil detach "$RO_MOUNT" >/dev/null

echo "==> Готово: $DMG"
ls -lh "$DMG"
