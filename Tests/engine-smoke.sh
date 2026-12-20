#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

frameworks="${IINA_FRAMEWORKS:-/Applications/IINA.app/Contents/Frameworks}"
if [[ ! -r "$frameworks/libmpv.2.dylib" ]]; then
    echo "找不到 libmpv.2.dylib，请检查 IINA_FRAMEWORKS。" >&2
    exit 1
fi
frameworks=$(cd "$frameworks" && pwd)
# mpv normalizes consecutive separators in its path property.
base=${TMPDIR:-/tmp}
tmp=$(mktemp -d "${base%/}/MotPlayerSmoke.XXXXXXXX")
trap 'rm -r "$tmp"' EXIT

# Generate a silent, local fixture. No user media or audio device is needed.
media="$tmp/测试 60fps"
ffmpeg -nostdin -hide_banner -loglevel error -f lavfi \
    -i 'testsrc2=size=1920x1080:rate=60' -frames:v 240 -an \
    -c:v libx264 -preset ultrafast -crf 24 -pix_fmt yuv420p "$media.mp4"
cat > "$media.zh.srt" <<'SUB'
1
00:00:00,000 --> 00:00:03,999
MotPlayer 自动字幕测试
SUB

clang -fobjc-arc -O2 -Wall -Wextra -Werror -IEngine \
    Tests/EngineSmoke.m Engine/MotVideoView.m -framework AppKit -framework QuartzCore \
    -framework OpenGL "$frameworks/libmpv.2.dylib" -Xlinker -rpath -Xlinker "$frameworks" \
    -o "$tmp/EngineSmoke"
"$tmp/EngineSmoke" "$media.mp4"
