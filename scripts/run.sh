#!/usr/bin/env bash
# Build Yaku, replace the copy in /Applications, and launch it.
# One app in Spotlight. Restart any time with the same command.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

IDENTITY="Apple Development: andeniel@gmail.com (Q3VR9PTGNG)"
APP_BUILD="$ROOT/build/Build/Products/Debug/Yaku.app"
APP_INSTALL="/Applications/Yaku.app"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "xcodegen is required: brew install xcodegen" >&2
  exit 1
fi

echo "==> Stopping Yaku"
killall Yaku 2>/dev/null || true

echo "==> Generating project"
xcodegen generate

echo "==> Building Debug"
xcodebuild \
  -scheme Yaku \
  -configuration Debug \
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
# Development identity keeps one stable Screen Recording grant across rebuilds.
# Ad-hoc / linker signatures make macOS ignore the permission toggle.
# Keep entitlements; dropping them under Hardened Runtime breaks capture.
ENTITLEMENTS="$ROOT/Yaku/Yaku.entitlements"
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

echo "==> Installing to /Applications"
if [[ -d "$APP_BUILD" ]]; then
  "$LSREGISTER" -u "$APP_BUILD" >/dev/null 2>&1 || true
fi
rm -rf "$APP_INSTALL"
ditto "$APP_BUILD" "$APP_INSTALL"
rm -rf "$APP_BUILD"
"$LSREGISTER" -f "$APP_INSTALL" >/dev/null 2>&1 || true

echo "==> Launching $APP_INSTALL"
open "$APP_INSTALL"
echo "Restart anytime with: ./scripts/run.sh"
