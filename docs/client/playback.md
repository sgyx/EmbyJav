# 播放与进度上报

> 类别：client · 更新：2026-10-29 · 状态：已实现并验证（2026-10-27：Mac、Android 播放、上报、Infuse 续播都通过）；2026-10-29 播放控制层改版，Windows 连真实 Emby 验证通过，安卓 / Quest 待实测；2026-10-29 加滑动手势（拖进度、亮度、音量），待安卓实测；普通片交给 DeoVR / Skybox 待 Quest 实测

核心目标：**在自研客户端看到一半，换到 Infuse 或 Emby 网页能接着看。** 观看记录只存在 Emby 里。

## 一图流

```
PlayerPage.initState
  └── client.item(id)                  取最新的 UserData（续播位置、是否已看完）
  └── PlaybackSession.open(item, fromStart:)
        ├── （构造时）VideoController(player)  必须在 open 之前建好，否则 Windows 黑屏
        ├── client.playbackInfo(id)    → PlaybackTicket（直传地址 + 会话 ID + 外挂字幕列表）
        ├── player.open(Media(url, start: 续播位置))
        ├── 时长加载出来后            → 自动挂一条外挂字幕（中文优先）
        ├── 监听 playing：
        │     首次变成 playing → reportStart（Playing）
        │     之后每次切换    → reportProgress（event = pause / unpause）
        ├── 每 10 秒          → reportProgress（event = timeupdate）
        ├── seek()            → reportProgress（event = timeupdate）
        └── 播放完 / 页面关闭 → stop() → reportStopped（Stopped）→ pause
```

代码：`client/lib/player/playback_session.dart`，界面：`client/lib/ui/player_page.dart`（会话生命周期、多段接着播、全屏）、
`player_controls.dart`（`PlayerView`：画面 + 自己画的控制层）、`player_prefs.dart`（字幕样式、音量偏好、自绘字幕）。

## 播放页（2026-10-29 改版）

用户要「和主流播放器体验一致」。media_kit 自带控件太简单、调不了字幕样式，所以**不用自带控件**（`controls: NoVideoControls`）、**不用自带字幕**（`SubtitleViewConfiguration(visible: false)`），全部自己画。

| 区域 | 内容 |
|------|------|
| 顶栏 | 返回、番号；多段片下面一行「第 2 段 / 共 3 段」；上报失败时右边一个橙色云朵图标（点开看原因） |
| 进度条 | 已缓冲 / 已播放（香槟金）/ 悬停位置；悬停显示时间；**拖动只移滑块、松手才跳**；跳转后在位置追上之前一直显示目标位置 |
| 底栏 | 播放、±10 秒、下一段（多段片）、音量（桌面）、时间（点一下切换剩余时间）；右边倍速、字幕与音轨、画面与播放信息、全屏 |
| 面板 | 倍速 0.5–3x；字幕（关闭 / 外挂 / 内嵌）、字幕延迟（±0.1 秒）、字幕样式、音轨（多于一条时）；画面（适应 / 铺满）、播放信息（格式、分辨率、编码、硬解方式、最近上报）、快捷键说明 |
| 提示 | 续播时左下角「已从 12:34 继续播放 · 从头播放」7 秒；音量、倍速、快进等操作在上方提示一下 |
| 多段片 | 一段播完显示「5 秒后播放第 2 段」（取消 / 立即播放），倒数完自动播下一段；最后一段播完显示「重新播放 / 返回」 |

交互（`PlayerView` 的类注释里也有）：

- **鼠标**：移动显示控制栏，停 2.5 秒隐藏（暂停、开着面板、鼠标停在控制栏上时不隐藏），隐藏时光标也隐藏；单击画面暂停 / 继续（立即生效，第二下来了就撤回并切换全屏）；滚轮调音量。
- **触屏**：点一下显示 / 隐藏控制栏；双击左右三分之一快退 / 快进 10 秒，连点累加；双击中间暂停；长按 2 倍速，松开恢复。暂停、±10 秒在画面中间，底栏不重复。
- **滑动**（只认手指，鼠标拖动不算；2026-10-29 用户要的）：左右滑拖进度，画面中间显示目标时间和差多少，松手才跳；滑满一屏宽 = 3 分钟（`_swipeSeekSpan`，片短于 3 分钟时 = 片长），大跳用进度条。
  左半边上下滑调亮度、右半边上下滑调音量，滑过画面高度的七成从 0 到满；贴着上下边缘 40 起手的不接（那是拉通知栏 / 回桌面）。
  亮度只改播放页这个窗口（`AppPlatform.setBrightness`，安卓 `window.attributes.screenBrightness`，不改系统设置、不用申请权限），离开播放页还给系统；其他平台不支持，左半边上下滑不响应。音量是播放器音量（和滚轮、↑ ↓ 一样，松手时记进偏好），不是系统媒体音量。
- **键盘**：空格 / K 暂停，← → 10 秒（Shift 60 秒），↑ ↓ 音量，M 静音，F 全屏，Esc 关面板 / 退出全屏，C 字幕开关，[ ] 倍速，Z X 字幕延迟，N 下一段。
- **全屏**：用 media_kit 的 `defaultEnterNativeFullscreen`（桌面是窗口全屏，安卓是横屏沉浸），离开播放页时自动退出。

| 设计点 | 为什么 |
|------|------|
| 拖动进度条、左右滑都是松手才跳 | 一次精确跳转约 0.6–1 秒（`docs/conventions/pitfalls.md` 2026-10-28），自带控件边拖边跳，画面一直卡着 |
| 字幕自己画（`SubtitleOverlay`） | 要描边、阴影、底框、字号、颜色、高度；控制栏出现时字幕上移让开；字号按画面高度的 5% 算，窗口大小变了跟着缩放。ASS 的特效样式会丢（和以前一样，media_kit 只给文字） |
| 字幕样式、音量记在本机（`SessionStore.playerPrefs`） | 是这台设备的偏好，不是片库数据；退出登录保留 |
| 倍速、字幕延迟不记 | 倍速每次从 1.0 开始是主流习惯；每部片的字幕时间轴偏差不一样 |
| 多段片每段一个 `PlaybackSession` | 上一段先报 Stopped 再开下一段，Emby 里各段进度互不干扰；`onCompleted` 在报完 Stopped 之后才调 |
| 播完后再拖动不上报 | 会话已经报过 Stopped，再报 Progress 会让 Emby 以为又在播 |
| Windows 上超过 4096×2160 的片打开前拦下 | 8K 会把核显显存用光，Flutter 引擎直接终止程序（接不住）；这些片在这台电脑上本来也只有 0.3–0.6 倍速。`PlaybackSession.maxVideoPixels` 抛 `VideoTooLargeException`，播放页弹窗后退出（`pitfalls.md` 2026-10-29） |

## 续播起点

- `fromStart == true`（详情页的「从头播放」）或 `item.played == true`（已看完）→ 从头播。
- 否则从 `UserData.PlaybackPositionTicks` 开始；为 0 时不传 `start`。
- **进页面时重新取一次条目**（`client.item`），不用列表页传过来的旧数据，因为别的客户端可能刚更新过进度。

## 上报规则

| 事件 | 接口 | 条件 |
|------|------|------|
| 开始 | `Sessions/Playing` | 第一次进入 playing 状态时，只报一次 |
| 暂停 / 继续 | `Sessions/Playing/Progress` | `event` 为 `pause` / `unpause` |
| 定时 | 同上 | 每 `progressInterval`（10 秒），已开始且未停止 |
| 拖动 | 同上 | `seek()` 之后，`event` 为 `timeupdate` |
| 停止 | `Sessions/Playing/Stopped` | `stop()`：播放完成或页面 `dispose`。`_stopped` 保证只报一次 |

- 上报失败**不打断播放**：`_report` 吞掉异常，写进 `lastError`，底部状态条显示「上报失败：…」。
- `lastReported` / `lastReportedAt` 显示在「画面与播放信息」面板里，排查进度对不上时看。

## 字幕

- **外挂字幕**（视频旁边的同名 `.srt` 等）：直传播放时播放器看不到，`playbackInfo` 从 `MediaStreams` 里挑出 `IsExternal` 且是文本的字幕，拼成 Emby 字幕地址（`/Videos/{id}/{媒体源}/Subtitles/{序号}/Stream.{格式}`）。图形字幕（PGS）跳过。
- **自动加载**：等 `player.stream.duration` 第一次大于 0 再挂，太早挂会被播放器丢掉。优先中文（语言码或标题含「中」），其次 Emby 标记为默认的，否则第一条。
- **内嵌字幕**：视频文件里的轨道由 media_kit 自己识别；外挂字幕挂上后也会出现在轨道列表里，用标题前缀 `外挂：` 区分。
- **切换**：底栏字幕按钮 → 面板：关闭 / 外挂 / 内嵌；按 C 开关（关掉前用的是哪条，再按 C 恢复那条）。
- **延迟**：`PlaybackSession.setSubtitleDelay` 设 mpv 的 `sub-delay`（media_kit 没有这个接口，走 `NativePlayer.setProperty`）。
- `-C` 版大多是字幕烧在画面里，没有字幕轨道，菜单会显示「这部片没有字幕轨道」，这是正常的。

## Quest3 / VR（P3-3 已实现，待在 Quest 上实测）

- 2026-10-27 实测后定为 **DeoVR**，Skybox 作备选。测试记录见 `docs/Quest测试流程.md`。
- **VR 不做续播**：每次从头播，跳转成功就把作品在 Emby 里标记为已播放（`EmbyClient.markPlayed`，多段片标剧集，Emby 会把每段都标上）。

```
详情页「在 DeoVR 播放」（只在 Quest 上出现）
  → vr_actions.handOffVr：投影按标签判断（projectionOf，默认 180° 左右）
  → VrHandoff.playInDeoVr（player/vr_handoff.dart）
      ├─ 查 DeoVR 装没装（AppPlatform.isInstalled）
      ├─ 每段取一次 PlaybackInfo：直传地址（带扩展名 stream.mp4）、编码、高度、时长
      ├─ 在 127.0.0.1 的随机端口开 JSON 服务（只开一次，内容每次替换，路径前缀 /h{n} 每次不同）
      │    单段：/h{n}/part1.json      多段：/h{n}/all.json 片单 → 各段 part{i}.json
      ├─ AppPlatform.launch('deovr://http://127.0.0.1:{端口}/h{n}/…', package: DeoVR, clearTask: true)
      └─ markPlayed(作品)
分段列表里点某一段：只把那一段交给 DeoVR
「用 Skybox」：把第一段的直传地址用 VIEW + video/mp4 交给 Skybox，投影要在 Skybox 里手动选
```

| 设计点 | 为什么 |
|---|---|
| JSON 由客户端自己在本机回环地址上提供 | DeoVR 只认 `deovr://<JSON 地址>`；Quest 上没有别的服务，同一台设备上的应用都能访问 127.0.0.1 |
| JSON 服务常开、内容替换 | DeoVR 被唤起后十几秒才读 JSON；片单切段时还会再读各段的 JSON |
| `FLAG_ACTIVITY_CLEAR_TASK` | 实测 DeoVR 运行中不响应新的跳转；清掉它的任务栈让它重新启动 |
| 视频地址直接指向 Emby | DeoVR 自己从 Emby 拉流，客户端不转发视频 |

- 系统能力在 `client/lib/platform.dart`（Dart）和 `client/android/app/src/main/kotlin/com/localemby/localemby/MainActivity.kt`（Kotlin，方法通道 `embyjav/platform`）：
  `deviceInfo`（认 Quest）、`isInstalled`、`launch`。没引第三方插件。`AndroidManifest.xml` 的 `<queries>` 声明了两个播放器的包名（Android 11 起不声明就查不到）。
- **还没在 Quest 上验证**的三点（`docs/QA_PENDING.md`）：客户端退到后台后 DeoVR 还能不能读到本机 JSON；`CLEAR_TASK` 能不能让运行中的 DeoVR 重新读新 JSON；Quest 识别是否准确。
- 手机、电脑上播 VR 片会持续掉帧（8K HEVC），不作为主要场景：详情页只给「在本机播放（平面）」，并提示去 Quest 看。

### 普通片交给 DeoVR / Skybox（2026-10-29，待在 Quest 上实测）

用户 2026-10-29 定：Quest 上普通片的详情页同时有「直接播放（继续 / 从头）」「在 DeoVR 播放」「用 Skybox」，只在 Quest 上出现。
同一天又加了「用 4XVR」（VR 片、普通片都有），做法和 Skybox 一样，只是地址的文件名带投影标记（`SIVR-003_180_LR.mp4`），4XVR 按文件名认投影；当晚实测 180° 左右认对了（`docs/client/quest_players.md`「实测结果和方向」）。

| 规则 | 为什么 |
|---|---|
| 投影 `VrProjection.flat`：DeoVR JSON `is3d: false`、`screenType: flat`、`stereoMode: off` | `projectionOf` 对不是 VR 的作品返回平面。写法按 DeoVR JSON 格式推的，**要在 Quest 上看一眼是不是平面大屏** |
| **不标已看**（`markPlayedId: null`） | 那边不回报进度；标了已看会把 Infuse 那边的续播位置清零。普通片的续播靠 App 里直接播放 |
| 多段片交给 DeoVR 传整个片单；交给 Skybox 传续播目标那一段 | 和 VR 片一样；Skybox 一次只能放一段 |
| Skybox 照旧用 `VIEW` + `video/mp4` | 普通片应该能直接放，**要实测它会不会按 VR 片显示** |

代码：`work_detail_page.dart` 的 `_withQuestPlayers`、`vr_actions.dart` 的 `handOffVr`。

### 其他 Quest 播放器、自己做 VR 播放

调研结果（2026-10-29，没实测）在 `docs/client/quest_players.md`。概括：没有现成播放器能同时被我们拉起、多段连播、把位置报回 Emby；
DeoVR 的 Remote Control API（TCP 23554）能拿回位置；自己做推荐 Meta Spatial SDK。

## 怎么改 / 怎么新增

- **改上报间隔**：只改 `PlaybackSession.progressInterval`。间隔太长会让「换设备接着看」差出一大截；太短会刷 Emby 日志。
- **切音轨**：已有（`PlaybackSession.audioTracks` / `selectAudio`），多于一条音轨时字幕面板里出现。新的播放能力加在 `PlaybackSession`，界面只调用。
- **加快捷键**：`_PlayerViewState._onKey`，同时更新设置面板里的快捷键说明和上面的列表。
- **切版本**：同番号的版本是不同的 Emby 条目，由详情页选版本后用对应条目的 ID 打开 `PlayerPage`，不在播放器里切。
- **多段片**：详情页把各段按顺序传给 `PlayerPage(parts:, index:)`；单段片是一项。
- **加「标记已看 / 未看」**：走 Emby 的 `UserPlayedItems` 接口，加到 `EmbyClient`，不要在本地记。

## 约定与禁止事项

- ❌ 禁止在本地保存播放进度。原因：Emby 是唯一数据源，本地存一份必然和 Infuse 对不上。
- ❌ 禁止把 `PlaybackSession.controller`（`VideoController`）改回用到时才创建。原因：它必须在 `player.open()` 之前建好，media_kit 才会等画面输出准备完再加载文件；晚建的话 Windows 上只有声音、黑屏（`pitfalls.md` 2026-10-28）。
- ❌ 禁止去掉 `stop()` 里的 `_stopped` 防重入。原因：播放完成和页面关闭都会调 `stop()`，防重入保证一次播放会话只报一次 Stopped。
- ❌ 禁止把直传换成 Emby 转码地址。原因：Emby 没有 Premiere，不能硬件转码；方案定的是客户端直接播放原始文件、不依赖转码（`docs/方案.md` 第 7 节）。
- ✅ 验证播放流畅度要在内网测。原因：Tailscale 走中转时慢，不代表播放器有问题（`docs/architecture/build_and_env.md`）。

## 已知风险 / 待确认

见 `docs/QA_PENDING.md`。
