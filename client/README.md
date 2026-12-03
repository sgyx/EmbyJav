# localemby 客户端

Flutter + media_kit。当前是 P0 播放验证版：登录 Emby、列出媒体库作品、直传播放原始文件、上报进度。

## 目录

- `lib/emby/`：Emby 接口层（登录、片库、播放地址、进度上报）
- `lib/player/`：播放器层（media_kit 播放 + 按 Emby 约定上报进度）
- `lib/ui/`：浏览界面层（登录、片库、多段片、播放页）

## 环境

- Flutter SDK：`~/flutter-sdks/flutter`（3.47.8）。旧的 `~/flutter`（3.13.1）保留不动，不要用它构建本项目。
- 本项目关闭了 Swift Package Manager（`pubspec.yaml` 的 `flutter.config`），因为本机 CocoaPods 1.12.1 读不了 SPM 引用，而 media_kit 的 macOS 插件走 CocoaPods。
- Quest 沉浸播放器是独立的 `quest_player/` 工程，构建环境见 [架构与环境](../docs/architecture/build_and_env.md)。

## 命令行

```bash
~/flutter-sdks/flutter/bin/flutter run -d macos
```

## Android Studio

1. 打开 Android Studio → Open → 选择 `localemby/client` 文件夹。
2. Settings → Languages & Frameworks → Flutter → Flutter SDK path 填 `~/flutter-sdks/flutter` 的完整路径。
3. 顶部设备选 `macOS (desktop)`，点运行。
