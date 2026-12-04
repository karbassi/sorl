#!/bin/bash
# Packs build/Sorl.app into a disk image: the app, an Applications link and the paper background, laid out by
# dmgbuild. dmgbuild writes the Finder layout itself instead of scripting Finder, so this also runs on a headless CI
# runner. Signs the image when SORL_SIGN_IDENTITY is set (releases); otherwise it's unsigned, for looking at locally.
# Needs uv (brew install uv). Env: OUT (default build/Sorl.dmg), SORL_SIGN_IDENTITY, SORL_KEYCHAIN.
set -euo pipefail
cd "$(dirname "$0")/.."

# Pinned, dependencies too: this runs in the release job, next to the unlocked signing keychain. Bump on purpose.
DMGBUILD=(--from "dmgbuild==1.6.7" --with "ds_store==1.3.4" --with "mac_alias==2.2.4")
APP=build/Sorl.app
OUT="${OUT:-build/Sorl.dmg}"
BACKGROUND=build/dmg-background.tiff

[ -d "$APP" ] || { echo "$APP not found: build it first" >&2; exit 1; }
command -v uvx >/dev/null || { echo "uvx not found: brew install uv" >&2; exit 1; }

# One TIFF holding both sizes, so Finder draws the sharp one on a Retina display.
tiffutil -cathidpicheck Resources/DMG/background.png Resources/DMG/background@2x.png -out "$BACKGROUND"

# hdiutil on CI runners sometimes fails with "Resource busy"; a retry clears it.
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
