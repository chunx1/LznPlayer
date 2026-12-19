<p align="center"><img src="docs/Mark.png" width="88" alt="LznPlayer"></p>
<h1 align="center">LznPlayer</h1>
<p align="center">Watch your way.<br>macOS 14+ · Apple silicon and Intel · Simplified Chinese interface</p>

<p align="center"><a href="README.md">简体中文</a> · <a href="#build-on-macos">Build on macOS</a> · <a href="mailto:lznsupport@comprehensiveworld.store">Get support</a></p>

Compare the opening and closing shots of the same film in two tabs. Skim the next video in the playlist while the current one keeps playing. If the controls cover subtitles in the picture, drag them out of the way.

**Author** [chunx1](https://github.com/chunx1) · **Support** [lznsupport@comprehensiveworld.store](mailto:lznsupport@comprehensiveworld.store)

Open **LznPlayer → 关于 LznPlayer** or **帮助 → 联系作者** to copy the address or start an email. Include the app version, macOS version, chip and steps to reproduce the issue. Please omit private media and personal file paths.

## Getting started

| Action | Default control |
| --- | --- |
| Play now or add to the queue | Drop a file in the top or bottom half of the video |
| Pause or resume | Double-click the video or press Space |
| Compare two positions | Press ⌘T to duplicate the active tab |
| Preview another video | Press F6 and move the pointer over its thumbnail |
| Fine seek | Hold Shift while moving along the timeline |
| Undo a seek | Press ⌘Z |
| Step back or forward one frame | Press D or F |
| Copy the current frame | Press ⇧⌘C |
| Customize the mouse and keyboard | Press ⌘, or F5 |

## Build on macOS

Use Xcode with the macOS 26 SDK or later, system Python 3 and a compatible libmpv 2 build. The build reads libraries in `/Applications/IINA.app/Contents/Frameworks` by default. Set `IINA_FRAMEWORKS` to use another compatible directory. LznPlayer loads the copied libraries from its own application bundle.

```sh
./build.sh
open build/LznPlayer.app
```

To build both architectures, provide libraries for both arm64 and x86_64. The output is a separate app at `build/universal/LznPlayer.app`.

```sh
./build.sh --universal
/usr/bin/python3 Tools/check-universal.py
IINA_FRAMEWORKS="$PWD/build/universal/LznPlayer.app/Contents/Frameworks" ./Tests/check.sh
```

The playback tests need ffmpeg, a graphical session and hardware H.264 decoding. See the [Chinese guide](README.md) for the full list of controls and test coverage.

## Local test image

Version 0.8.8 (build 18) uses ad hoc signing and has no Apple notarization ticket. Its Intel slice has passed static inspection. Playback tests were run on Apple silicon. The installer stays local.

Use Python 3.11 or later for the packaging environment.

```sh
python3 -m venv build/dmg-tools
build/dmg-tools/bin/python -m pip install -r Tools/dmg-requirements.txt
./Tools/package-test.sh
```

The script checks the mounted app and writes a DMG and a SHA-256 checksum to `build/packages/`. See [dependency and distribution notes](docs/DISTRIBUTION.md) before sharing a build.
