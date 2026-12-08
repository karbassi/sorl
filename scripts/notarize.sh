#!/bin/bash
set -euo pipefail
file=${1:?usage: notarize.sh FILE}
: "${NOTARY_KEY_PATH:?}" "${NOTARY_KEY_ID:?}" "${NOTARY_ISSUER_ID:?}"
creds=(--key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID")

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
