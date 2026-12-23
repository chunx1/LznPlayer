#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
minimum=$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" Info.plist)
swiftc -swift-version 5 -warnings-as-errors -typecheck -target "$(uname -m)-apple-macosx$minimum" \
    -import-objc-header Engine/BridgingHeader.h Sources/*.swift
for name in Bindings MarkerColor DropTarget PlaybackPolicy PlaybackTuning PerformanceMetrics MediaLibrary PlaylistGeometry PlaylistRowLayout SeekHistory SeekPacing SubtitleOptions ThumbnailSeekGesture TimelinePreviewLayout; do
    swiftc -swift-version 5 -warnings-as-errors "Sources/$name.swift" "Tests/$name"Tests.swift -o "build/$name"Tests
    "build/$name"Tests
done
swiftc -swift-version 5 -warnings-as-errors Sources/MediaLibrary.swift Sources/MediaAssociations.swift \
    Tests/MediaAssociationsTests.swift -o build/MediaAssociationsTests
build/MediaAssociationsTests
swiftc -swift-version 5 -warnings-as-errors Sources/MarkerColor.swift Sources/ClipMarkers.swift \
    Tests/ClipMarkersTests.swift -o build/ClipMarkersTests
build/ClipMarkersTests
./Tests/movie-rotation-matrix.sh
./Tests/MarkerClipExporter.sh
./Tests/thumbnail-smoke.sh
./Tests/engine-smoke.sh
./Tests/advanced-media-smoke.sh
./Tests/drop-integration.sh
