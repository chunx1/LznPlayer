#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/LznRotation.XXXXXXXX")
trap 'rm -r "$tmp"' EXIT
encode() { ffmpeg -nostdin -v error "$@"; }
encode -f lavfi -i 'color=red:s=160x96:r=10,drawbox=x=0:y=48:w=iw:h=ih/2:color=blue:t=fill' \
    -f lavfi -i 'sine=frequency=350' -t 1 -c:v libx264 -pix_fmt yuv420p -c:a aac "$tmp/color.mp4"
encode -display_rotation -90 -i "$tmp/color.mp4" -c copy "$tmp/existing.mov"
encode -i "$tmp/color.mp4" -map 0:v -map 0:a -map 0:v -c copy -movflags +faststart -f mp4 "$tmp/dual.m4v"
encode -i "$tmp/color.mp4" -c copy "$tmp/short.3gp"

swiftc -swift-version 5 -warnings-as-errors Sources/MovieRotationMatrix.swift Tests/MovieRotationMatrixTests.swift -o "$tmp/tests"
"$tmp/tests" "$tmp"

rotation() { ffprobe -v error -select_streams v -show_entries stream_side_data=rotation -of csv=p=0 "$1" | sed '/^$/d'; }
[[ $(rotation "$tmp/out-color.mp4") == -90 ]]
[[ $(rotation "$tmp/out-dual.m4v") == $'90\n90' ]]
for file in existing.mov short.3gp; do
    [[ $(rotation "$tmp/out-$file") =~ ^-?180$ ]]
done

# A clockwise turn moves the top red half to the right and blue to the left.
encode -i "$tmp/out-color.mp4" -frames:v 1 -f rawvideo -pix_fmt rgb24 "$tmp/frame.rgb"
python3 - "$tmp/frame.rgb" <<'PY'
import pathlib,sys
pixels=pathlib.Path(sys.argv[1]).read_bytes()
def rgb(x): return pixels[3*(96*80+x):3*(96*80+x+1)]
assert len(pixels)==160*96*3 and rgb(10)[2]>230 and rgb(85)[0]>230
PY
packets() { encode -i "$1" -map 0 -c copy -f streamhash -hash SHA256 -; }
for file in color.mp4 existing.mov short.3gp dual.m4v; do
    [[ $(packets "$tmp/$file") == "$(packets "$tmp/out-$file")" ]]
done
echo 'Movie rotation direction, multitrack and packet identity checks passed'
