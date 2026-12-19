#!/bin/bash
# Benchmarks only the supplied silent test fixtures. Can target an older source snapshot.
set -euo pipefail
cd "$(dirname "$0")/.."
project="$PWD"
src="${MOTPLAYER_SOURCE:-$project}"
frameworks=$(cd "${IINA_FRAMEWORKS:-$project/build/LznPlayer.app/Contents/Frameworks}" && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/MotPerfRun.XXXXXXXX")
trap 'rm -r "$tmp"' EXIT
mkdir "$tmp/home"
if [[ $# == 0 ]]; then
    ffmpeg -nostdin -hide_banner -loglevel error -f lavfi -i testsrc2=size=1920x1080:rate=60 \
        -f lavfi -i anullsrc=r=48000:cl=stereo -t 14 -c:v libx264 -pix_fmt yuv420p -preset ultrafast \
        -g 120 -c:a aac "$tmp/sample-avc.mp4"
    set -- "$tmp/sample-avc.mp4"
fi
sources=()
for source in "$src"/Sources/*.swift; do
    if [[ "$source" != "$src/Sources/main.swift" ]]; then sources+=("$source"); fi
done
clang -fobjc-arc -O2 -c "$src/Engine/MotVideoView.m" -o "$tmp/View.o"
clang -fobjc-arc -O2 -c "$src/Engine/MotThumbnail.m" -o "$tmp/Thumbnail.o"
testbin="$tmp/MotPerfTests-$(uuidgen)"
swiftc -module-name PerformanceRun -whole-module-optimization -swift-version 5 -warnings-as-errors \
    -import-objc-header "$src/Engine/BridgingHeader.h" "${sources[@]}" Tests/PerformanceRun.swift \
    "$tmp/View.o" "$tmp/Thumbnail.o" -framework AppKit -framework QuartzCore -framework OpenGL \
    "$frameworks/libmpv.2.dylib" -Xlinker -rpath -Xlinker "$frameworks" -o "$testbin"
HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home" "$testbin" "$@"
