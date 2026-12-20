#!/bin/bash
# Build local test images. Nothing is uploaded.
set -euo pipefail
cd "$(dirname "$0")/.."
usage() {
    echo "用法: ./Tools/package-test.sh [--universal | --arm64 | --x86_64 | --all]" >&2
    exit 2
}
[[ $# -le 1 ]] || usage
request=${1:-"--universal"}
case "$request" in
    --all) targets=(universal arm64 x86_64) ;;
    --universal|--arm64|--x86_64) targets=("${request#--}") ;;
    *) usage ;;
esac

builder=build/dmg-tools/bin/dmgbuild
if [[ ! -x "$builder" ]]; then
    echo "请按 README 中的步骤安装本地打包工具 dmgbuild。" >&2
    exit 1
fi
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
number=$(plutil -extract CFBundleVersion raw Info.plist)
destination="build/packages/$version-$number"
suffix=-Test
if [[ "${LZN_RELEASE:-0}" == 1 ]]; then
    : "${IINA_FRAMEWORKS:?Point to the freshly built libraries}"
    : "${LZN_LICENSES:?Point to the dependency notices directory}"
    for component in ass mpv placebo ffmpeg; do
        [[ -d "$LZN_LICENSES/$component" ]] || { echo "Missing notices for $component" >&2; exit 1; }
    done
    destination="build/release/$version-$number"
    suffix=""
fi
mkdir -p "$destination"
work=$(mktemp -d "$PWD/build/.package.XXXXXXXX")
mount="$work/volume"
attached=false
cleanup() {
    if "$attached"; then
        hdiutil detach "$mount" || return
    fi
    rm -r "$work"
}
trap cleanup EXIT
swiftc -O Tools/DiskArtwork.swift -o "$work/Artwork"
mkdir "$work/images"

for arch in "${targets[@]}"; do
    case "$arch" in
        universal) label=Universal; edition="Universal  ·  Apple silicon + Intel" ;;
        arm64) label=AppleSilicon-arm64; edition="Apple silicon  ·  arm64" ;;
        x86_64) label=Intel-x86_64; edition="Intel  ·  x86_64" ;;
    esac
    ./build.sh "--$arch"
    app="build/$arch/LznPlayer.app"
    name="LznPlayer-$version-$number-$label$suffix.dmg"
    image="$work/images/$name"
    "$work/Artwork" "$work" "$edition"
    "$builder" -s Tools/dmg-settings.py -D "art=$work" -D "app=$app" "LznPlayer $version $label" "$image"
    hdiutil verify "$image" > /dev/null
    mkdir -p "$mount"
    hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mount" "$image" > /dev/null
    attached=true
    [[ $(readlink "$mount/Applications") = /Applications ]]
    [[ -s "$mount/.DS_Store" && -s "$mount/.background.tiff" ]]
    /usr/bin/python3 Tools/check-universal.py --arch "$arch" "$mount/LznPlayer.app"
    diff -qr "$app" "$mount/LznPlayer.app"
    if [[ -z "$suffix" ]]; then
        cmp LICENSE "$app/Contents/Resources/LICENSE.txt"
        diff -qr "$LZN_LICENSES" "$app/Contents/Resources/ThirdParty"
        /usr/bin/python3 - "$app" <<'PYTHON'
import sys
from pathlib import Path
for f in (Path(sys.argv[1]) / "Contents").rglob("*"):
    if f.is_file() and f.suffix != ".icns":
        data = f.read_bytes()
        if any(pattern in data for pattern in (b"/Users/", b"/private/var/folders/", b"/Applications/IINA.app/")):
            raise SystemExit("Check local path in " + f.name)
PYTHON
    fi
    hdiutil detach "$mount" > /dev/null
    attached=false
    (cd "$work/images" && shasum -a 256 "$name" > "$name.sha256")
done

# Only replace the requested images after the entire batch has passed verification.
mv "$work/images/"*.dmg "$work/images/"*.dmg.sha256 "$destination/"
echo "本地安装包（临时签名，未公证）  $PWD/$destination/"
