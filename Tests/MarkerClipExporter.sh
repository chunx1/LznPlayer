#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
frameworks=$(cd "${IINA_FRAMEWORKS:-/Applications/IINA.app/Contents/Frameworks}" && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/MarkerClip.XXXXXXXX")
trap 'rm -r "$tmp"' EXIT
mkdir "$tmp/home"

# Three scenes in one long GOP. An imprecise cut at the previous keyframe
# would include the first red scene and its 440 Hz tone.
make_media() { ffmpeg -nostdin -v error "$@"; }
make_media -f lavfi -i "color=red:s=320x180:r=30:d=2[r];color=lime:s=320x180:r=30:d=2[g];color=blue:s=320x180:r=30:d=2[b];[r][g][b]concat=n=3:v=1:a=0" \
  -f lavfi -i 'sine=440:r=48000:d=2[r];sine=660:r=48000:d=2[g];sine=880:r=48000:d=2[b];[r][g][b]concat=n=3:v=0:a=1' \
  -c:v libx264 -g 180 -sc_threshold 0 -pix_fmt yuv420p -c:a aac "$tmp/片 源.mp4"
make_media -i "$tmp/片 源.mp4" -c copy "$tmp/片 源.mkv"
make_media -i "$tmp/片 源.mp4" -c:v libvpx-vp9 -speed 8 -deadline realtime -c:a libopus "$tmp/片 源.webm"
make_media -i "$tmp/片 源.mp4" -an -c:v copy "$tmp/无声.mkv"
make_media -i "$tmp/片 源.mp4" -vn -c:a copy "$tmp/无画面.mp4"
printf 'broken' >"$tmp/坏片.mkv"
swiftc -target "$(uname -m)-apple-macosx14.0" -swift-version 5 -warnings-as-errors \
    -import-objc-header Engine/BridgingHeader.h Sources/MarkerClipExporter.swift Tests/MarkerClipExporterTests.swift \
    "$frameworks/libmpv.2.dylib" -Xlinker -rpath -Xlinker "$frameworks" -o "$tmp/export"
HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home" "$tmp/export" "$tmp"

# FFmpeg is only a test-fixture generator and an independent decoder. The
# app exports using AVFoundation and its linked libmpv on a clean Mac.
/usr/bin/python3 - "$tmp/标记" <<'PY'
import array, json, subprocess, sys
from pathlib import Path

for clip in sorted(Path(sys.argv[1]).glob("*.mp4")):
    info = json.loads(subprocess.check_output([
        'ffprobe', '-v', 'error', '-of', 'json', '-show_streams', str(clip)
    ]))
    streams = {s['codec_type']:s for s in info['streams']}
    video = streams['video']
    assert video['codec_name'] == 'h264'
    assert abs(float(video['duration']) - 2.2) < .08
    assert abs(float(video['start_time'])) < .05
    assert (video['width'], video['height']) == (320, 180)
    def decode(*args):
        return subprocess.check_output(['ffmpeg', '-nostdin', '-xerror', '-v', 'error', '-i', str(clip), *args, '-'])
    pixels = decode('-vf', 'scale=1:1', '-pix_fmt', 'rgb24', '-f', 'rawvideo')
    colours = [max(range(3), key=pixels[n:n+3].__getitem__) for n in range(0, len(pixels), 3)]
    assert 64 <= len(colours) <= 68 and 0 not in colours, (clip.name, colours)
    assert abs(colours.index(2) - 48) <= 2 and colours[-1] == 2
    if '无声' in clip.name:
        assert 'audio' not in streams
    else:
        assert streams['audio']['codec_name'] == 'aac'
        audio = array.array('h', decode('-vn', '-ar', '48000', '-ac', '1', '-f', 's16le'))
        assert abs(len(audio)/48000 - 2.2) < .08
        for begin, expected in ((.1, 660), (1.85, 880)):
            start = round(begin * 48000)
            tone = audio[start:start+9600]
            hz = 5 * sum(a < 0 <= b for a,b in zip(tone, tone[1:]))
            assert abs(hz - expected) <= 15, (clip.name, hz, expected)
    print(clip.name, 'verified scene change, duration and sound')
PY
