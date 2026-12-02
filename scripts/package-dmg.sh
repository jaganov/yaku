#!/usr/bin/env bash
# Build a Release Yaku.app and wrap it in a drag-to-Applications DMG under dist/.
# For people who want to try the app without opening Xcode.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

IDENTITY="Apple Development: andeniel@gmail.com (Q3VR9PTGNG)"
ENTITLEMENTS="$ROOT/Yaku/Yaku.entitlements"
APP_NAME="Yaku"
VERSION="0.1.0"
if grep -q 'MARKETING_VERSION:' project.yml; then
  VERSION="$(awk '/MARKETING_VERSION:/ {gsub(/["\r]/, "", $2); print $2; exit}' project.yml)"
fi
VERSION="${VERSION//$'\r'/}"
VERSION="${VERSION:-0.1.0}"

DIST="$ROOT/dist"
STAGE="$DIST/dmg-stage"
APP_BUILD="$ROOT/build/Build/Products/Release/${APP_NAME}.app"
DMG_NAME="Yaku-${VERSION}.dmg"
VOL_NAME="Yaku!"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "xcodegen is required: brew install xcodegen" >&2
  exit 1
fi

echo "==> Generating project"
xcodegen generate

echo "==> Building Release"
rm -rf "$ROOT/build"
xcodebuild \
  -scheme Yaku \
  -configuration Release \
  -derivedDataPath "$ROOT/build" \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  ENABLE_DEBUG_DYLIB=NO \
  build

if [[ ! -d "$APP_BUILD" ]]; then
  echo "Build failed: $APP_BUILD not found" >&2
  exit 1
fi

echo "==> Signing"
while IFS= read -r -d '' bin; do
  codesign --force --sign "$IDENTITY" \
    --entitlements "$ENTITLEMENTS" \
    --options runtime \
    "$bin"
done < <(find "$APP_BUILD/Contents" -type f \( -name '*.dylib' -o -perm -111 \) -print0)
codesign --force --sign "$IDENTITY" \
  --identifier jp.jgv.carahub.yaku \
  --entitlements "$ENTITLEMENTS" \
  --options runtime \
  "$APP_BUILD"
codesign --verify --verbose=2 "$APP_BUILD"

echo "==> Staging DMG"
rm -rf "$DIST"
mkdir -p "$STAGE"
ditto "$APP_BUILD" "$STAGE/${APP_NAME}.app"
ln -s /Applications "$STAGE/Applications"

cat > "$STAGE/Install.txt" <<EOF
Yaku! ${VERSION}（ホンヤク）

Local-first screen OCR + translation. Works offline after language packs are on the Mac.

1. Drag Yaku into Applications
2. Open it (right-click → Open if Gatekeeper warns)
3. Enable Screen Recording when asked, then Quit and reopen Yaku!
4. Hotkeys: ⌃⌥⌘T capture · ⌃⌥⌘Y type & translate

Language packs:
System Settings → General → Language & Region → Translation Languages
EOF

echo "==> Creating $DMG_NAME"
rm -f "$DIST/$DMG_NAME"
hdiutil create \
  -volname "$VOL_NAME" \
  -srcfolder "$STAGE" \
  -ov \
  -format UDZO \
  "$DIST/$DMG_NAME"

rm -rf "$STAGE"
# Keep Release .app out of Spotlight duplicates; DMG is the artifact.
rm -rf "$ROOT/build"

echo "Done: $DIST/$DMG_NAME"
ls -lh "$DIST/$DMG_NAME"
open "$DIST"
