#!/bin/bash
# Sends one file to Apple's notary service and waits for the verdict. Exits non-zero unless it's Accepted, and prints
# the notary log when it isn't. Env: NOTARY_KEY_PATH (the .p8 file), NOTARY_KEY_ID, NOTARY_ISSUER_ID; none is printed.
set -euo pipefail
file=${1:?usage: notarize.sh FILE}
: "${NOTARY_KEY_PATH:?}" "${NOTARY_KEY_ID:?}" "${NOTARY_ISSUER_ID:?}"
creds=(--key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID")

# `|| true`: under -e a non-zero exit would skip the log fetch below.
out=$(xcrun notarytool submit "$file" "${creds[@]}" --wait --output-format json) || true
id=$(jq -r '.id // empty' <<<"$out" 2>/dev/null || true)
if [ -z "$out" ] || [ -z "$id" ]; then
  echo "::error::notary submit failed for $file"
  exit 1
fi
status=$(jq -r '.status // empty' <<<"$out")
if [ "$status" != "Accepted" ]; then
  echo "::error::Notarization of $file: ${status:-unknown}"
  xcrun notarytool log "$id" "${creds[@]}" || true
  exit 1
fi
echo "Notarized $file ($id)"
