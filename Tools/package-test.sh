#!/bin/bash
# Stage, mount and verify an ad hoc Universal 2 build. This script never uploads files.
set -euo pipefail
cd "$(dirname "$0")/.."
builder=build/dmg-tools/bin/dmgbuild
if [[ ! -x "$builder" ]]; then
    echo "请按 README 中的步骤安装本地打包工具 dmgbuild。" >&2
    exit 1
fi
./build.sh --universal
app=build/universal/LznPlayer.app
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
number=$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")
name="LznPlayer-$version-$number-Universal-Test.dmg"
mkdir -p build/packages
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
"$work/Artwork" "$work"
"$builder" -s Tools/dmg-settings.py -D "art=$work" "LznPlayer $version" "$work/$name"
hdiutil verify "$work/$name" > /dev/null
mkdir "$mount"
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mount" "$work/$name" > /dev/null
attached=true
[[ $(readlink "$mount/Applications") = /Applications ]]
[[ -s "$mount/.DS_Store" && -s "$mount/.background.tiff" ]]
/usr/bin/python3 Tools/check-universal.py "$mount/LznPlayer.app"
diff -qr "$app" "$mount/LznPlayer.app"
hdiutil detach "$mount" > /dev/null
attached=false
(cd "$work" && shasum -a 256 "$name" > "$name.sha256")
mv "$work/$name" "$work/$name.sha256" build/packages/
echo "本机测试包（临时签名，未公证）  $PWD/build/packages/$name"
