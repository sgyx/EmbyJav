# 踩坑档案

> 类别：conventions · 更新：2026-10-28 · 状态：持续追加

每条都是**真实发生过**的问题，带日期、现象、根因、结论。遇到构建、网络、环境类问题先查这里。

---

## [2026-10-26] 客户端登录 Emby 返回空的 502

**现象**

Mac 上的客户端用 Tailscale 地址登录，报 502，响应体为空。浏览器能打开同一个地址。

**根因**

本机设了环境变量 `HTTP_PROXY=127.0.0.1:7890`，Dart 的 `HttpClient` 默认会用它。代理转发不了 Tailscale 的 `100.x.x.x` 地址，返回空的 502。

**结论**

`EmbyClient` 里用 `IOClient(HttpClient()..findProxy = (_) => 'DIRECT')`，所有 Emby 请求直连。

2026-10-28 补充：封面、头像用的是 `Image.network`，它自己建 HttpClient，不经过 `EmbyClient`，照样读环境变量里的代理，表现为部分图片偶发 502（日志里 `NetworkImageLoadException … statusCode: 502`）。`main.dart` 里加了 `HttpOverrides.global`（`_DirectHttpOverrides`），让整个 App 的 HttpClient 都直连。以后要访问外网（如 Gfriends 头像）时，那一处单独配代理。
（之后图片改由 `emby/image_cache.dart` 自己下载并落盘，它的 HttpClient 也显式设了直连。）
`client/test/login_check_test.dart` 用不存在的账号登录，期望 401 而不是 502，可以随时复查。

---

## [2026-10-26] `~/flutter` 太老，编不了本项目

**现象**

本机 `~/flutter` 是 3.13.1（2023 年 8 月），Xcode 27.1 / macOS 26.6 下编 macOS 应用不可靠，新版 media_kit 也要求更新的 Dart。

**结论**

另装 3.47.8 到 `~/flutter-sdks/flutter`（从官方中国镜像 `storage.flutter-io.cn` 下载），`~/flutter` 保持不动。
命令行一律写完整路径；Android Studio 的 Flutter SDK path 设成新目录。

---

## [2026-10-26] macOS 构建：CocoaPods 读不了 Swift Package Manager 引用

**现象**

新建的 Flutter 工程默认带 SPM 引用，本机 CocoaPods 1.12.1 解析失败。

**结论**

只对本项目关闭 SPM：`client/pubspec.yaml` 里 `flutter.config.enable-swift-package-manager: false`。
media_kit 的 macOS 插件走 CocoaPods，不受影响。没有全局升级 CocoaPods。

---

## [2026-10-26] Android 构建失败：缺 NDK 28.2，且 SDK 下载器连不上

**现象**

Android Studio 里运行到小米 15 Pro（Android 16），`Gradle task assembleDebug failed`。

**根因**

1. media_kit 的 Android 库要求 NDK **28.2.13676358**，本机只有 21.1 和 28.0。另外还缺 CMake 3.22.1。
2. Gradle 尝试自动下载，但 `sdkmanager` 不走系统代理，报 `Failed to download any source lists`。
3. 本机 `cmdline-tools` 是 19.0-alpha01，太老，读不了新的 SDK 列表格式。

**结论**

从带代理的命令行跑一次构建，NDK 28.2 和 CMake 3.22.1 会被自动装上。首次构建约 23 分钟（主要是下载）。
一劳永逸的做法：Android Studio 里设 HTTP Proxy 为 `127.0.0.1:7890`，并在 SDK Tools 里把 Command-line Tools 升到最新。

---

## [2026-10-26] 小米手机日志里大量 `Wth2:WeatherContentProvider`

**现象**

`flutter run` 到小米手机时，日志刷满 `I/flutter … Wth2:WeatherContentProvider`、`hyper_messenger.cc`。

**根因**

小米系统自带的天气小部件也是 Flutter 写的，日志打到同一个 tag 下。**和本项目无关**，忽略即可。

---

## [2026-10-26] 播放慢、拖动卡，但不是播放器的问题

**现象**

在办公网络下通过 Tailscale 播放，起播慢、拖动卡。

**根因**

本机网络是严格 NAT（`MappingVariesByDestIP: true`），Tailscale 打不通直连，走旧金山 DERP 中转，延迟约 330 ms，带宽有限。

**结论**

这种环境下只验证「能不能用」（登录、列表、起播、进度上报、Infuse 续播），用小文件；流畅度回家在内网测。
手机上还要注意：Android 只能同时开一个 VPN，开着 Clash 等代理时 Tailscale 连不上。

---

## [2026-10-26] 补完 tvshow.nfo 后，Emby 搜索搜不到 `dsvr-047`

**现象**

`dsvr-047` 补资料后在 Emby 里刷新元数据，资料都显示了，但搜索框搜不到。

**根因**

推测是搜索索引还没更新（按路径能查到条目，名称也是 `DSVR-047`）。
**2026-10-30 更正**：不是索引，是「视频」库开着「从全局搜索中排除」（`ExcludeFromSearch=True`），用户在 Emby 网页端关掉后能搜到了。

**结论**

用 `tools/emby_find.py` 按路径查。客户端不依赖 Emby 的搜索。

---

## [2026-10-26] 关闭 NFO 写回：选项名字容易找错

**现象**

要关的是「NFO 写回」，Emby 中文界面里没有这个词。

**结论**

位置是媒体库设置里的「**元数据存储方式** → Nfo」，取消勾选。不要动「元数据读取器」，那个必须保持勾选，否则 Emby 不读本地 NFO。

---

## [2026-10-26] 标签被拼成一整条、出现 `精选?综合`

**现象**

刮削出的 NFO 里有 `<tag>スレンダー,主観,単体作品,巨尻</tag>`；另有 `精选?综合` 这样的乱码标签。

**根因**

- JavSP 配置 `custom_tags_fields: ['{genre}', ...]` 会把整个类型列表拼成一条标签。
- 乱码来自 JavSP 的类型翻译（原本是带中点的「精选・综合」）。

**结论**

`series_nfo.py` 的 `split_joined` 生成时拆回多条。P2 接入导入流程时改 JavSP 的这项配置从源头解决；乱码交给客户端的标签映射表。

---

## [2026-10-26] 文件夹名缺前导零，刮削结果匹配不上

**现象**

批量预览时 `PRDVR-44` 一直是「需刮削」，但刮削输出里有它。

**根因**

文件夹名少了一个 0，刮削出来的番号是 `PRDVR-044`。

**结论**

`series_nfo.code_key()` 比较番号时忽略数字部分的前导零。以后任何按番号匹配的逻辑都要这样做。

---

## [2026-10-26] zsh 里 `echo ====` 报错

**现象**

在本机 shell 里跑 `echo ====` 报 `(eval):1: === not found`。

**根因**

zsh 把以 `=` 开头的词当成 `=命令` 展开（等价于 `which`）。

**结论**

分隔线写 `echo '----'` 或加引号。

---

## [2026-10-28] Mac 上显示成手机布局

**现象**

P3-1 在 Mac 上打开，导航在底部（手机布局），而不是左侧导航栏。

**根因**

macOS 工程默认窗口只有 800×600 左右，而导航切换点最初写的是 840。

**结论**

切换点改为 Material 的「紧凑」宽度 600（`client/lib/ui/widgets.dart` 的 `navBreakpoint`）。以后调整布局切换点时，先按 Mac 默认窗口宽度试一下。

---

## [2026-10-28] 在家登录后到外面打开，一直报 SocketException 且没地方改地址

**现象**

在家用内网地址（192.168.x.x）登录过，到外面要走 Tailscale（100.x.x.x），打开 App 一分多钟后显示
`ClientException with SocketException: Operation timed out … uri=http://100.72.…/Views`，只有「重试」，没有改地址的入口。
（这次实际原因是 Tailscale 到 NAS 的通道卡住了：`tailscale ping` 有回应，但 `--tsmp` / `--icmp` 不通；重连后恢复。但换地址的场景同样会走到这里。）

**结论**

- 网络层错误统一换成 `EmbyUnreachableException`，显示「连不上 Emby（主机）：连接超时」这类中文；建立连接 10 秒超时。
- 启动时连不上或令牌失效，直接回登录页并说明原因；令牌还在时只换地址不用重输密码；最近用过的地址点一下就能填上。设置页也有「更换地址」。
- 排查 Tailscale：`tailscale ping` 通而 `tailscale ping --tsmp` 不通，说明数据通道断了，先在 Mac 上重连 Tailscale，不行再在群晖套件中心重启 Tailscale。

---

## [2026-10-28] Windows 上播放只有声音、画面全黑

**现象**

Windows 版（本机直接用，不是远程桌面）点播放：有声音，画面全黑。mpv 日志：

```
[vo/libmpv] fatal: No render context set.
[cplayer] fatal: Error opening/initializing the selected video_out (--vo) device.
[libmpv_render/dxva2-egl] error: Failed to create EGL surface
```

**根因**

`PlaybackSession.controller`（`VideoController`）以前是 `late final`，要等播放页画出 `Video` 组件时才创建，那时 `player.open()` 已经调过了。
media_kit 只有在**已经建了** `VideoController` 时，`open` 才会等画面输出准备好；没建就直接加载文件，mpv 找不到画面输出，把视频轨关掉，只剩声音。
Mac 上碰巧来得及，Windows（尤其 Debug 版）来不及。

**结论**

- `VideoController` 在 `PlaybackSession` 构造时就建好，保证在 `open` 之前。
- `dxva2-egl: Failed to create EGL surface` 和 `Failed to create file cache` 修好后仍会出现，不影响播放（mpv 换别的硬解方式），不用管。
- 换硬解方式（`hwdec`）、关 GPU 加速都没用，排查时别往这个方向走。
- 本机装着 ToDesk、GameViewer 的虚拟显卡，和这个问题无关。


---

## [2026-10-28] Windows 上片库滑动、拖进度条「卡卡的」

**现象**

从 Android Studio 点运行（默认 Debug），片库上下滑、播放时拖进度条都觉得卡。

**实测**（`flutter drive` 连真实 Emby，内网，同一台 Windows，Iris Xe）

| | Debug | Profile（≈ Release） |
|---|---|---|
| 片库滚轮滑动，超过 16 ms 的帧 | 约 15%（构建最长 41 ms） | 0（构建最长 5 ms） |
| 拖动跳转后恢复播放 | — | 约 0.6–1 秒 |
| 方向键 ±10 秒 | — | 约 0.1–0.4 秒 |

**结论**

- 滑动卡是 **Debug 模式**造成的，代码没问题。看流畅度一律用 `flutter run --release`（或 `--profile`）或安装包。
- 跳转约 0.6–1 秒是精确跳转（先到前一个关键帧再解码到目标）的固定开销，和网络、解码方式无关：
  - 网络：随机位置首字节约 35 ms，4 MB 约 100 ms。
  - `hwdec` 设成 `no` / `d3d11va` / `auto-safe` / 默认（实际是 `d3d11va-copy`）耗时都一样；`cache-on-disk=no` 也一样。
  - `hr-seek=no`（只跳关键帧）不能用：这些片关键帧间隔长，落点会差好几秒。
- media_kit 自带的桌面进度条拖动时每移动一下就跳一次（`material_desktop.dart` 的 `onPointerMove`），实测连跳 20 次后松手只比单次跳转慢约 0.2 秒，不值得为此自己写进度条。

---

## [2026-10-29] Windows 上平面播放 8K VR 片，程序直接退出

**现象**

测试新播放页时，在 Windows（Iris Xe 核显）上平面播放 MDVR-439 第 1 段（8192×4096 HEVC）并拖到结尾，整个程序退出。日志：

```
[hevc] hardware accelerator failed to decode picture
Error initializing a QSV frame pool
ERR: SwapChain11.cpp … Could not create depthstencil surface for new swap chain … HRESULT: 0x8007000E（显存不足）
[FATAL:flutter/impeller/renderer/backend/gles/render_pass_gles.cc] Check failed
```

**根因**

显存被 8K 解码和画面输出用光后，Flutter 渲染引擎（Impeller）分配不到显存，引擎里的 FATAL 直接终止进程。
**Dart 代码接不住**，所以做不到「显存不够时提示」，只能在打开之前拦下。
之后单独放同一个文件（含拖动、反复全屏）9 次都没再崩溃，触发条件没复现，猜测和前面播过别的片、窗口尺寸变化有关（未确认）。

**实测**（2026-10-29，同一台电脑，播放 15 秒）

| 画面 | 解码 | 结果 |
|---|---|---|
| 3840×2160（普通 4K） | 硬解 | 正常，几乎不掉帧 |
| 4096×2048（大部分 VR）H.264 / HEVC | 硬解 | 正常 |
| 4320×2160 H.264 | 软解（宽度超过硬解上限） | 掉 88 帧 |
| 5400×2700 VP9 | 硬解 | 掉 880 帧，像幻灯片 |
| 7680×3840 HEVC | 硬解 | 0.61 倍速 |
| 8192×4096 HEVC | 硬解 | 0.29 倍速 |

**结论**

- Windows 上画面超过 4096×2160 的片打开前就拦下（`PlaybackSession.maxVideoPixels`，宽高取自 Emby 的 PlaybackInfo），
  弹窗「这台电脑放不了这部片」后退出播放页；没开始播，不上报进度。被拦的都是本来就看不了的。
- 只限 Windows：崩溃只在这里出现过；Mac、安卓没测过，不拦。换了显卡更好的电脑想放开，改 `_windowsMaxPixels`。

---

## [2026-10-29] Windows 上第一次编安卓包，卡在下载 Gradle

**现象**

`flutter build apk` 停在 `Running Gradle task 'assembleRelease'...` 不动。Gradle 在下载 `gradle-9.3.1-all.zip`（约 235 MB），
直连 GitHub，每秒十几 KB，要下好几个小时。

**根因**

Gradle（包括下载 Gradle 本体的 wrapper）是 Java 程序，**不读 `HTTP_PROXY` 环境变量**，只认 Java 的代理参数。
本机的 Gradle 目录是 `GRADLE_USER_HOME=D:\gradle-home`，不在用户目录下。

**结论**

- 编译时用 `JAVA_TOOL_OPTIONS` 给所有 Java 进程临时加代理（只对这次命令生效，不改电脑设置），端口按本机代理填：

  ```bash
  export JAVA_TOOL_OPTIONS="-Dhttp.proxyHost=127.0.0.1 -Dhttp.proxyPort=7897 -Dhttps.proxyHost=127.0.0.1 -Dhttps.proxyPort=7897 -Dhttp.nonProxyHosts=localhost|127.*|192.168.*"
  flutter build apk --release --target-platform android-arm64
  ```

- 已经卡住时：停掉编译，用 `curl --proxy` 把 zip 下到 `D:\gradle-home\wrapper\dists\gradle-9.3.1-all\<哈希目录>\`，删掉 `.part`，再编。
- 加了代理后 NDK 28.2、CMake 3.22.1 自动下载安装，整个第一次编译约 11 分钟。Quest 只要 `android-arm64`，少编两种架构。


---

## [2026-10-28] PowerShell 里直接运行导入工具：立即返回、没有输出、什么都没做

**现象**

`$x = & $TOOL --settings $S import` 马上返回，`$x` 是空的；过一会儿看，文件一个没动、也没留下批次。

**根因**

当时 `embyjav-tool.exe` 打包成 Windows GUI 子系统程序，为了避免客户端调用时闪出控制台。PowerShell 对这类程序的等待和输出捕获行为跟控制台工具不同。那次后台没有导入的直接原因未确认。

**结论**

当时的用法是显式接管道或用 `Start-Process -Wait -RedirectStandardOutput`。2026-11-27 用户又遇到「检查新片」的进度写入和异常处理分别在 stdout、stderr 报 `OSError: [Errno 22] Invalid argument`。PyInstaller 的 GUI 启动器不会初始化 Python 标准流，旧代码按文件描述符重新打开，无法保证读到可用的管道。工具现改用控制台子系统，Dart 负责以 `CREATE_NO_WINDOW` 启动并重定向标准流。PowerShell 中可直接运行 `& $TOOL --settings $S status`，Windows CI 在打包后运行实际工具检查管道输出。

---

## [2026-10-28] Windows PowerShell 5.1 写的 JSON 导入工具读不了：`Unexpected UTF-8 BOM`

**现象**

用 `Out-File -Encoding utf8` 写的请求文件、设置文件，导入工具报 `Unexpected UTF-8 BOM`。

**根因**

Windows PowerShell 5.1 的 `utf8` 是带 BOM 的（PowerShell 7 才默认不带）。

**结论**

`backend/cli.py` 的 `_read_json` 改用 `utf-8-sig` 读，带不带 BOM 都行。客户端自己写的文件本来就不带 BOM。

---

## [2026-10-28] 代理写成 `https://127.0.0.1:7897`，刮削报「10 个站点都没找到这部片」

**现象**

界面导入时每部都失败，提示「10 个站点都没找到」，stderr 里一行日志都没有；命令行用 `http://` 就全部成功。
同一个代理给补演员头像用却是好的。

**根因**

Clash 这类本地代理软件是 HTTP 代理。Python 的 requests 看到 `https://` 会先和代理建 TLS 连接，全部失败；
JavSP 把网络错误当作 debug 日志、重试完就算「没抓到」。客户端补头像的 `proxyRule` 只取主机和端口，所以不受影响。

**结论**

- 代理不再要求写协议（用户 2026-10-28 定）：客户端存成 `127.0.0.1:7897`（`normalizeProxy`），导入工具读的时候补 `http://`、
  把 `https://` 改成 `http://`（`backend/importer/service.py` 的 `normalize_proxy`），旧的设置文件也能用。
- `backend/javsp/scrape.py` 把连不上的站点单独记下，过半连不上就报「刮削网站大多连不上…请检查代理」，日志里也会有一行警告。

---

## [2026-10-28] 程序改名后，Windows 上要重新登录、设置都没了

**现象**

装了改名后的 `EmbyJav.exe`，打开要重新登录，导入设置也是空的。

**根因**

path_provider 在 Windows 上的目录是 `%APPDATA%\<CompanyName>\<ProductName>`。`Runner.rc` 的 ProductName 从 `localemby` 改成 `EmbyJav`，
目录就从 `com.localemby\localemby` 变成 `com.localemby\EmbyJav`；SharedPreferences（登录信息、导入设置）也存在这里。

**结论**

`client/lib/data_dir_migration.dart` 在第一次读 SharedPreferences 之前，把旧目录里新目录没有的东西搬过去（同盘改名，瞬间完成），缓存目录也一样。
新目录里已有的不覆盖。以后改 `Runner.rc` 的 CompanyName / ProductName 都要想到这一点。

---

## [2026-12-04] Quest 关追踪时头显朝向正常，片库或播放界面仍偏下

**现象**

关追踪平躺长按 Meta 会触发重置，片库、播放画面和控制条仍可能一起偏低。重置后日志可以显示 0°，两秒内也可以没有位姿突变。

**根因**

此 Quest 3 会话里，Spatial SDK 的观看者位姿和头实体都报告零平移，同一 `LOCAL_FLOOR` 空间的 OpenXR 双眼视图却有约 1.4 米的有效高度。俯仰计算正确时，沿着零高度的原点摆放仍会偏低。`0x7` 的位置有效位已设置，位置正在追踪位未设置，运行时的眼位仍可用于布局。

**排查与修复**

先把录屏、持久化日志、会话状态对上，再比较渲染双眼位置、朝向、有效位和 SDK 位姿。尤其在 `FOCUSED` 刚恢复或 ADB 冷启动时，等待有效渲染帧并记录是否回退。坐、躺或重置时的俯仰都要按所在参考空间解释。用同一双眼位姿修正片库、播放画面与控制条，分别验证直接进入、显式重置、叫出控制条和关闭追踪后恢复。此次日志与此前尝试的复盘见 `docs/client/quest_vr_app.md`，验收记录见 `docs/Quest沉浸应用实测.md` 第 8 节。
