# Quest 沉浸播放器：2026-10-29 的改动和明天从哪接着做

> 写于 2026-10-29 深夜。用途：第二天（人或 AI）接着改 `quest_player/`（EmbyJav VR 试验播放器）时先读这一篇，知道现在是什么样、哪些用户已经认可、哪些还没确认、怎么编译调试。
> **2026-10-30 更新**：完整沉浸应用的方案定了（`docs/client/quest_vr_app.md`），第 0、1 步（关灯清单、系统菜单 / 摘头显 / 后台 / 长按 Meta 键、躺着摆放、缓冲上限、扳机射线检测）代码已写、待实测，实测清单在那篇第 6 节末尾。下文第 3 节第 4 条、第 7 节以外的内容仍有效。
> 设计和调研的细节在 `docs/client/quest_players.md`（「试验播放器」「4XVR 的面板和操作」「控制第二版」「面板第三版：照 Skybox」几节），本篇只做交接，不重复。

---

## 1. 一句话现状

自己做的 Quest 沉浸播放器（`quest_player/`，Kotlin + Meta Spatial SDK 0.14）**能播、能把进度报回 Emby**；界面和手柄 **照 Skybox 重做过一轮**，用户试了说「UI 差不多，再微调」。当天用户报的问题都改了；最后一条（2D 片字幕被挡）用户确认「看得到了」，前面几条有的没再专门确认，列在第 3 节。
用户定的方向：**观看体验对齐 Skybox / 4XVR 就替代它们，4XVR 兜底；之后把片库也搬进沉浸式**（第 6 节）。

当天的提交（`dev`，都没推送）：

| 提交 | 内容 |
|---|---|
| `a7e7859` | 4XVR 地址带投影标记；试验播放器第一版控制（手柄、自动隐藏、字幕、倍速、平面屏幕距离大小、躺着看、记住投影）；当晚 Quest 实测结果 |
| `fa22883` | 照 Skybox 重做界面和手柄，当天用户报的手柄 / 快进 / 缩放 / 字幕问题全部修掉 |
| （本篇） | 交接文档 |

同一天还有一个和播放器无关的提交 `b34acfa`（安卓手机：播放页滑动手势、片库页顶部收起），见 `docs/client/playback.md`、`docs/client/structure.md`。

---

## 2. 现在的界面和操作（用户已认可的部分）

**界面**（`ControlsPanel.kt`，照用户在 Quest 上截的 Skybox 图做的）：

- **控制条**：上面居中番号（多段片带「第 N / M 段」）；中间一行左「音量、字幕」，中「上一段、暂停（大）、下一段」，右「设置（齿轮）、格式（立方体）」；下面当前时间、黄色进度条、总时长；条下方一个电量和时间的小条。
- **控制条上方的圆钮**：关闭（EmbyJav 交过来的回 EmbyJav，片库里选的回片库）、片库（2026-10-30 加）；多段片多一个「分段」。
- **点图标在它上方弹卡片**：音量（竖条）；字幕（页签「字幕 / 音轨」，字号小中大）；设置（**重置视角**、倾角、大小、平面片的距离，播放速度 0.5–2）；格式（平面 / VR 180° / VR 360° × 3D 左右 / 上下，按番号记住）；分段。
- 颜色：2026-10-30 起照 EmbyJav 的「暗房画廊」，暖调墨黑底、香槟金 `#D9B98A` 强调（用户定，以前是 Skybox 的黄色）。
- 控制条、圆钮、卡片是**三块各自贴边大小的面板**（不能合成一块透明大面板，原因见第 5 节）。

**手柄**（`ControllerInput.kt`，左右手一样）：

| 键 | 作用 |
|---|---|
| 扳机 | 面板藏着时叫出来（摆到当前视线前方）；面板开着、没点到面板时收起 |
| A | 暂停 / 继续（2026-10-30 起 X 不再是暂停） |
| X | 开关片库（2026-10-30 加；播放中打开时视频暂停变暗）；没在播片时是把片库重新摆到眼前（2026-11-17 加） |
| B / Y | 先关卡片，再收面板；面板藏着时连按两次退出（片库里选的片是回片库）；片库里是退一层页 |
| 握持键按住移动 | 拖画面（左右、上下都能拖，平面片和 VR 片都行） |
| 握持 + 摇杆左右 | 上一段 / 下一段（2026-10-30 加，照 Skybox；这次握持里推过摇杆就不再拖画面） |
| 摇杆左右 | 快退 / 快进；连推、按住只累加目标，停手 0.25 秒后跳一次。2026-10-30 起按得越久步子越大（10 → 30 → 60 秒），画面中间浮出累计跳了多少 |
| 摇杆上下 | **无级**放大缩小（平面片按比例变屏幕宽度，VR 片把球面沿视线前后挪） |

其他：播放中 5 秒不碰面板自动隐藏（暂停、开着卡片时不藏）；字幕在单独的透明面板上（VR 片在 2 米处，平面片贴在屏幕下部）；进度按 EmbyJav 的规则报回 Emby（`EmbyReporter.kt`）。

---

## 3. 还没确认 / 待微调的

用户没专门评价、或者说过「再微调」的，明天先问或先试：

1. **面板大小、位置、字号**：按截图估的（控制条 720 dp、每米 850 dp、离眼睛 1.1 米、视线下方 12°，`PlayerActivity` 的 `PANEL_DP_PER_METER` / `CONTROLS_DISTANCE` / `CONTROLS_DROP_DEG`）。用户说「差不多，再微调」，具体哪里没说。
2. **无级缩放的速度**：平面片按住一秒约 1.5 倍（`FLAT_ZOOM_PER_SECOND`），VR 片一秒挪球半径 30%（`VR_ZOOM_PER_SECOND`）。用户试过不闪了、无级了，速度没评价。
3. **快进的顺滑程度**：改成关键帧跳转（`SeekParameters.CLOSEST_SYNC`）、跳后攒 0.5 秒就播、连推合并后，用户没再说卡，但也没明确说好了。落点和 10 秒会差一两秒。
4. **扳机收起面板**：2026-10-30 改成按下那一刻做射线检测（`ControllerInput.onTrigger` → `PlayerActivity.onTrigger`），不再等 180 毫秒。点卡片里的小按钮会不会误收，待实测。
5. **VR 片「大小」的做法**：球面沿视线前后挪，球半径的 -40%～+50%（`VR_ZOOM_MIN/MAX`）。用户认可「VR 片上下也是放大缩小」，效果是否和 Skybox 一样没对比。
6. **摇杆回弹过滤**（`REBOUND_MS = 250`）：当初以为「放大闪一下」是回弹，后来查明不是（第 5 节），过滤留着没删。如果用户觉得连推时偶尔吞一下，就是它，可以缩短或去掉。
7. **调试日志**：每个手柄操作、缩放结束都打 `EmbyJavVr` 日志，留着方便查；以后要收掉可以删 `onPad` 开头那行。

---

## 4. 和 Skybox 比还缺的（截图里有、我们没做）

照截图对过，Skybox 有而我们没有的（要不要做等用户定）：

- 设置卡片：「画面」里的**高度、旋转**（我们只有倾角、大小、距离）；「3D 调节」（单眼模式、双眼互换）；「画面调节」（亮度、饱和度、对比度）；「透视调节」。
- 格式卡片：鱼眼格式、YouTube 格式两个页签；「自动」识别；我们用按钮代替了它的图标格子。
- 圆钮：播放列表（文件夹）、**场景选择**（电影院、虚空、太空……带剧院照明、座位）。
- 字幕卡片：「字幕设置」（颜色、位置、延时等）。
- 音量：Skybox 点音量图标的样子没截到，我们做的是竖条卡片。

4XVR 有而我们没有的：AB 循环、曲面屏、瞳距、颜色校正、字幕 / 音轨延时、透视（`quest_players.md`「4XVR 的面板和操作」）。

---

## 5. 当天踩的坑（改之前先看）

| 坑 | 结论 |
|---|---|
| Spatial SDK 自带 `LocomotionSystem`（摇杆转身、瞬移、平移） | 和摇杆快进、缩放抢。`enableLocomotion(false)` 不保险，`onSceneReady` 里 `unregisterSystem(LocomotionSystem::class)` 整个去掉 |
| **Quest 摇杆推到底会同时报「摇杆按下」** | 不能把「按下摇杆」绑到会改状态的操作上。照 4XVR 做的「按下摇杆重置缩放」导致「放大闪一下又还原」，猜了两次（回弹、移动系统）都不对，加日志一眼看出 |
| 摇杆往上推时左右的位也会亮 | 要锁轴：先到哪个方向只认哪个，回中再换 |
| 摇杆只有开关位，没有模拟量 | 无级缩放只能「按住期间每帧按时间变」 |
| 一整块透明大面板 | 射线几乎总落在面板上，扳机永远被当成「点面板」，收不起来。面板要拆成贴边的小块 |
| 视频画面是直接交给合成层的一层 | 层之间按 `zIndex` 叠、不按远近。平面片 `zIndex = 0` 会盖住它前面的字幕层，现在都用 `-1` |
| 播放按钮跟 `isPlaying` 走 | 跳转缓冲时会闪成「播放」；跟 `playWhenReady` 走 |
| `SystemBase.execute` 在帧循环里调 | 碰 ExoPlayer 前要 `post` 回主线程 |
| 球面以头为中心时缩放没效果 | VR 片「放大缩小」只能把球沿视线前后挪 |

**排查方法**：先加日志再改，别连猜。手柄问题看 `adb logcat -s EmbyJavVr EmbyReporter AndroidRuntime`。2026-11-28 起 `EmbyJavVr` 的日志同时写进头显上的 `/sdcard/Android/data/com.localemby.vrplayer/files/vr_log.txt`（logcat 只留几十分钟，隔夜的实测要从这个文件取）。

关追踪后整个界面偏下时，优先对照 OpenXR 双眼中心与 SDK 头位姿的位置和有效位。2026-12-04 的复盘见 `docs/client/quest_vr_app.md`，真机验收见 `docs/Quest沉浸应用实测.md` 第 8 节。

---

## 6. 明天可以接着做的

按用户说过的顺序：

1. **微调观看体验**：问用户第 3 节哪几条不对；第 4 节缺的功能要哪些。用户习惯是截图或直接说「哪个操作 → 结果是什么」。
2. **片库搬进沉浸式**（用户定：观看体验能完全对齐后做，「这样返回就不用频繁的切换了，可以一个应用里」）。**2026-10-30 已出方案并和用户对过：`docs/client/quest_vr_app.md`**（下面这几条问题在那里都有答案）。当初要先想清楚的：
   - 片库数据从哪来：播放器现在只认 EmbyJav 交过来的一部片（`PlayRequest`），片库要自己连 Emby 读（登录、令牌、番号合并、筛选），客户端 `library/` 里的规则是 Dart 写的，Kotlin 这边要么重写、要么想办法共用。
   - 界面：面板网格、详情、筛选，照 Skybox 的文件列表做还是照 EmbyJav 的「暗房画廊」。
   - 和 EmbyJav 的关系：EmbyJav 继续当 2D 入口，还是 Quest 上直接打开沉浸版。
   - 这些先和用户对一遍，写进 `docs/QA_PENDING.md` 再动手。
3. **还没做的收尾**：发布签名（现在是调试签名）；放进安装包和 GitHub Actions（独立 APK，Spatial SDK 和客户端的 AGP / Kotlin 版本合不到一起，见 `quest_players.md`）。

4XVR 那边（兜底）：180° 左右格式靠文件名标记修好了（`VrHandoff.hintedUrl`）；**上下、360° 的标记、Skybox 用同样地址，都没实测**。另外 4XVR 的标题栏会显示整条地址，地址最后能看到一截令牌（截图里看到的），只在自己头显里显示，记一下。

---

## 7. 怎么编译、安装、调试（Windows 这台电脑）

在 Git Bash 里（PowerShell 的话把 `export` 换成 `$env:…`）：

```bash
cd /d/JavEmby/quest_player
export ANDROID_HOME="D:\\Android\\Sdk" JAVA_HOME="D:\\Program Files\\Android\\Android Studio\\jbr"
./gradlew.bat assembleRelease -q
```

```bash
/d/Android/Sdk/platform-tools/adb.exe install -r /d/JavEmby/quest_player/app/build/outputs/apk/release/app-release.apk
```

```bash
/d/Android/Sdk/platform-tools/adb.exe logcat -s EmbyJavVr EmbyReporter AndroidRuntime
```

- 编一次约 1 分钟（依赖已经下载过，不用代理）；包约 80 MB。EmbyJav 本身（`client/`）改了才要重编安卓包：`flutter build apk --release --target-platform android-arm64`，Flutter 在 `D:\flutter-sdks\flutter`。
- adb 不在 PATH 里，用上面的完整路径。Git Bash 里 `adb shell` 带 `/sdcard/…` 这种路径要先 `export MSYS_NO_PATHCONV=1`，不然路径会被改坏。
- 这台电脑的 `python` 是商店的空壳，跑脚本用 `py`。
- **AI 能做的**：唤醒头显（`adb shell am broadcast -a com.oculus.vrpowermanager.prox_close`，用完 `… automation_disable` 还原）、截图（`adb shell am startservice -n com.oculus.metacam/.capture.CaptureService -a TAKE_SCREENSHOT`，图在 `/sdcard/Oculus/Screenshots`）、看日志、装包、启动应用。**不能模拟手柄**，菜单要用户点。用户戴头显时自己截图更方便（按住 Meta 键 + 扳机），AI 再 `adb pull` 下来看。注意没人戴时截到的是头显摄像头看到的房间。
- 打开播放器：在 EmbyJav（Quest 上）作品详情页点「在 EmbyJav VR 播放」（VR 片是主按钮；分段列表点哪段从哪段开始）；查进度用 `py tools/emby_progress.py --code <番号>`。

代码在 `quest_player/app/src/main/java/com/localemby/vrplayer/`：

| 文件 | 管什么 |
|---|---|
| `PlayerActivity.kt` | 播放、画面摆放（基准 + 倾角 + 缩放）、面板显隐和摆放、手柄操作的处理、字幕音轨、上报节奏 |
| `ControlsPanel.kt` | 控制条、圆钮、弹出卡片、字幕层（Compose），自己画的图标 |
| `ControllerInput.kt` | 每帧读手柄：按键、锁轴、回弹过滤、按住连发、无级缩放、握持拖动 |
| `PlayerPrefs.kt` | 本机偏好：平面屏幕距离和宽度、VR 缩放、字幕字号、每部片的投影 |
| `PlayRequest.kt` | EmbyJav 交过来的参数（含外挂字幕）、投影 |
| `EmbyReporter.kt` | 进度报回 Emby（规则和 EmbyJav 的 `PlaybackSession` 一样，CLAUDE.md 高风险区） |

EmbyJav 这边相关的：`client/lib/player/vr_handoff.dart`（`vrPlayerUri` 交参数含字幕、`hintedUrl` 给 4XVR / Skybox 的地址带投影标记）。
