#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

usage() {
    echo "用法: ./build.sh [--universal | --arm64 | --x86_64]" >&2
    exit 2
}
[[ $# -le 1 ]] || usage
case ${1-} in
    "") directory=build; architectures=("$(uname -m)") ;;
    --universal) directory=build/universal; architectures=(arm64 x86_64) ;;
    --arm64|--x86_64) directory="build/${1#--}"; architectures=("${1#--}") ;;
    *) usage ;;
esac

frameworks="${IINA_FRAMEWORKS:-/Applications/IINA.app/Contents/Frameworks}"
mpv="$frameworks/libmpv.2.dylib"
if [[ ! -r "$mpv" ]]; then
    echo "缺少 $mpv。可将 IINA_FRAMEWORKS 设为包含 libmpv.2.dylib 的本地 Frameworks 目录。" >&2
    exit 1
fi

plutil -lint Info.plist
name=$(plutil -extract CFBundleName raw Info.plist)
executable=$(plutil -extract CFBundleExecutable raw Info.plist)
output="$directory/$name.app"
minimum=$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" Info.plist)
mkdir -p "$directory"

# Sign a complete staged bundle before replacing the previous local build.
stage=$(mktemp -d "$directory/.player.XXXXXXXX")
cleanup_stage() {
    if [[ -d "$stage/previous.app" && ! -e "$output" ]]; then
        mv "$stage/previous.app" "$output"
    fi
    rm -r "$stage"
}
trap cleanup_stage EXIT
app="$stage/$name.app"
contents="$app/Contents"
mkdir -p "$contents"/{MacOS,Resources,Frameworks}
cp Info.plist "$contents/"
cp LICENSE "$contents/Resources/LICENSE.txt"
if [[ -n "${LZN_LICENSES:-}" ]]; then
    cp -R "$LZN_LICENSES" "$contents/Resources/ThirdParty"
fi

if [[ -f Tools/Icon.swift ]]; then
    for icon in "$directory/AppIcon.icns" "$directory"/Mark{,@2x}.png; do
        if [[ ! -s "$icon" || Tools/Icon.swift -nt "$icon" ]]; then
            swift Tools/Icon.swift "$directory"
            break
        fi
    done
    cp "$directory/AppIcon.icns" "$directory"/Mark{,@2x}.png "$contents/Resources/"
fi

/usr/bin/python3 Tools/BundleMPV.py "$frameworks" "$contents/Frameworks" "${architectures[@]}"
binary="$contents/MacOS/$executable"
slices=()
for arch in "${architectures[@]}"; do
    target="$arch-apple-macosx$minimum"
    obj="$stage/$arch"
    mkdir -p "$obj"
    echo "编译  $target"
    clang -target "$target" -fobjc-arc -O2 -c Engine/MotVideoView.m -o "$obj/MotVideoView.o"
    clang -target "$target" -fobjc-arc -O2 -c Engine/MotThumbnail.m -o "$obj/MotThumbnail.o"
    swiftc -target "$target" -swift-version 5 -whole-module-optimization -file-prefix-map "$PWD=." \
        -import-objc-header Engine/BridgingHeader.h Sources/*.swift "$obj/MotVideoView.o" "$obj/MotThumbnail.o" \
        -framework AppKit -framework QuartzCore -framework OpenGL -framework CoreVideo \
        "$contents/Frameworks/libmpv.2.dylib" -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
        -o "$obj/$executable"
    slices+=("$obj/$executable")
done

if [[ ${#slices[@]} -eq 1 ]]; then
    mv "${slices[0]}" "$binary"
else
    lipo -create "${slices[@]}" -output "$binary"
fi
for arch in "${architectures[@]}"; do
    lipo "$binary" -verify_arch "$arch"
done

codesign --force --sign - --timestamp=none "$app"
codesign --verify --all-architectures --deep --strict "$app"
if [[ -e "$output" ]]; then
    mv "$output" "$stage/previous.app"
fi
mv "$app" "$output"
echo "完成  $PWD/$output"
