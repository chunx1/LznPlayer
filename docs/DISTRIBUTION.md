# 构建与分发记录

LznPlayer 0.8.14（构建 24）用于内部测试。代码由 [chunx1](https://github.com/chunx1) 维护。当前私有仓库没有对外授予开源许可。发布前需要确定适用于项目代码的许可证，并核对第三方组件的许可、版权声明与对应源码。

## 构建输入

| 组件 | 本地测试使用的版本或来源 | 在项目中的作用 |
| --- | --- | --- |
| Swift、Objective-C、AppKit | Xcode 27.3，最低部署目标 macOS 14 | 播放窗口、交互、预览和设置 |
| libmpv | 0.38.0，来自本机 IINA 1.4.3 的 Frameworks | 视频播放、寻帧、缩略图和字幕 |
| FFmpeg | 同一目录内的 7.0.1 构建 | 音视频解码。当前的 libavcodec 和 libavutil 标明 GPL version 3 or later |
| dmgbuild | 版本锁定见 [dmg-requirements.txt](../Tools/dmg-requirements.txt) | 在构建机生成测试 DMG |

[BundleMPV.py](../Tools/BundleMPV.py) 按照架构追踪动态链接关系并复制依赖。当前样本中，Apple 芯片需要 69 个动态库，Intel 需要 71 个。Intel 还用到 `libgcc_s.1.1.dylib` 和 `libstdc++.6.dylib`。版本或库来源变更后应重新检查。仓库不包含这些动态库或 IINA 应用。

## 本地复核

1. 执行 [README 中的构建与检查](../README.md#本地构建与测试)。核对两个架构的最低系统版本、依赖和签名。
2. 运行 `./Tools/package-test.sh --all`。脚本会依次挂载三份只读镜像，检查「应用程序」链接、主程序架构、动态库与临时签名，并逐文件比较镜像里的应用和构建目录中的应用。
3. 在 `build/packages/0.8.14-24` 中运行 `shasum -a 256 -c *.dmg.sha256`，核对磁盘映像。
4. 在真实 Intel Mac 与最低支持系统上补测启动、硬件解码、字幕、缩略图、快捷键和升级后的偏好设置。现有标识 `local.motplayer.MotPlayer` 用于延续本机偏好设置，修改前应规划数据迁移。

## 对外提供下载之前

- 逐一记录随包分发的库、版本、来源、构建选项、版权与许可，并整理对应源码和重建方式。可参照 [mpv 的许可说明](https://github.com/mpv-player/mpv/blob/master/Copyright)、[FFmpeg 的许可说明](https://ffmpeg.org/legal.html) 和 [GPLv3 第 6 节](https://www.gnu.org/licenses/gpl-3.0.html#section6)。此文档只记录构建情况，不能替代完整的第三方声明。
- 当前构建使用临时签名，严格签名验证通过只说明本地完整性。若希望正常通过 Gatekeeper 分发检查，应准备 Developer ID 签名、强化运行时与 Apple 公证，核对嵌套代码签名与动态库加载，再到干净环境测试下载与首次启动。参见 [Apple 的分发签名文档](https://developer.apple.com/documentation/xcode/creating-distribution-signed-code-for-the-mac) 和 [软件公证文档](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)。
