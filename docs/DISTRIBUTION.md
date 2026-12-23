# LznPlayer 0.8.23 · 构建与分发 / Distribution

[下载安装包](https://github.com/chunx1/LznPlayer/releases/tag/v0.8.23) · [应用源码](https://github.com/chunx1/LznPlayer/archive/refs/tags/v0.8.23.tar.gz) · [第三方源码及重建脚本](https://github.com/chunx1/LznPlayer/releases/download/v0.8.23/LznPlayer-0.8.23-dependency-sources.tar.gz) · [SHA-256](https://github.com/chunx1/LznPlayer/releases/download/v0.8.23/SHA256SUMS.txt)

0.8.23 的公开版本为构建 34。最低系统版本为 macOS 14.0。通用版含 arm64 和 x86_64，两个专用版各只保留一种架构。三个版本均随包提供从源码编译的播放引擎，运行时不依赖 IINA、Homebrew 或外置 FFmpeg。

## 许可与源码 / License and source

LznPlayer © 2026 [chunx1](https://github.com/chunx1)。项目代码按 [GNU GPL 第 3 版](../LICENSE)（GPL-3.0-only）发布，不提供担保。随包的第三方组件保留各自版权和许可。请在「应用程序」里右键 LznPlayer，选择「显示包内容」，进入 `Contents/Resources` 查看 `LICENSE.txt` 和 `ThirdParty/`。

The application is licensed under GPL-3.0-only, without warranty. The source for build 34 is split between the [application source](https://github.com/chunx1/LznPlayer/tree/v0.8.23) and the [corresponding dependency sources](https://github.com/chunx1/LznPlayer/releases/download/v0.8.23/LznPlayer-0.8.23-dependency-sources.tar.gz). The latter includes the upstream archives, source URLs, checksums, notices, patches, and build scripts for the libraries in all three installers. The application uses libraries from the FFmpeg project licensed under LGPL version 2.1 or later.

| 组件 | 版本 | 用途与许可 |
| --- | --- | --- |
| [mpv](https://github.com/mpv-player/mpv/tree/v0.41.0) | 0.41.0 | libmpv 播放和渲染，GPL-2.0-or-later |
| [FFmpeg](https://ffmpeg.org/) | 7.1.6 | 动态链接的音视频库，LGPL-2.1-or-later。关闭网络、GPL 专用和 nonfree 组件 |
| [dav1d](https://code.videolan.org/videolan/dav1d) | 1.5.5 | AV1 软件解码，静态链接到 libavcodec，BSD-2-Clause |
| [libplacebo](https://code.videolan.org/videolan/libplacebo) | 7.351.0 | 图像处理，LGPL-2.1-or-later |
| [libass](https://github.com/libass/libass) | 0.17.5 | 字幕渲染，ISC |
| [FreeType](https://freetype.org/) | 2.14.3 | 字形渲染，FreeType License |
| [HarfBuzz](https://github.com/harfbuzz/harfbuzz) | 14.2.0 | 文本塑形，MIT 类许可，详见组件声明 |
| [FriBidi](https://github.com/fribidi/fribidi) | 1.0.16 | 双向文字，LGPL-2.1-or-later |

Portions of this software are copyright © 2026 The FreeType Project (https://freetype.org). All rights reserved. This software is based in part on the work of the Independent JPEG Group.

发行版不打包 IINA 的二进制文件。对 mpv 的修改位于依赖源码包的 `tools/mpv-*.patch`，包含关闭独立播放器的 Swift 剪贴板和媒体键桥接、显式链接 IOSurface，以及在软件截图前读取 VideoToolbox 硬件帧。完整声明与变更说明位于源码包的 `licenses/`。如下载有问题，请联系 [lznsupport@comprehensiveworld.store](mailto:lznsupport@comprehensiveworld.store)。

## 校验下载 / Verify a download

将要安装的 DMG 和同版 `SHA256SUMS.txt` 放在同一目录。在该目录打开终端，执行以下命令。专用版请将 `Universal.dmg` 换成 `AppleSilicon-arm64.dmg` 或 `Intel-x86_64.dmg`。输出应为对应文件名和 `OK`。

```sh
grep 'Universal.dmg$' SHA256SUMS.txt | shasum -a 256 -c -
```

校验值可帮助核对下载内容。此版本使用临时签名，未使用 Developer ID，未经过 Apple 公证。请从项目的 GitHub Releases 下载，按 [Apple 首次打开指引](https://support.apple.com/zh-cn/102445) 判断是否信任该副本。请保留系统的安全检查。

## 重建公开版本 / Rebuild

已使用 Apple 芯片 Mac、Xcode 27.3 和 Python 3.14 构建。下载上方两个源码压缩包，放到一个路径不含空格的空目录里。以下命令从这两个归档重建运行库，再生成通用、Apple 芯片和 Intel 安装包。首次安装构建工具需联网。可修改、重编并替换库，再重新签名。

Download both source archives into an empty directory with no spaces in its path. Use Xcode and Python 3.11 or later. The following builds both architectures and packages all three DMGs. You can change the libraries, rebuild and sign locally. Signatures, timestamps and disk image checksums may differ.

```sh
tar -xzf LznPlayer-0.8.23.tar.gz
tar -xzf LznPlayer-0.8.23-dependency-sources.tar.gz
cd LznPlayer-0.8.23-dependency-sources
bash rebuild.sh
export IINA_FRAMEWORKS="$PWD/Frameworks"
export LZN_LICENSES="$PWD/licenses"
cd ../LznPlayer-0.8.23
python3 -m venv build/dmg-tools
build/dmg-tools/bin/python -m pip install -r Tools/dmg-requirements.txt
LZN_RELEASE=1 ./Tools/package-test.sh --all
```

`IINA_FRAMEWORKS` 是沿用的变量名，这里指向刚构建的运行库。脚本会检查每个 DMG，挂载后逐文件比较应用，核对签名、最低部署版本、运行库和许可文件。安装包位于 `build/release/0.8.23-34/`。在有图形会话的 Mac 上另装 ffmpeg 作为测试工具后，可运行 `./Tests/check.sh`。

## 测试范围 / Test coverage

Apple 芯片上已验证视频硬解、字幕、预览、截图、片段导出、标签、播放控制和列表交互。Intel 版做了编译、架构、依赖和签名检查。尚未在 Intel 真机和 macOS 14 实机验证。

Playback was tested on Apple silicon. Intel hardware and macOS 14 remain untested. All three DMGs use ad hoc signing without Apple notarization.
