#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

DMGBUILD=(--from "dmgbuild==1.6.7" --with "ds_store==1.3.4" --with "mac_alias==2.2.4")
APP=build/Sorl.app
OUT="${OUT:-build/Sorl.dmg}"
BACKGROUND=build/dmg-background.tiff

[ -d "$APP" ] || { echo "$APP not found: build it first" >&2; exit 1; }
command -v uvx >/dev/null || { echo "uvx not found: brew install uv" >&2; exit 1; }

tiffutil -cathidpicheck Resources/DMG/background.png Resources/DMG/background@2x.png -out "$BACKGROUND"

for attempt in 1 2 3; do
  rm -f "$OUT"
  if uvx "${DMGBUILD[@]}" dmgbuild -s scripts/dmg-settings.py -D app="$APP" -D background="$BACKGROUND" "Sorl" "$OUT"; then
    break
  fi
  if [ "$attempt" = 3 ]; then echo "dmgbuild failed 3 times" >&2; exit 1; fi
  echo "dmgbuild failed (attempt $attempt); retrying" >&2
  sleep $((attempt * 5))
done

if [ -n "${SORL_SIGN_IDENTITY:-}" ]; then
  echo "▸ signing $OUT"
  codesign --force --timestamp --sign "$SORL_SIGN_IDENTITY" ${SORL_KEYCHAIN:+--keychain "$SORL_KEYCHAIN"} "$OUT"
  codesign --verify --strict --verbose=2 "$OUT"
fi
hdiutil verify "$OUT" >/dev/null
echo "✓ $OUT"
