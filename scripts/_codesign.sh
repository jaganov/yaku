# Shared signing helpers for run.sh / package-dmg.sh.
# Do not hardcode personal emails or certificate names in the repo.

resolve_codesign_identity() {
  if [[ -n "${YAKU_CODESIGN_IDENTITY:-}" ]]; then
    printf '%s\n' "$YAKU_CODESIGN_IDENTITY"
    return 0
  fi

  # Prefer Apple Development (local builds), then Developer ID (distribution).
  local identity
  identity="$(
    security find-identity -v -p codesigning 2>/dev/null \
      | awk -F'"' '/Apple Development/ { print $2; exit }'
  )"
  if [[ -z "$identity" ]]; then
    identity="$(
      security find-identity -v -p codesigning 2>/dev/null \
        | awk -F'"' '/Developer ID Application/ { print $2; exit }'
    )"
  fi
  if [[ -z "$identity" ]]; then
    echo "No code-signing identity found in the keychain." >&2
    echo "Install an Apple Development certificate, or set YAKU_CODESIGN_IDENTITY." >&2
    return 1
  fi
  printf '%s\n' "$identity"
}

sign_app_bundle() {
  local app="$1"
  local identity="$2"
  local entitlements="$3"
  local bundle_id="${4:-jp.jgv.carahub.yaku}"

  while IFS= read -r -d '' bin; do
    codesign --force --sign "$identity" \
      --entitlements "$entitlements" \
      --options runtime \
      "$bin"
  done < <(find "$app/Contents" -type f \( -name '*.dylib' -o -perm -111 \) -print0)

  codesign --force --sign "$identity" \
    --identifier "$bundle_id" \
    --entitlements "$entitlements" \
    --options runtime \
    "$app"
  codesign --verify --verbose=2 "$app"
}
