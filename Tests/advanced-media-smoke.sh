#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
frameworks=$(cd "${IINA_FRAMEWORKS:-/Applications/IINA.app/Contents/Frameworks}" && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/MotAdvancedMedia.XXXXXXXX")
trap 'rm -r "$tmp"' EXIT

# Only generated visuals and silence, with the player's audio output disabled.
ffmpeg -nostdin -hide_banner -loglevel error -f lavfi -i testsrc2=size=1920x1080:rate=60 \
    -f lavfi -i anullsrc=r=48000:cl=stereo -t 4 -c:v libx264 -preset ultrafast \
    -pix_fmt yuv420p -c:a aac "$tmp/测试.mp4"
ffmpeg -nostdin -hide_banner -loglevel error -f lavfi -i color=c=navy:size=3840x2160:rate=60 \
    -frames:v 60 -an -c:v libx264 -preset ultrafast -pix_fmt yuv420p "$tmp/4k.mp4"
# Synthetic metadata probes only. These are not reference HDR color charts.
for transfer in 16 18; do
    ffmpeg -nostdin -hide_banner -loglevel error -i "$tmp/测试.mp4" -map 0:v -c copy \
        -bsf:v "h264_metadata=colour_primaries=9:transfer_characteristics=$transfer:matrix_coefficients=9" \
        "$tmp/transfer-$transfer.mp4"
done
for lang in zh-Hans en ja; do
    printf '1\n00:00:00,000 --> 00:00:01,999\n%s\n\n2\n00:00:02,000 --> 00:00:03,990\nnext-%s\n' \
        "$lang" "$lang" > "$tmp/测试.$lang.srt"
done
cp "$tmp/测试.en.srt" "$tmp/unrelated.srt"
ln -s unrelated.srt "$tmp/alias.srt"
cp "$tmp/测试.en.srt" "$tmp/4k.en.srt"

clang -fobjc-arc -O2 -Wall -Wextra -Werror -c Engine/MotVideoView.m -o "$tmp/View.o"
swiftc -swift-version 5 -warnings-as-errors -import-objc-header Engine/MotVideoView.h \
    Sources/{AdvancedMedia,PlaybackTuning,PerformanceMetrics,SubtitleOptions,Subtitles,Bindings}.swift Tests/AdvancedMediaSmoke.swift \
    "$tmp/View.o" -framework AppKit -framework QuartzCore -framework OpenGL \
    "$frameworks/libmpv.2.dylib" -Xlinker -rpath -Xlinker "$frameworks" -o "$tmp/AdvancedMediaSmoke"
"$tmp/AdvancedMediaSmoke" "$tmp/测试.mp4"
