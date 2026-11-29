#!/bin/bash
# Build on Apple silicon with Xcode, uv, and a locally built LGPL FFmpeg.
set -euo pipefail
if [[ $# != 2 ]]; then
    printf 'Usage: %s FFMPEG_BUILD_DIRECTORY OUTPUT_DIRECTORY\n' "$0" >&2
    exit 2
fi
ffmpeg="$(cd "$1" && pwd)"
mkdir -p "$2"
output="$(cd "$2" && pwd)"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
app="$output/有声书制作.app"
if [[ -e "$app" ]]; then
    printf 'Output already exists: %s\n' "$app" >&2
    exit 2
fi
cd "$root"
uv sync --locked
python_bin="$(.venv/bin/python -c 'import sys; print(sys._base_executable)')"
python_root="$(cd "$(dirname "$python_bin")/.." && pwd)"
stage="$(mktemp -d "$output/.audiobook-stage.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
contents="$stage/有声书制作.app/Contents"
resources="$contents/Resources"
mkdir -p "$contents/MacOS" "$resources/Engine" "$resources/Python" "$resources/Tools" "$stage/AppIcon.iconset"
cp mac/Info.plist "$contents/Info.plist"
cp assets/logo.png "$resources/logo.png"
cp scripts/{audio,audiobook,book_text}.py "$resources/Engine/"
cp "$ffmpeg"/{ffmpeg,ffprobe} "$resources/Tools/"
ditto "$python_root" "$resources/Python"
ditto .venv/lib/python3.12/site-packages "$resources/Python/lib/python3.12/site-packages"
find "$resources/Python" -type d -name __pycache__ -prune -exec rm -rf {} +
mkdir "$resources/Licenses"
cp LICENSE "$resources/Licenses/Audiobook-Maker.txt"
cp "$ffmpeg/COPYING.LGPLv2.1" "$resources/Licenses/FFmpeg-LGPLv2.1.txt"
cp mac/ffmpeg-build.sh "$resources/Licenses/FFmpeg-build.sh"
cp mac/THIRD-PARTY.md "$resources/Licenses/"
if [[ -n "${AUDIOBOOK_MODEL_DIR:-}" ]]; then
    "$python_bin" - "$AUDIOBOOK_MODEL_DIR" "$resources/Model" <<'PY'
import shutil, sys
from pathlib import Path
source, target = map(Path, sys.argv[1:])
for filename in ("config.json", "model.safetensors", "speech_tokenizer/model.safetensors"):
    if not (source / filename).is_file():
        raise SystemExit(f"Missing model file: {filename}")
shutil.copytree(source, target)
PY
fi
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" assets/logo.png --out "$stage/AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" assets/logo.png --out "$stage/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$stage/AppIcon.iconset" -o "$resources/AppIcon.icns"
xcrun swiftc -swift-version 5 -target arm64-apple-macos26.2 -enable-bare-slash-regex -O mac/*.swift \
    -o "$contents/MacOS/AudiobookMaker"
if [[ "${AUDIOBOOK_STAGE_ONLY:-0}" == 1 ]]; then
    mv "$stage/有声书制作.app" "$app"
    exit
fi
"$python_bin" mac/sign-app.py "$stage/有声书制作.app" "${AUDIOBOOK_SIGN_ID:--}"
mv "$stage/有声书制作.app" "$app"
printf '%s\n' "$app"
