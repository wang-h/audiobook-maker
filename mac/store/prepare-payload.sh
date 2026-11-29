#!/bin/bash
# Build inputs are local, pinned FFmpeg and Qwen model directories.
set -euo pipefail
if [[ $# != 3 ]]; then
    printf 'Usage: %s FFMPEG_DIR MODEL_DIR BUILD_DIRECTORY\n' "$0" >&2
    exit 2
fi
ffmpeg="$(cd "$1" && pwd)"
model="$(cd "$2" && pwd)"
mkdir -p "$3"
build="$(cd "$3" && pwd)"
store="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
project="$(cd "$store/../.." && pwd)"
if [[ -e "$build/Payload" ]]; then
    printf 'Payload already exists: %s\n' "$build/Payload" >&2
    exit 2
fi
stage="$(mktemp -d "$build/.payload.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
AUDIOBOOK_STAGE_ONLY=1 AUDIOBOOK_MODEL_DIR="$model" \
    "$project/mac/build-app.sh" "$ffmpeg" "$stage"
mkdir -p "$stage/Payload/Helpers"
contents="$stage/有声书制作.app/Contents"
mv "$contents/Resources" "$stage/Payload/Resources"
resources="$stage/Payload/Resources"
helpers="$stage/Payload/Helpers"
rm -rf "$resources/Python/bin"
install_name_tool -id @rpath/libpython3.12.dylib "$resources/Python/lib/libpython3.12.dylib"
xcrun clang -target arm64-apple-macos26.2 -O2 "$store/PythonMain.c" \
    -L "$resources/Python/lib" -lpython3.12 \
    -Wl,-rpath,@executable_path/../Resources/Python/lib -o "$helpers/python3.12"
mv "$resources/Tools"/{ffmpeg,ffprobe} "$helpers"
rmdir "$resources/Tools"
cp "$store/PrivacyInfo.xcprivacy" "$resources/"
cp "$project/examples/demo.md" "$resources/Demo.md"
cp "$store/MODEL-NOTICE.md" "$resources/Licenses/"
cp "$store/Apache-2.0.txt" "$resources/Licenses/Qwen-Apache-2.0.txt"
mv "$stage/Payload" "$build/Payload"
printf '%s\n' "$build/Payload"
