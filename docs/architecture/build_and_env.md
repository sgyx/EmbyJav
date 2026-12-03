# 构建环境与网络

> 类别：architecture · 更新：2026-11-27 · 状态：macOS、Android 已跑通；Quest 的 Spatial SDK 0.15.0 待真机验证

## 版本矩阵

| 项 | 取值 | 出处 |
|----|------|------|
| Flutter SDK | 3.47.8（stable），装在 `~/flutter-sdks/flutter` | `client/README.md` |
| Dart 约束 | `^3.13.7` | `client/pubspec.yaml` |
| 播放器 | `media_kit` ^1.2.6、`media_kit_video` ^2.0.1、`media_kit_libs_video` ^1.0.7 | `client/pubspec.yaml` |
| 网络 / 存储 | `http` ^1.6.0、`shared_preferences` ^2.5.6 | `client/pubspec.yaml` |
| 界面巡检 | dev 依赖 `integration_test`（Flutter SDK 自带），只给 `client/integration_test/` 的截图巡检用 | `client/pubspec.yaml` |
| macOS 最低版本 | 12.0 | `client/macos/Podfile` |
| Android | compileSdk / minSdk / targetSdk / ndkVersion 全部跟随 Flutter 默认值；包名 `com.localemby.localemby` | `client/android/app/build.gradle.kts` |
| Android NDK | **28.2.13676358**（media_kit 要求），另需 CMake 3.22.1 | 见 `docs/conventions/pitfalls.md` |
| 工具脚本 | Python 3.9+，只用标准库 | `run_survey.bat` |
| Quest 试验播放器（`quest_player/`，独立安卓工程） | Meta Spatial SDK 0.15.0、AGP 8.11.1、Kotlin 2.1.0、Gradle 9.4.1、media3 1.4.1、NDK 28.2.13676358、CMake 3.22.1；compile / min / target SDK 34；只打 arm64；调试签名；包名 `com.localemby.vrplayer` | `quest_player/gradle/libs.versions.toml`、`quest_player/app/build.gradle.kts` |

## 三条必须知道的环境事实

1. **本机有两个 Flutter。** `~/flutter` 是 3.13.1（2023 年），编不了本项目，**也不要升级它**（可能有别的项目在用）。
   命令行用完整路径 `~/flutter-sdks/flutter/bin/flutter`；Android Studio 里把 Flutter SDK path 设成这个目录。
2. **本项目关闭了 Swift Package Manager**（`client/pubspec.yaml` 的 `flutter.config.enable-swift-package-manager: false`）。
   本机 CocoaPods 1.12.1 读不了 SPM 引用，而 media_kit 的 macOS 插件走 CocoaPods。
3. **本机设了 `HTTP_PROXY=127.0.0.1:7890`。** 这对两件事影响相反：
   - 客户端请求 Emby **必须绕开**代理（`EmbyClient._http` 和 `main.dart` 的 `HttpOverrides.global` 都设了 `findProxy = DIRECT`，后者管图片），否则 Tailscale 地址返回空的 502。
   - Android SDK / NDK / Gradle 依赖下载**需要**代理。命令行构建会继承环境变量能下；Android Studio 里要手动设
     HTTP Proxy（Settings → Appearance & Behavior → System Settings → HTTP Proxy → Manual，`127.0.0.1:7890`）。

## 平台网络权限

| 平台 | 配置 | 位置 |
|------|------|------|
| macOS | `com.apple.security.network.client` 已开（Debug 和 Release 都有） | `client/macos/Runner/*.entitlements` |
| Android | `INTERNET` 权限 + `usesCleartextTraffic="true"`（Emby 走 http） | `client/android/app/src/main/AndroidManifest.xml` |

## 网络环境

| 场景 | 地址 | 说明 |
|------|------|------|
| 外网 | Tailscale 的 `100.x.x.x:8096` | 真实地址只填在 App 登录页，**不写进仓库** |
| 内网 | NAS 的内网 IP | 同上 |
| Quest3 | 只在内网，不装 Tailscale | |

- 办公网络这类严格 NAT 下，Tailscale 打不通直连，会走 DERP 中转（实测旧金山中转，延迟约 330 ms）。
  **这时拖动卡、起播慢是网络问题，不代表播放器有问题**，流畅度要在家里内网测。
- Android 同一时间只能开一个 VPN：手机上开着 Clash 之类时，要先关掉再连 Tailscale。

## 常用命令

```bash
cd client
~/flutter-sdks/flutter/bin/flutter run -d macos
~/flutter-sdks/flutter/bin/flutter run -d <安卓设备 ID>     # flutter devices 查 ID
~/flutter-sdks/flutter/bin/flutter analyze
~/flutter-sdks/flutter/bin/flutter test
# 连真实 Emby 的直连检查（应得到 401，而不是代理返回的 502）
~/flutter-sdks/flutter/bin/flutter test test/login_check_test.dart --dart-define=EMBY=http://<地址>:8096

# 应用图标：换了 packaging/icons/src/ 的 1024 原图后重新生成各平台的图标文件（Mac、Windows .ico、安卓、Quest 播放器、界面字标）
swift packaging/icons/make_icons.swift    # 在仓库根目录跑

# Quest 试验播放器（Gradle 不读 HTTP_PROXY，要用 JAVA_TOOL_OPTIONS 走代理，见 pitfalls.md）
cd quest_player
echo "sdk.dir=$HOME/Library/Android/sdk" > local.properties    # 第一次
JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home" \
JAVA_TOOL_OPTIONS="-Dhttp.proxyHost=127.0.0.1 -Dhttp.proxyPort=7890 -Dhttps.proxyHost=127.0.0.1 -Dhttps.proxyPort=7890" \
./gradlew assembleRelease    # → app/build/outputs/apk/release/app-release.apk
```

Quest 构建需要通过 Android SDK Manager 安装上表的 NDK 和 CMake。OpenXR 头文件取自 [Khronos OpenXR SDK 1.1.53](https://github.com/KhronosGroup/OpenXR-SDK/tree/release-1.1.53/include/openxr)，随 Quest 工程提供。双眼视图模块复用 Spatial SDK 已加载的 OpenXR 会话。

## 怎么改 / 怎么新增

**加依赖：** 在 `client/` 下 `flutter pub add <包>`，用新 SDK 的 flutter。加完跑一遍 macOS 构建，
如果是带原生代码的插件，再跑一遍 Android 构建（NDK / CMake 版本可能被抬高）。

**升 Flutter SDK：** 装到 `~/flutter-sdks/` 下的新目录，不覆盖 `~/flutter`；同步改 `client/README.md` 和本篇版本矩阵。

## 约定与禁止事项

- ❌ 禁止去掉 `EmbyClient` 里的 `findProxy = DIRECT`，以及 `main.dart` 里的 `_DirectHttpOverrides`（封面、头像靠它直连）。
  原因：见上文第 3 条；而且 502 的报错看起来像 Emby 挂了，很难联想到代理。
- ❌ 禁止为了编过 macOS 而全局升级 CocoaPods 或打开 SPM，除非确认本机其他项目不受影响。
- ✅ 首次 Android 构建很慢（实测约 23 分钟，主要在下载 Gradle、Kotlin、NDK），在后台跑。

## 已知风险 / 待确认

见 `docs/QA_PENDING.md`。
