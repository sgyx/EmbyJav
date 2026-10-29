# Quest 播放方案调研：第三方播放器与自做 VR 播放

> 类别：client · 更新：2026-10-29 · 状态：调研结论，**没在 Quest 上实测**；用户定先验证 4XVR，不好再自己做

用户 2026-10-29 提出：DeoVR 除了多段片单都不好用，要把 Quest 上能用的播放器查一遍（不限于 4XVR、Moon VR、Pigasus、NEX 3D、HereSphere），
如果确定没有合适的，评估自己做沉浸式播放的难度和工作量。本篇是三路网上调研加交叉核对的结果。
现在的实现见 `docs/client/playback.md`「Quest3 / VR」。

---

## 一图流：我们要什么

| 需求 | 为什么 |
|---|---|
| 从 EmbyJav 里点一下就能在头显里播，播完回来 | 「一个程序做完所有流程」 |
| 播 Emby 直传地址（`…/stream.mp4?Static=true&api_key=…`），8K HEVC | 片子在 NAS 上，不转码（Emby 没有 Premiere） |
| 投影：180° 左右（大多数）、180° 上下、360°、鱼眼（少数）、平面 | 片库现状（`docs/emby/library_conventions.md`） |
| 多段片自动接下一段 | 多段片是 Emby 剧集，一段一集 |
| **把播放位置报回 Emby** | 硬约束 1：观看记录以 Emby 为准，Infuse 能接着看 |

没有一个现成方案同时满足后两条加第一条，这是本篇的核心结论。

---

## 第三方播放器

只列和「被别的 App 带地址拉起」相关的事实。✅ 有出处，❓ 只有推断或一面之词。

| 播放器 | 别的 App 能不能带地址拉起 | 投影怎么定 | 多段 | 位置能不能拿回来 |
|---|---|---|---|---|
| **DeoVR**（现在用的） | ✅ `deovr://<JSON 地址>` | ✅ JSON 字段 | ✅ JSON 片单 | ✅ **Remote Control API**（下面单独说）；JSON 里没有起始时间字段 |
| **SKYBOX**（免费） | ✅ 2.0.0 起能当「外部播放器」（[官方](https://skybox.xyz/support/New-Features-in-Quest-v2.0.0)）；❓ 带 `api_key` 查询参数的地址行不行没人写过 | ✅ 文件名 / 文件夹名关键字（`LR_180`、`TB_360`、`LR_180_FISHEYE`），没有就自动猜（[官方](https://skybox.xyz/support/How-to-Adjust-2D&3D&VR-Video-Formats)） | ❓ | ❌ 外部播放时没有；❓ 它还能当 DLNA 投屏接收端（实验功能，[官方](https://skybox.xyz/support/How-to-Cast-Videos-to-Your-Quest-Device-(Experimental-Feature))），理论上能轮询位置，没证实 |
| **4XVR** | ✅ 有证据：官方教程让 Stremio「用外部播放器」选 4XVR、ES 文件浏览器「打开方式」选 4XVR（[h-nd-335](https://www.4xvr.net/h-nd-335.html)、[h-nd-437](https://www.4xvr.net/h-nd-437.html)），教程要求先开着 4XVR；包名 `cn.vr4p.oculus4xvrplayerov` | ✅ 自动识别 | ❓ | ❓ 内置 Emby 客户端（官方教程标着「Vision Pro Only、仅局域网」，[h-nd-459](https://www.4xvr.net/h-nd-459.html)）回不回报进度没有任何资料 |
| **HereSphere**（约 30 美元） | ❌ 没有协议、没有 intent；只能在它的内置浏览器里手动输地址（以 `/heresphere` 或 `/deovr` 结尾按对应 API 读，[v0.7.2](https://heresphere.itch.io/heresphere-vr-video-player-quest-2/devlog/426164/update-v072-released)） | ✅ API 字段（`projection`、`stereo`、`lens`） | ❌ 开发者 2024-12 说没法加载外部片单（[itch](https://itch.io/t/4417209/external-playlists-on-heresphere)） | ✅ API 的 `eventServer` 收 open / play / pause / close 和 `time`（[stash-vr event.go](https://github.com/o-fl0w/stash-vr)）；没有起始时间字段，续播靠它自己本机记 |
| **Moon VR** | ❌ 没找到 | 文件名关键字 | ❓ | ❌ |
| **Pigasus** | ❌ 只能手动输入地址 | 文件名标签 | ❓ | ❌ |
| **NEX 3D**（2026-03 发布） | ❌ 没找到 | ❓ | ❓ | ❌ |
| VLC / mpv-android / Just+ Player | ✅ VIEW + 参数（[VLC](https://wiki.videolan.org/Android_Player_Intents/)、[mpv](http://mpv-android.github.io/mpv-android/intent.html)） | ❌ **只有平面**（VLC 的 360° 是在平面窗口里拖视角） | mpv 能开 m3u；MX 协议 `video_list` | ✅ 退出时返回 `position`（毫秒） |
| Bigscreen、Kodi（含 Kine）、Emby 官方安卓版、Vertex、Commedia、PLAY'A、JellyQuest 等 | ❌ 没找到 / 3D 不生效 / 只播本地文件 | — | — | — |

- **按文件名认投影的播放器对我们不管用**：Emby 直传地址的路径里没有 `_180_LR` 这类标记。要用就得让地址带上关键字（比如本机转一道），❓ 播放器认的是地址路径还是标题，要实测。
- 别的片库软件（XBVR、stash-vr）也不「拉起播放器」，都是在服务器上实现 DeoVR / HereSphere 的 Web API，让播放器自己来读片库（[XBVR](https://github.com/xbapps/xbvr)）。

### DeoVR Remote Control API（这次最有用的发现，已对照官方文档核实）

[DeoVR 文档第 8 节](https://deovr.com/app/doc)：

- 用户在 DeoVR 设置里打开一次「Enable remote control」；客户端连 DeoVR 所在设备的 **TCP 23554**。
- 每个包 = 4 字节长度 + UTF-8 JSON；长度 0 是心跳。DeoVR **每秒**发一次 `path`、`duration`、`currentTime`、`playerState`（播放 / 暂停）、`playbackSpeed`；客户端也要每秒发一次包，3 秒收不到就断开。
- 客户端能发 `path`（立刻打开新片）、`currentTime`（跳转）、`playbackSpeed`。
- **没有起始时间字段**：续播只能开播后再发一次 `currentTime`。

XBVR 就是这样从电脑上跟踪 DeoVR 播放的（[remote.go](https://github.com/xbapps/xbvr/blob/master/pkg/session/remote.go)）。
❓ 没人写过的：在 Quest 本机连 `127.0.0.1:23554` 行不行；DeoVR 在前台时，我们的 App 在后台能不能保持这个连接（Horizon OS 可能冻结后台应用，可能要前台服务）。

**用它能做到**：保留现在的 DeoVR 片单，加上「播放位置报回 Emby」和「从 Emby 的进度续播」。**做不到**：改善用户不喜欢的 DeoVR 本身。

---

## 自己做沉浸式播放

### 硬件上限

Quest 3 硬件解码最高 **8192×4096 / 60fps**（HEVC 或 AV1），Meta 建议 180° 3D 用 7680×3840 / 60（[Meta 媒体规格](https://developers.meta.com/vr/documentation/android-apps/media-requirements/)）。
片库里最高的片正好顶在上限。要清晰流畅，画面必须**直接交给系统合成层**，不能先贴到球面网格上再渲染；这也是专业播放器的做法（[Meta 论坛：改用合成层后 5K 从卡顿到稳定 90fps](https://communityforums.atmeta.com/discussions/SpatialSDK/360-video-streaming-performance-on-quest-2-and-quest-3/1272195)）。

### 路线对比

工作量按一个人加 AI 助手、第一次做 VR 估的，都是估计。

| 路线 | 8K 画质 | 和现有 App 怎么接 | 最小可用版 | 完整版 | 主要问题 |
|---|---|---|---|---|---|
| **① Meta Spatial SDK（Kotlin）** | ✅ `VideoSurfacePanelRegistration` 把 ExoPlayer 的画面直接交给合成层；现成的平面 / 180° / 360° 形状和左右 / 上下模式（[文档](https://developers.meta.com/vr/documentation/spatial-sdk/spatial-sdk-media-playback/)） | 同一个 APK 里加一个沉浸 Activity，从现在的方法通道启动；官方 HybridSample 就是 2D 面板 ↔ 沉浸来回切 | 5–8 天 | 再加 15–25 天 | SDK 还是 0.x（0.14.0，约每月一版）；官方示例用 AGP 8 + Kotlin 2.2，我们是 AGP 9.1 + Kotlin 2.4，可能合不上；要 Horizon OS v69+；鱼眼要自己做网格，8K 可能吃力 |
| ② 自己写 OpenXR（C++）+ MediaCodec | ✅ 和 ① 一样的合成层 | 同上 | 12–18 天 | 40–60 天 | 手柄射线、界面、生命周期全得自己写。只在 ① 卡死时考虑 |
| ③ Unity + Meta XR SDK + AVPro | ✅（AVPro Ultra 约 900 美元/席位） | 只能做独立 APK | 6–10 天 | 20–30 天 | 授权费；Unity 编辑器和 CI 都要另配 |
| ④ Godot 4 XR | ❓ 合成层能用，社区 ExoPlayer 插件有画面翻转问题 | 独立 APK | 8–12 天 | 25–35 天 | 最后还是要写 Kotlin ExoPlayer，等于 ① 加引擎胶水 |
| ⑤ Quest 浏览器 WebXR | ✅ 要用 WebXR Media Layers；8K 只支持 HEVC / AV1（[Meta 浏览器视频](https://developers.meta.com/vr/documentation/web/browser-video/)） | 打开一个网页；播完回不到 App | 3–5 天 | 12–20 天 | 要安全上下文（127.0.0.1 或 HTTPS）；上报进度要 Emby 返回 CORS 头（没查到，`curl -I -H 'Origin: http://x'` 一试便知） |
| ⑥ Flutter 本身 | ❌ 只有没合并的实验分支（[flutter#192059](https://github.com/flutter/flutter/issues/192059)） | — | — | — | 不可行 |

### 推荐路线 ① 怎么接进现在的架构

- 新增 `client/android/…/vr/VrPlayerActivity.kt`（Spatial SDK 的 `AppSystemActivity`）+ 一个 Kotlin 版上报器：照搬 `EmbyClient` 的上报格式（tick = 微秒 × 10、Playing → 定时 Progress → Stopped、防重复 Stopped），请求一样**直连不走代理**（硬约束 5）。
- Dart 侧：每段先 `playbackInfo` 拿直传地址和 PlaySessionId，连同服务器、令牌、投影、起始位置放进 intent，经 `embyjav/platform` 方法通道启动。播完回到 `MainActivity`，重新从 Emby 读进度（Emby 仍是唯一数据源）。
- `AndroidManifest.xml`：Spatial SDK 要的 `uses-feature`、`uses-native-library` 全写 `required="false"`，否则同一个包装不上手机；不行就拆成单独的 Quest APK。
- 做出来以后 VR 片就有续播了，`vr_actions.dart`「跳转成功就标已看」的规则要跟着改。

分阶段：

| 阶段 | 内容 | 估计 |
|---|---|---|
| 0 试水 | 在 Quest 上装官方 MediaPlayerSample / PremiumMediaSample，换成一部 8K 片的 Emby 直传地址：流不流畅、拖动跟不跟手、走 Tailscale 行不行 | 1 天 |
| 1 最小可用 | 180° 左右；播放 / 暂停 / 拖动 / ±10 秒；上报 Emby，在 Infuse 里确认能续播 | 5–8 天 |
| 2 | 180° 上下、360°、平面大屏、多段自动接下一段、手柄控制面板 | 7–10 天 |
| 3 | 字幕、重置朝向、屏幕距离和大小、手势；鱼眼最后做（8K 可能做不了） | 6–10 天 |

---

## 结论和建议

1. **没有现成的第三方播放器能同时做到：被我们拉起、多段连播、把位置报回 Emby。**
   - DeoVR 加上 Remote Control API 是唯一接近的，代价是还用 DeoVR。
   - 其他播放器要么拉不起来（HereSphere、Moon、Pigasus、NEX），要么只能平面（VLC、mpv）；SKYBOX、4XVR 能拉起，但拿不回位置。
2. **自己做可行，路线 ① Spatial SDK 最合适**：最小可用版约 1–1.5 周，完整版约 4–6 周（都是估计）。最大的不确定是构建工具能不能和 Flutter 工程合在一起，所以先做阶段 0。
3. 建议顺序：
   - 先花 1 天做阶段 0，同时在 Quest 上跑下面的实测命令，确认 SKYBOX、4XVR 实际的拉起方式。
   - 阶段 0 顺利就做自己的播放器。
   - 想先有个能用的过渡方案，可以给 DeoVR 接 Remote Control API（估计 1–2 天）。等自己的播放器做好，这部分可以废弃。

### 在 Quest 上要实测的

```
adb shell pm list packages -3 | grep -iE "vr4p|here|moon|pigasus|nex|deovr|skybox"
adb shell cmd package query-activities -a android.intent.action.VIEW -d "http://x/a.mp4" -t video/mp4
adb shell dumpsys package cn.vr4p.oculus4xvrplayerov | grep -iE -A8 "intent-filter|Action:|Scheme:|Type:"
adb shell am start -a android.intent.action.VIEW -t video/mp4 -p <包名> -d "<一部片的 Emby 直传地址>"
adb shell "nc -z 127.0.0.1 23554 && echo ok"    # DeoVR 打开 Remote control、正在播放时
```

---

## 试验播放器 `quest_player/`（2026-10-29，已在 Quest 上跑通）

用户要求和 4XVR 同一晚一起测，按路线 ① 做的最小可用版。当晚在 Quest 3 上实测能播、进度报回 Emby（`docs/Quest4XVR测试.md` 第 7 节）；
同一晚按用户要求补了控制体验（下面「控制」一节），用户试过「基本没问题，还有很多细节问题」，细节待逐条对。

| 文件 | 职责 |
|---|---|
| `quest_player/app/src/main/java/com/localemby/vrplayer/PlayerActivity.kt` | 沉浸 Activity（`AppSystemActivity`）：ExoPlayer、按投影建视频面板（`VideoSurfacePanelRegistration`，画面直接交给合成层）、摆到正前方、多段接着播、退出回 EmbyJav |
| `…/EmbyReporter.kt` | 把进度报回 Emby，规则照抄 `EmbyClient._progressBody` / `PlaybackSession`；用自己的 Client 名「EmbyJav VR」和设备 ID（EmbyJav 的 + `-vr`） |
| `…/PlayRequest.kt` | 读 EmbyJav 交过来的 `embyjavvr://play?d=<base64url(JSON)>`；`Projection` 和 Dart 的 `VrProjection` 按名字对应 |
| `…/ControlsPanel.kt` | Compose 控制面板（两排按钮）和字幕层 `SubtitleOverlay`（字幕 + 面板隐藏时的提示） |
| `…/ControllerInput.kt` | 每帧读手柄按键（`SystemBase`），翻译成 `PadAction` |
| `…/PlayerPrefs.kt` | 本机偏好：平面屏幕距离和宽度、每部片换过的投影（按番号） |
| `client/lib/player/vr_handoff.dart` 的 `vrPlayerUri` / `playInVrPlayer` | EmbyJav 这边：每段取 PlaybackInfo，连同服务器、令牌、投影、续播位置交过去（`vr_test.dart` 测了字段和 Kotlin 对得上） |
| `client/lib/ui/work_detail_page.dart` 的 `_vrPlayerButton` | Quest 上详情页的「EmbyJav VR（试验）」，VR 片和普通片都有，从续播位置开始 |

| 设计点 | 为什么 |
|---|---|
| 独立 APK，不合进 EmbyJav 的包 | Spatial SDK 的版本（AGP 8 / Kotlin 2.1）和客户端（AGP 9.1 / Kotlin 2.4）合不到一起；它的清单要求 `libossdk.oculus.so`，手机装不上 |
| 参数用一个 base64 的 JSON 放在地址里 | 多段片每段五六个字段；`AppPlatform.launch` 只能传地址，不用改方法通道。里面有令牌，只在本机两个 App 之间传 |
| 交过去之前不标已看 | 它自己报进度，播完 Emby 自然标已看 |
| 换投影建新面板 | 合成层面板的形状、立体模式在注册时定，不能改 |
| 摆放参考 PremiumMediaSample 的 `placeInFrontOfHead` | 球面以头为中心、朝头的方向；头的位置第一帧后才有，开播 0.8 秒后再摆一次 |

### 控制（2026-10-29 晚补，对齐 4XVR / Skybox 的习惯）

| 功能 | 做法 |
|---|---|
| 手柄 | 左右手一样：A / X 暂停继续，B / Y 显示 / 隐藏面板，扳机在面板隐藏时叫出面板（显示时扳机是点按钮，不抢），摇杆左右 ±10 秒、上下音量，按住半秒后每 0.25 秒连发 |
| 面板自动隐藏 | 播放中 5 秒没碰（射线在面板上动也算碰）就藏，暂停时不藏；叫出来时摆到当前视线前下方 |
| 字幕 | EmbyJav 把每段的外挂字幕（地址、名字、语言、是不是中文）一起交过来，ExoPlayer 当字幕轨加载；内嵌字幕 ExoPlayer 自己认。换段后有中文就自动开；用户关了就一直关。字幕画在单独的透明面板上（不接射线）：球面片在 2 米处，平面片贴在屏幕下部并跟着距离缩放 |
| 倍速 | 1.0 → 1.25 → 1.5 → 2 → 0.5 → 0.75，每次从 1.0 开始（不存） |
| 音量 | 调系统媒体音量（`AudioManager`），不是播放器音量：播放器音量最多 100%，系统音量小了推不上去 |
| 平面屏幕距离、大小 | 1–8 米、宽 1–12 米，存本机。形状注册后改不了，大小用 `Scale` 调 |
| 躺着看 | 「摆正」时抬头 / 低头超过 25° 就把画面转到视线方向，否则只取水平朝向；「上移 / 下移」每次 5°。不存（跟姿势有关） |
| 记住投影 | 「换投影」后按番号存，下次直接用 |

| 设计点 | 为什么 |
|---|---|
| 手柄回调 `post` 回主线程再碰 ExoPlayer | `SystemBase.execute` 在帧循环里调，ExoPlayer 只能在创建它的线程上用 |
| 摆放有一个基准（摆正那一刻头的位置和水平朝向），上下转、拉近推远都相对它 | 每次读头的话，一转头画面就跟着跑 |

还没做：鱼眼；细节问题（用户 2026-10-29 晚提出，待逐条记）；发布签名（现在是调试签名）；放进安装包和 GitHub Actions。

---

## 先验证 4XVR（用户 2026-10-29 定：4XVR 体验还不好再考虑自己做）

App 里已经加了「用 4XVR」（Quest 上的详情页，VR 片和普通片都有）：和 Skybox 一样，用 VIEW + `video/mp4` 把一段的直传地址交给它（`lib/player/vr_handoff.dart` 的 `QuestPlayer`）。
多段片只交一段（VR 片第一段，普通片续播目标那段）；VR 片照旧标已看，普通片不标。

今晚的测试步骤（给 AI 看）在 `docs/Quest4XVR测试.md`。要验证的两条路：

**A. 从 EmbyJav 交给 4XVR**（先接上 Quest 跑一下，我能看到它注册了哪些打开方式）

```
adb shell pm list packages -3 | grep -iE "vr4p|deovr|skybox"
adb shell dumpsys package cn.vr4p.oculus4xvrplayerov | grep -iE -A8 "intent-filter|Action:|Scheme:|Type:"
```

| 看什么 | 怎么判断 |
|---|---|
| 4XVR **没开着**时点「用 4XVR」能不能直接开始播 | 官方教程要求先开着 4XVR，冷启动可能只打开不播 |
| 带 `api_key` 的 Emby 地址能不能播 | 能播就说明认证没问题 |
| VR 片的投影自动认得对不对（180° 左右、上下、360°） | 认错了能不能在里面手动改、改了会不会记住 |
| 8K 片流不流畅、拖动跟不跟手 | 和 DeoVR 同一部片对比 |
| 普通片是不是平面大屏 | |
| 退出 4XVR 后能不能回到 EmbyJav | |

**B. 4XVR 自己连 Emby**（不经过 EmbyJav，在 4XVR 里添加 Emby 服务器，用内网地址和账号密码）

| 看什么 | 为什么重要 |
|---|---|
| 「视频」库里多段片（Emby 剧集）怎么显示、能不能自动接下一段 | 多段片是 Emby 剧集，一段一集 |
| 看一半退出，Emby 网页 / Infuse 里有没有续播位置 | **能回报进度就满足硬约束 1**，这条路可能比我们自己做还省事 |
| 用 Tailscale 地址能不能连 | 官方教程写着「仅局域网」 |
| 能不能按番号找片 | 4XVR 的界面不懂番号、演员，找片可能还得在 EmbyJav 里 |

**怎么定**：
- B 能回报进度、多段能连播：Quest 上看片就用 4XVR，EmbyJav 负责找片。最好能从 EmbyJav 直接跳到 4XVR 里的那部，做不到就只用 A。
- 只有 A 好用：多段片和续播还是缺，但 4XVR 体验比 DeoVR 好的话，单段片默认交给它。
- 都不好：做自己的播放器，从上面的「阶段 0」开始。

---

## 实测结果和方向（2026-10-29 晚，Quest 3）

详细记录在 `docs/Quest4XVR测试.md` 第 7 节。

| 播放器 | 结果 |
|---|---|
| 4XVR（从 EmbyJav 交过去） | 冷启动能直接播；用户觉得比 DeoVR 好得多。两个问题：**投影不对**（180° 左右的片显示成平面 3D 屏幕，不是半球）；**没有历史记录**，也不回报 Emby（交过去的片 Emby 里位置是 0） |
| 试验播放器 `quest_player/` | 能播，用户觉得效果很不错；进度报回 Emby 了（活动日志有开始 / 停止，续播位置存进去了）；多段片在同一次拉起里接上了第 2 段 |

**用户定的方向**：自己做的播放器为主，**把控制体验做到 Skybox / 4XVR 那个水平**就完全替代；4XVR 最多当兜底。分两步：
1. 先做**观看体验**：屏幕距离和大小、手柄快进 / 音量、字幕、面板自动隐藏、倍速、躺着看、记住投影都要（同一晚做了第一版，见上面「控制」）。
2. 观看体验能完全对齐后，把**片库也搬进沉浸式**，一个应用里找片、看片，不用在 EmbyJav 和播放器之间来回切。还没开始设计。

4XVR 的投影问题当晚修了：`VrHandoff.hintedUrl` 把直传地址的文件名换成「番号 + 投影标记」（`/Videos/{id}/SIVR-003_180_LR.mp4?…`，Emby 不管文件名写什么都照样直传），4XVR 就认成 180° 半球（实测）。上下、360° 用 `_180_TB` / `_360_LR` / `_360_TB`，没实测；Skybox 也走这个地址，没实测。「没有历史记录」修不了：交过去的片 4XVR 不报进度。

---

## 约定与禁止事项

- ❌ 不要把令牌放进会被别的设备读到的地方：给播放器的 JSON / 地址服务只绑 `127.0.0.1`（`docs/client/playback.md`、CLAUDE.md 高风险区域）。原因：JSON 和地址里带着 Emby 令牌。
- ❌ 自己做播放器时，上报不要另起一套格式：字段和时机照 `EmbyClient` / `PlaybackSession`。原因：格式不对不报错，只表现为 Infuse 续播位置离谱。
- ✅ 本篇是网上资料，结论都要在 Quest 上实测后再写进 `playback.md` 当事实。
