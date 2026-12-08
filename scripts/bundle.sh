#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

APP="Sorl"
BUNDLE_ID="com.karbassi.sorl"
VERSION="${VERSION:-$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//' || true)}"
VERSION="${VERSION:-0.1.0}"
BUILD_NUMBER="${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
CONFIG="${CONFIG:-release}"
OUT="build/$APP.app"
ARCH_ARGS=""
for arch in ${ARCHS:-}; do ARCH_ARGS="$ARCH_ARGS --arch $arch"; done

DEV_SIGN=""
if [ -n "${SORL_SIGN_IDENTITY:-}" ] || [ -n "${SORL_PROFILE:-}" ]; then
  [ -n "${SORL_SIGN_IDENTITY:-}" ] && [ -n "${SORL_PROFILE:-}" ] \
    || { echo "set both SORL_SIGN_IDENTITY and SORL_PROFILE, or neither" >&2; exit 1; }
  [ -f "$SORL_PROFILE" ] || { echo "SORL_PROFILE does not point to a file" >&2; exit 1; }
  [ -n "${SORL_TEAM_ID:-}" ] || { echo "SORL_TEAM_ID is required when signing" >&2; exit 1; }
  case "${SORL_CK_ENV:-}" in
    Development) APS_ENV="development" ;;
    Production) APS_ENV="production" ;;
    *) echo "SORL_CK_ENV must be Development or Production" >&2; exit 1 ;;
  esac
  DEV_SIGN=1
fi

echo "▸ swift build -c $CONFIG --product $APP$ARCH_ARGS"
swift build -c "$CONFIG" --product "$APP" $ARCH_ARGS 2>&1 | grep -vE '^\s*$' | tail -n 3
BIN="$(swift build -c "$CONFIG" --product "$APP" $ARCH_ARGS --show-bin-path)/$APP"
[ -x "$BIN" ] || { echo "binary not found at $BIN" >&2; exit 1; }

echo "▸ assembling $OUT (v$VERSION build $BUILD_NUMBER)"
rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
touch build/.metadata_never_index
cp "$BIN" "$OUT/Contents/MacOS/$APP"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$OUT/Contents/MacOS/$APP"
MIN_OS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' Resources/Info.plist)"
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
vtool -set-build-version macos "$MIN_OS" "$SDK_VERSION" -replace -output "$OUT/Contents/MacOS/$APP" "$OUT/Contents/MacOS/$APP"
sed -e "s/__VERSION__/$VERSION/g" -e "s/__BUILD__/$BUILD_NUMBER/g" Resources/Info.plist > "$OUT/Contents/Info.plist"
printf 'APPL????' > "$OUT/Contents/PkgInfo"
if [ -f Resources/AppIcon.icns ]; then
  cp Resources/AppIcon.icns "$OUT/Contents/Resources/AppIcon.icns"
fi
cp -R Resources/MenuBar "$OUT/Contents/Resources/MenuBar"
for bundle in "$(dirname "$BIN")"/*.bundle; do
  [ -d "$bundle" ] && cp -R "$bundle" "$OUT/Contents/Resources/"
done
mkdir -p "$OUT/Contents/Frameworks"
SPARKLE="$OUT/Contents/Frameworks/Sparkle.framework"
ditto "$(dirname "$BIN")/Sparkle.framework" "$SPARKLE"
rm -rf "$SPARKLE/XPCServices" "$SPARKLE/Versions/B/XPCServices"

sign_sparkle() {
  for item in "$SPARKLE/Versions/B/Autoupdate" "$SPARKLE/Versions/B/Updater.app" "$SPARKLE"; do
    codesign --force "$@" "$item"
  done
}

if [ -z "$DEV_SIGN" ]; then
  sign_sparkle --sign -
  codesign --force --sign - --identifier "$BUNDLE_ID" "$OUT"
else
  echo "▸ signing (CloudKit $SORL_CK_ENV)"
  cp "$SORL_PROFILE" "$OUT/Contents/embedded.provisionprofile"
  sed -e "s/__TEAM_ID__/$SORL_TEAM_ID/g" -e "s/__CK_ENV__/$SORL_CK_ENV/g" -e "s/__APS_ENV__/$APS_ENV/g" \
    Resources/Sorl.entitlements > build/Sorl.entitlements
  sign_sparkle --options runtime --timestamp --sign "$SORL_SIGN_IDENTITY" ${SORL_KEYCHAIN:+--keychain "$SORL_KEYCHAIN"}
  codesign --force --options runtime --timestamp --entitlements build/Sorl.entitlements \
    --sign "$SORL_SIGN_IDENTITY" ${SORL_KEYCHAIN:+--keychain "$SORL_KEYCHAIN"} "$OUT"
  codesign --verify --strict --verbose=2 "$OUT"
fi
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$OUT" >/dev/null 2>&1 || true
echo "✓ $OUT"
