#!/bin/bash
set -euo pipefail
invocation="$PWD"
cd "$(dirname "$0")/.."

frameworks=$(cd "${IINA_FRAMEWORKS:-/Applications/IINA.app/Contents/Frameworks}" && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/MotThumbnailSmoke.XXXXXXXX")
trap 'rm -r "$tmp"' EXIT

# Optional timing comparison. Set MOT_THUMBNAIL_ENGINE to an older Engine/
# directory to compare that implementation against the same set of inputs.
if [[ ${1:-} == --benchmark ]]; then
    shift
    if [[ $# -eq 0 ]]; then
        echo "usage: $0 --benchmark VIDEO [VIDEO ...]" >&2
        exit 2
    fi
    source="${MOT_THUMBNAIL_ENGINE:-Engine}"
    clang -fobjc-arc -O2 -Wall -Wextra -Werror -I"$source" -DMOT_THUMBNAIL_BENCHMARK \
        Tests/ThumbnailSmoke.m "$source/MotThumbnail.m" -framework AppKit \
        "$frameworks/libmpv.2.dylib" -Xlinker -rpath -Xlinker "$frameworks" \
        -o "$tmp/ThumbnailBenchmark"
    cd "$invocation"
    for file in "$@"; do "$tmp/ThumbnailBenchmark" "$file"; done
    exit 0
fi

# Black intro, red/blue middle, magenta tail, then a single white last frame.
ffmpeg -nostdin -hide_banner -loglevel error -f lavfi \
    -i "color=c=black:size=1920x1080:rate=60,drawbox=w=iw:h=ih/2:color=red:t=fill:enable='gte(t,0.7)',drawbox=y=ih/2:w=iw:h=ih/2:color=blue:t=fill:enable='gte(t,0.7)',drawbox=w=iw:h=ih:color=magenta:t=fill:enable='gte(t,2)',drawbox=w=iw:h=ih:color=white:t=fill:enable='eq(n,179)'" \
    -frames:v 180 -an -c:v libx264 -preset ultrafast -crf 22 -pix_fmt yuv420p "$tmp/黑场 开头.mp4"
ffmpeg -nostdin -hide_banner -loglevel error -f lavfi \
    -i "color=c=lime:size=360x640:rate=60,drawbox=w=iw:h=ih:color=blue:t=fill:enable='gte(t,6)'" \
    -frames:v 720 -an -c:v libx264 -g 60 -preset ultrafast -crf 22 -pix_fmt yuv420p "$tmp/portrait.mkv"
# Write only the display matrix so the actual coded frame stays unchanged.
for angle in 90 180 270; do
    ffmpeg -nostdin -hide_banner -loglevel error -display_rotation "$angle" \
        -i "$tmp/黑场 开头.mp4" -c copy "$tmp/rotate-$angle.mp4"
done
ffmpeg -nostdin -hide_banner -loglevel error -display_rotation 90 \
    -i "$tmp/portrait.mkv" -c copy "$tmp/portrait-90.mp4"
ffmpeg -nostdin -hide_banner -loglevel error -f lavfi \
    -i anullsrc=sample_rate=48000:channel_layout=stereo -t 2 "$tmp/audio.wav"
printf 'not a movie' > "$tmp/invalid.mp4"

if ffmpeg -hide_banner -encoders 2>/dev/null | grep -E 'hevc_videotoolbox[[:space:]]' >/dev/null; then
    ffmpeg -nostdin -hide_banner -loglevel error -f lavfi \
        -i "color=red:size=3840x2160:rate=60,drawbox=w=iw:h=ih:color=blue:t=fill:enable='gte(n,15)'" \
        -frames:v 30 -an -c:v hevc_videotoolbox -allow_sw 1 -profile:v main10 \
        -pix_fmt p010le -tag:v hvc1 "$tmp/main10.mp4"
    ffmpeg -nostdin -hide_banner -loglevel error -display_rotation 90 \
        -i "$tmp/main10.mp4" -c copy "$tmp/main10-90.mp4"
fi

clang -fobjc-arc -O2 -Wall -Wextra -Werror -IEngine \
    Tests/ThumbnailSmoke.m Engine/MotThumbnail.m -framework AppKit \
    "$frameworks/libmpv.2.dylib" -Xlinker -rpath -Xlinker "$frameworks" \
    -o "$tmp/ThumbnailSmoke"
"$tmp/ThumbnailSmoke" "$tmp"
