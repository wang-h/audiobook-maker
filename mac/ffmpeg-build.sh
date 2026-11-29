#!/bin/bash
# Run in an unmodified FFmpeg 8.0.1 source tree.
set -euo pipefail
./configure --cc=clang --disable-autodetect --disable-doc --disable-debug --disable-network \
    --disable-gpl --disable-nonfree --disable-ffplay --disable-avdevice --disable-everything \
    --enable-ffmpeg --enable-ffprobe --enable-protocol=file,pipe \
    --enable-demuxer=concat,ffmetadata,flac,mov,pcm_s16le \
    --enable-muxer=ipod,mov,flac,null,pcm_s16le \
    --enable-decoder=flac,aac,pcm_s16le --enable-encoder=flac,aac,pcm_s16le \
    --enable-parser=aac,flac --enable-filter=volume,aresample,aformat,anull,atrim \
    --extra-cflags=-mmacosx-version-min=26.2 --extra-ldflags=-mmacosx-version-min=26.2
make -j"$(/usr/sbin/sysctl -n hw.logicalcpu)" ffmpeg ffprobe
