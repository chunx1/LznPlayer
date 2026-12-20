<p align="center"><img src="docs/Mark.png" width="88" alt="LznPlayer"></p>
<h1 align="center">LznPlayer</h1>
<p align="center">Watch your way.<br>macOS 14+ · Apple silicon and Intel · Simplified Chinese interface</p>

<p align="center"><a href="README.md">简体中文</a> · <a href="#build-on-macos">Build on macOS</a> · <a href="mailto:lznsupport@comprehensiveworld.store">Get support</a></p>

Compare the opening and closing shots of the same film in two tabs. Skim the next video in the playlist while the current one keeps playing. If the controls cover subtitles in the picture, drag them out of the way.

**Author** [chunx1](https://github.com/chunx1) · **Support** [lznsupport@comprehensiveworld.store](mailto:lznsupport@comprehensiveworld.store)

Press **⌥⌘I**, choose **帮助 → 在 GitHub 提交反馈…** or use the video context menu to [open an Issue](https://github.com/chunx1/LznPlayer/issues/new). The browser opens a draft with the app version. No media path, history or logs are attached. You review and submit it on GitHub. While the repository is private, people without access can use email instead.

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

Use Xcode with the macOS 26 SDK or later, system Python 3 and a compatible libmpv 2 build. The build reads libraries in `/Applications/IINA.app/Contents/Frameworks` by default. Set `IINA_FRAMEWORKS` to use another compatible directory. LznPlayer loads the copied libraries from its own application bundle.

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

Version 0.8.14 (build 24) uses ad hoc signing and has no Apple notarization ticket. Its Intel slice has passed static inspection. Playback tests were run on Apple silicon. The installer stays local.

Use Python 3.11 or later for the packaging environment.

```sh
python3 -m venv build/dmg-tools
build/dmg-tools/bin/python -m pip install -r Tools/dmg-requirements.txt
./Tools/package-test.sh --all
```

Each image is mounted, checked and saved with its SHA-256 file in `build/packages/0.8.14-24/`. For one image, replace `--all` with `--universal` (the default), `--arm64` or `--x86_64`. See [dependency and distribution notes](docs/DISTRIBUTION.md) before sharing a build.
