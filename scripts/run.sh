#!/usr/bin/env bash
# Build Yaku, replace the copy in /Applications, and launch it.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
# shellcheck source=/dev/null
source "$ROOT/scripts/_codesign.sh"

APP_BUILD="$ROOT/build/Build/Products/Debug/Yaku.app"
APP_INSTALL="/Applications/Yaku.app"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
ENTITLEMENTS="$ROOT/Yaku/Yaku.entitlements"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "xcodegen is required: brew install xcodegen" >&2
  exit 1
fi

IDENTITY="$(resolve_codesign_identity)"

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
sign_app_bundle "$APP_BUILD" "$IDENTITY" "$ENTITLEMENTS"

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
