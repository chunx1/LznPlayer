#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
frameworks=$(cd "${IINA_FRAMEWORKS:-/Applications/IINA.app/Contents/Frameworks}" && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/MotDrop.XXXXXXXX")
trap 'rm -r "$tmp"' EXIT
mkdir "$tmp/home" "$tmp/files" "$tmp/files/队列"

# Synthetic video without an audio stream. No user media or system audio.
ffmpeg -nostdin -hide_banner -loglevel error -f lavfi -i color=navy:size=1920x1080:rate=60 \
    -t 20 -c:v libx264 -preset ultrafast -pix_fmt yuv420p "$tmp/files/主视频.mp4"
for file in "队列/第 2 集" "队列/第 10 集" "侧栏" "追加" "替换"; do
    cp "$tmp/files/主视频.mp4" "$tmp/files/$file.mp4"
done
ffmpeg -nostdin -hide_banner -loglevel error -stream_loop 11 -i "$tmp/files/主视频.mp4" \
    -c:v copy "$tmp/files/完整时间轴.mp4"
printf '1\n00:00:00,000 --> 00:00:10,000\nTest\n' > "$tmp/files/手动.srt"
touch "$tmp/files/队列/忽略.txt"

sources=()
for source in Sources/*.swift; do
    if [[ "$source" != Sources/main.swift ]]; then sources+=("$source"); fi
done
clang -fobjc-arc -O2 -c Engine/MotVideoView.m -o "$tmp/View.o"
clang -fobjc-arc -O2 -c Engine/MotThumbnail.m -o "$tmp/Thumbnail.o"
# A fresh executable name isolates the NSUserDefaults application domain.
testbin="$tmp/MotDropTests-$(uuidgen)"
swiftc -module-name DropIntegration -whole-module-optimization -swift-version 5 -warnings-as-errors \
    -import-objc-header Engine/BridgingHeader.h "${sources[@]}" Tests/DropIntegration.swift Tests/PlaybackRegression.swift \
    Tests/VideoTabIntegration.swift Tests/TimelineGestureIntegration.swift Tests/PreviewIntegration.swift \
    Tests/ControlBarIntegration.swift Tests/VideoRotationIntegration.swift Tests/PlaybackIndicatorIntegration.swift \
    Tests/PlaylistClickIntegration.swift Tests/PlaylistTrashIntegration.swift Tests/PlaybackOrderIntegration.swift Tests/MarkerIntegration.swift \
    "$tmp/View.o" "$tmp/Thumbnail.o" -framework AppKit -framework QuartzCore -framework OpenGL \
    "$frameworks/libmpv.2.dylib" -Xlinker -rpath -Xlinker "$frameworks" -o "$testbin"
ffmpeg -nostdin -hide_banner -loglevel error -i "$tmp/files/主视频.mp4" -c copy "$tmp/files/仅观看.mkv"
HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home" "$testbin" "$tmp/files" --start-paused
cp "$tmp/files/主视频.mp4" "$tmp/files/退出保存.mp4"
# The preceding suite changes playback preferences. Use a separate domain for quit.
quitbin="$tmp/MotDropTests-$(uuidgen)"
cp "$testbin" "$quitbin"
mkdir "$tmp/quit-home"
HOME="$tmp/quit-home" CFFIXED_USER_HOME="$tmp/quit-home" "$quitbin" "$tmp/files" --start-paused --rotate-and-quit
angle=$(ffprobe -v error -select_streams v:0 -show_entries stream_side_data=rotation -of csv=p=0 "$tmp/files/退出保存.mp4" | sed '/^$/d')
[[ "$angle" == -90 ]]
echo "Quit and reopen passed: clockwise 90 degrees in original file"
