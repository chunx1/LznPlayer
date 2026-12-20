<p align="center"><img src="docs/Mark.png" width="88" alt="LznPlayer"></p>
<h1 align="center">LznPlayer</h1>
<p align="center"><strong>Watch your way.</strong><br>An open-source local media player for Mac · macOS 14 or later · Simplified Chinese interface</p>

<p align="center"><a href="https://github.com/chunx1/LznPlayer/releases/latest">Download</a> · <a href="#getting-started">Controls</a> · <a href="https://github.com/chunx1/LznPlayer/issues/new">Send feedback</a> · <a href="#build-on-macos">Build on macOS</a> · <a href="README.md">简体中文</a></p>

Keep the controls you like when you switch to a Mac. Double-click to play, scroll to adjust the volume, or assign your own shortcuts and mouse buttons.

- **Find what to watch next.** Resize playlist thumbnails and skim another film without interrupting playback. Press ⌘Z to undo a jump.
- **Keep two places in one film.** Press ⌘T to open a second tab. Compare the opening and closing shots without losing your place.
- **Follow the dialogue.** View two subtitle tracks, boost voices, loop a line or switch to picture in picture. Drag the controls away from the subtitles and double-click the handle to return them.
- **Keep a shot or a scene.** Step through frames and save a still with or without subtitles. Press B twice to mark a clip. Organize clips by color and export individual MP4 files with matching Finder tags.

## Download and install

Check **Apple menu → About This Mac**. Pick one installer. All three include the playback engine and work without a separate copy of IINA or FFmpeg.

| Mac | Download 0.8.14 (build 25) |
| --- | --- |
| Unsure, or using both kinds of Mac | [Universal](https://github.com/chunx1/LznPlayer/releases/download/v0.8.14/LznPlayer-0.8.14-25-Universal.dmg) |
| Apple M series | [Apple silicon · arm64](https://github.com/chunx1/LznPlayer/releases/download/v0.8.14/LznPlayer-0.8.14-25-AppleSilicon-arm64.dmg) |
| Intel processor | [Intel · x86_64](https://github.com/chunx1/LznPlayer/releases/download/v0.8.14/LznPlayer-0.8.14-25-Intel-x86_64.dmg) |

Quit any previous version. Open the DMG, drag LznPlayer into Applications, eject the disk image and launch the app from Applications.

> **First launch.** This build is ad hoc signed. It has no Developer ID signature or Apple notarization. macOS may block the first launch. Verify the download source and [SHA-256 checksum](https://github.com/chunx1/LznPlayer/releases/download/v0.8.14/SHA256SUMS.txt). If you trust this copy, see [Apple's instructions](https://support.apple.com/en-us/102445) for Open Anyway under System Settings → Privacy & Security. Stop if the checksum differs or macOS reports damage or malware. Playback was tested on Apple silicon. The Intel build passed architecture and dependency checks but has not been tested on Intel hardware.

## Feedback and license

**Author** [chunx1](https://github.com/chunx1) · **Support** [lznsupport@comprehensiveworld.store](mailto:lznsupport@comprehensiveworld.store)

LznPlayer is released under [GPL-3.0-only](LICENSE). It uses libmpv under GPL version 2 or later and FFmpeg libraries under LGPL version 2.1 or later. Third-party components retain their own licenses. See the [distribution notes and corresponding source](docs/DISTRIBUTION.md).

Press **⌥⌘I**, choose **帮助 → 在 GitHub 提交反馈…** or use the video context menu to [open an Issue](https://github.com/chunx1/LznPlayer/issues/new). The browser opens a draft with the app version. No media path, history or logs are attached. You review and submit it on GitHub. Issues are public. For private reports, please use email.

Open **LznPlayer → 关于 LznPlayer** or **帮助 → 联系作者** to copy the address or start an email. Include the app version, macOS version, chip and steps to reproduce the issue. Please omit private media and personal file paths.

## Getting started

| Action | Default control |
| --- | --- |
| Play now or add to the queue | Drop a file in the top or bottom half of the video |
| Pause or resume | Double-click the video or press Space |
| Move the controls | Drag the small handle at the bottom of the bar. Double-click it to glide back to the bottom center. Grab it again to interrupt the glide. Reduce Motion makes the reset immediate. |
| Compare two positions | Press ⌘T to duplicate the active tab |
| Preview another video | Press F6 and move the pointer over its thumbnail |
| Preview the timeline | Hover over the seek bar. The preview stays just above it, in front of subtitles, even when the text changes. |
| Fine seek | Hold Shift while moving along the timeline |
| Undo a seek | Press ⌘Z |
| Step back or forward one frame | Press D or F |
| Mark a clip | Press B at the start, then B at the end. Press ⇧B to toggle the Markers tab. |
| Copy the current frame | Press ⇧⌘C |
| Customize the mouse and keyboard | Press ⌘, or F5 |

## Mark and export clips

Hover over the bookmark on the playback bar. Move up to the switch that appears above it and turn it off for a clear timeline. Hover over the outlined bookmark to turn it back on. You can also use **视频 → 启用片段标记**. The switch is on by default and remembers your choice across videos and launches. Turning it off hides the dots and ranges and disables new marks from the bookmark, **B** and the Markers tab’s plus button. Existing clips remain available for review and export. Turn the switch back on to resume an unfinished clip.

1. Open a local video. Click the colored bookmark between Loop and Speed or press **B**. An overlay shows the start time. Play, seek or step forward to find the end.
2. Click again. LznPlayer shows the duration and selects the new clip in **标记** (Markers), next to **播放列表** (Playlist). Each pair of clicks defines a separate clip.
3. Click a clip to jump to its start. Double-click to edit the title, color or times. Right-click the bookmark to change color or cancel an unfinished clip. The sidebar also offers individual color controls and a filter.
4. Click **导出…** to choose a destination. LznPlayer tries to create and select a folder named **标记** beside the original video. Choose another folder if you prefer. Canceling may leave the empty folder. Export All and Export Filtered create one file per completed clip. A number is added if a name is already in use.

Clips are re-encoded as MP4 files using the source’s default audio track. Player subtitles and visual effects are excluded. LznPlayer leaves the original untouched and applies the selected Finder color tag to each output. It keeps the clip and displays a warning if the volume does not support tags.

Markers are stored locally by file path, separately from playback history. Private queues keep their markers in memory only. Deleting a marker leaves exported files intact.

## Set LznPlayer as the default

Press **⌥⌘,** (Option–Command–Comma), or choose **操作设置 → 默认播放器…**. You can also select **默认播放器** in the **进阶设置** sidebar.

The list shows the current app for each format. Set LznPlayer as the default for video or audio in one click, or check individual formats.

Use **Left** and **Right** to switch between video and audio, **Up** and **Down** to move through the list, and **Space** to toggle a checkbox. Press **⌘A** to select all available formats in the current category, or press it again to clear the selection. Press **⌘Return** to apply.

Opening the page or checking a box leaves your defaults unchanged. When you apply changes, macOS may ask for confirmation for each file type. Extensions that share a system file type are grouped together. LznPlayer skips ambiguous types and leaves subtitles and folders alone.

## Build on macOS

Use Xcode with the macOS 26 SDK or later, system Python 3 and libmpv 2. Follow the [runtime rebuild instructions](docs/DISTRIBUTION.md) to set `IINA_FRAMEWORKS` to the compiled library directory. For local testing only, the build also accepts compatible libraries from an installed IINA when this variable is unset. Public builds use the source-built runtime.

```sh
./build.sh
open build/LznPlayer.app
```

Choose one build. Use Universal if you are unsure which chip your Mac has. All three require macOS 14 or later and share the same settings. Each specialized build contains only the selected architecture, including its bundled libraries.

| Mac | Build command | Result |
| --- | --- | --- |
| Both Apple silicon and Intel | `./build.sh --universal` | `build/universal/LznPlayer.app` |
| Apple silicon only | `./build.sh --arm64` | `build/arm64/LznPlayer.app` |
| Intel only | `./build.sh --x86_64` | `build/x86_64/LznPlayer.app` |

For example, build and verify Universal with libraries for both targets.

```sh
./build.sh --universal
/usr/bin/python3 Tools/check-universal.py
IINA_FRAMEWORKS="$PWD/build/universal/LznPlayer.app/Contents/Frameworks" ./Tests/check.sh
```

The playback tests need ffmpeg, a graphical session and hardware H.264 decoding. See the [Chinese guide](README.md) for the full list of controls and test coverage.

## Local test image

The following commands create local test images. For release packaging with notices, see [distribution notes](docs/DISTRIBUTION.md).

Use Python 3.11 or later for the packaging environment.

```sh
python3 -m venv build/dmg-tools
build/dmg-tools/bin/python -m pip install -r Tools/dmg-requirements.txt
./Tools/package-test.sh --all
```

Each image is mounted, checked and saved with its SHA-256 file in `build/packages/0.8.14-25/`. For one image, replace `--all` with `--universal` (the default), `--arm64` or `--x86_64`. See [dependency and distribution notes](docs/DISTRIBUTION.md) before sharing a build.
