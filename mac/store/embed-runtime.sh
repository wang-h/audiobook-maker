#!/bin/bash
set -euo pipefail
: "${AUDIOBOOK_STORE_PAYLOAD:?Set AUDIOBOOK_STORE_PAYLOAD to the prepared payload directory}"
[[ -f "$AUDIOBOOK_STORE_PAYLOAD/Resources/Model/model.safetensors" ]]
app="$TARGET_BUILD_DIR/$WRAPPER_NAME"
mkdir -p "$app/Contents/Resources" "$app/Contents/Helpers"
cp -cR "$AUDIOBOOK_STORE_PAYLOAD/Resources/." "$app/Contents/Resources/"
cp -cR "$AUDIOBOOK_STORE_PAYLOAD/Helpers/." "$app/Contents/Helpers/"
if [[ "${CODE_SIGNING_ALLOWED:-NO}" == YES && -n "${EXPANDED_CODE_SIGN_IDENTITY:-}" ]]; then
    /usr/bin/python3 "$SRCROOT/../sign-app.py" "$app" "$EXPANDED_CODE_SIGN_IDENTITY" \
        --helpers "$SRCROOT/Helper.entitlements" --nested-only --no-timestamp
fi
