# EmbyJav VR 做成完整的 Quest 沉浸应用：方案

> 类别：client · 更新：2026-12-04 · 状态：Quest 3 用户实测关追踪平躺长按 Meta 后，播放画面和底部控制条位置正常。片库位置已确认改善，见 `docs/Quest沉浸应用实测.md` 第 8 节。
> 现状和踩过的坑见 `docs/Quest播放器交接.md`；第三方播放器调研和试验播放器的设计见 `docs/client/quest_players.md`。本篇只写「接下来怎么做、为什么」。
> 调研原始笔记（四份，带全部链接）在本机会话笔记目录，没进仓库；本篇第 8 节列了主要来源。

目标（用户 2026-10-29 / 30 定）：

1. **观看体验对齐 Skybox / 4XVR**，替代它们，4XVR 兜底。
2. **片库搬进头显**：在沉浸应用里直接找片、看详情、播放、回片库，不用在 2D 的 EmbyJav 和播放器之间来回切。
3. **关灯躺床上也能用**：头显没有追踪时不卡、不黑屏，面板和画面能摆到躺着的视线前方。

---

## 1. 一图流：做完是什么样

```
Quest 主页点「EmbyJav VR」（或在 2D 的 EmbyJav 里点「在 EmbyJav VR 播放」）
        ↓
沉浸场景（纯黑背景，关灯友好）
  ├─ 片库面板（一块大面板，内部切页）：首页 / VR / 全部 / 演员 / 搜索 / 详情
  │     点作品 → 详情 → 「继续播放」「从头播放」「分段」
  ├─ 播放：视频画面（合成层）+ 控制条 + 圆钮 + 弹出卡片 + 字幕层（现在这套）
  │     控制条圆钮「片库」或 X 键 → 视频暂停、片库出现在视线前方；关掉片库接着播
  └─ 进度照旧只报给 Emby（Sessions/Playing*），Emby 是唯一数据源
```

**和 2D 的 EmbyJav 的关系**：两个应用都留着。EmbyJav（Flutter 安卓版，平面窗口）负责整理类的事（标签整理、补头像、想要清单；导入是 Windows 版的事）；EmbyJav VR 负责「在头显里找片和看片」，自己登录 Emby。EmbyJav 详情页的「在 EmbyJav VR 播放」照旧能用。

---

## 2. 调研学到的要点（决定方案的那些）

### 2.1 Meta 官方（Spatial SDK 文档、官方示例）

| 要点 | 对我们意味着什么 |
|---|---|
| 初版沿用官方示例的 Spatial SDK 0.14.0；2026-11-27 已更新到 0.15.0 | 0.15.0 修复重置事件重复回调及读取旧位姿，见本篇 2026-11-27 记录 |
| 官方 **PremiumMediaSample** 就是「一个沉浸 Activity 管到底」：状态机（片库 / 电视 / 180°）切换片库面板和视频面板；整个应用一个 ExoPlayer，每次播放运行时注册视频面板、退出时注销；处理了摘头显、Meta 键、recenter。它的片库只有写死的 3 张海报 | **结构照它做**；片库网格版式参考 UISetSample 的 `HorizonPatternOne`（左侧导航 + 顶部筛选 + 自适应网格） |
| 面板开销：同进程的 Compose 面板（`ComposeViewPanelRegistration`）能开 15–40 块；Activity 面板 2 块就开始掉帧。合成层每帧最多 16 层，超了不显示；单块面板不要超过 2064×2208 像素 | **片库做成一块 Compose 大面板，里面自己切页**，不能每张海报一块面板 |
| 设计规范：窗口默认 1024×640 dp、最大 1440×1000；字号至少 14、舒适 18 以上；可点区域至少 48 dp；菜单放约 1 米、略低于视线；射线舒适距离 0.8–3 米，避开 0.5–0.8 米 | 片库面板尺寸、字号按这个定（第 4.4 节） |
| 生命周期回调：`onSessionStateChanged`（按 Meta 键开系统菜单时立刻变 VISIBLE）、`onHMDUnmounted / Mounted`（摘下 / 戴上）、`onVRPause / Ready`、**`onRecenter`**（长按 Meta 键） | **现在的 `PlayerActivity` 一个都没接**：开系统菜单、摘下头显时视频还在播、进度还在报；长按 Meta 键重置只靠参考空间，画面不一定回到正前方 |
| 头的位置第一帧以后才有：官方用 `HeadCheckerSystem` 每帧看，有了再摆 | 替换现在「开播 0.8 秒后再摆一次」 |
| 射线指着哪个实体：PremiumMediaSample 每帧 `scene.lineSegmentIntersect` | 替换现在「扳机按下后 180 毫秒内面板有没有按下事件」的判断；也用来决定摇杆是滚片库还是快进 |
| 面板上滚动：官方规范是「射线指着，摇杆滚，或按住扳机拖」；ISDK（默认开着）会把它翻译成触摸事件 | 片库打开时我们自己读摇杆的逻辑（快进、缩放）要让出来，不然两边一起动 |
| 搜索框：Compose `TextField` / UI Set 的 `SpatialSearchBar` 聚焦时弹系统键盘；官方示例清单都有 `VIRTUAL_KEYBOARD`、`overlay_keyboard` 两条，我们的清单删了 | 做搜索时加回去；系统键盘有没有中文 / 日文要实测 |
| 视频层：180° 是 OpenXR 的 equirect 层，平面是 quad 层（反编译 0.14.0 看的）；`layerFilters` 默认没开超采样 / 锐化；`StereoMode.MonoLeft` 就是「单眼模式」；`SceneLayer.setColorScaleBias` 可能能做亮度 / 对比度（只有接口，没实测） | 几个零成本的微调项（第 3 节） |
| `Followable`（跟随）、`Grabbable`（可抓着挪）组件现成 | 片库面板可抓着挪；不做一直跟头 |

### 2.2 成熟播放器（Skybox、HereSphere、DeoVR、4XVR、Moon、Pigasus、JellyTheatre、CloudDrive VR、JellyQuest）

**用户反复骂的**（按出现频率）：

1. **躺着时菜单 / 片库钉在原地，看不到**——Skybox 论坛从 2018 骂到 2026，开发者一直没改。
2. 2D 屏幕太高、只能倾斜不能上下平移；影院座位太近。
3. 找片难：没搜索（Skybox 2.0 才加）、只能按文件夹、没中文输入。
4. 海报慢、加载不出来、**被强制裁成竖版**（Skybox 连 Emby 时；JAV 封面是横版）。
5. 8K 卡（VP9、倍速、SMB）；**预览小视频抢了 8K 解码**（HereSphere 吃过亏，Skybox 干脆播片时不加载缩略图）。
6. 快进卡、要跳两次、按住连发太慢。
7. 误触：双击判定、面板自己弹出。
8. 进度、多段（CD1 / CD2）不和服务器打通——**Skybox 2.0.2 能直连 Emby，但多段只播第一段、进度不回写**。
9. 关灯不能用（Skybox 2.0.1 强制要追踪，被骂后用户只能退回旧版）；暗部全黑。

**口碑好的、我们借鉴的**：

| 借谁 | 借什么 |
|---|---|
| JellyTheatre（Jellyfin 的 VR 客户端） | 首页第一行「继续观看」、第二行「最近加入」；卡片上标画质角标；看完弹「下一个」可取消；控制条显示「几点看完」；面板握持就能挪；**躺着重新居中时菜单跟着视线走** |
| HereSphere + XBVR / stash | 标签当筛选条件：点一下「只看这个」，条件排成一行、每个带 ×、有「清空」 |
| Skybox | 现在这套控制条和卡片；握持 + 摇杆左右 = 上一个 / 下一个（用户说「这正是我要的」） |
| DeoVR | 「界面居中」键；网格里调每行几张 |
| CloudDrive VR | 快进按住越久越快 |
| JellyQuest（和我们同一套技术：Spatial SDK + Compose + ExoPlayer） | X 键开关片库面板；代码结构可以对照 |

### 2.3 8K 播放

- **现在的缓冲设置其实没起作用**：没设字节上限时 ExoPlayer 默认约 144 MB，100 Mbps 的片只够 11 秒左右，代码里配的 15–40 秒到不了（看 media3 1.4.1 源码确认的）。要加 `largeHeap`、设 `targetBufferBytes`（起点 256 MB，约 20 秒），数值要实测。
- media3 可以从 1.4.1 升到 1.11（要把 `compileSdk` 改成 36，`targetSdk` 不动）：跳转更快（H.265 GOP 解析）、有专门的拖进度模式（scrubbing mode）、缓冲按时间优先时不会撑爆内存。官方示例还停在 1.4.1，所以升级要实测。
- 解码不是主要风险，**网络才是**：Tailscale 走中转时 8K 必卡（群晖的 Tailscale 默认 userspace 模式也会限速）。
- **拖进度条看缩略图**：Emby 有 BIF 缩略图接口（`/Items/{id}/ThumbnailSet`、`/Videos/{id}/index.bif`），没有 Premiere 能不能生成、NAS 生成 8K 的缩略图要多久，都要确认。放到最后做。
- 播放流原打算改用 OkHttp 并明确不走代理（硬约束 5）。**没做**：不加新依赖（Windows 那台编译要多下载），ExoPlayer 仍用默认数据源；Quest 上没有系统代理，暂时不影响。

### 2.4 关灯、没有追踪

- **关灯后 Quest 3 的 6DoF 一定会丢**：Quest 3 没有红外补光（3S 有）。系统弹「追踪丢失」，可选「不用追踪继续」（切到 3DoF：只认转头、不认走动）或「旅行模式」（旅行模式还是靠摄像头，黑暗里没用）。也可以事先在「设置 → 动作追踪 → 头显追踪」里关掉追踪（[Meta 帮助](https://www.meta.com/help/quest/598701621088668/)）。
- **清单已声明支持 3DoF**：`android.hardware.vr.headtracking` 的值为 `required="false" version="1"`。沉浸应用侧载后的冷启动还取决于 Horizon OS；Meta 的商店提交清单对沉浸应用另有 6DoF 要求。[可选 3DoF 配置](https://developers.meta.com/vr/documentation/unity/unity-ovrcamerarig/) · [商店清单要求](https://developers.meta.com/vr/resources/publish-mobile-manifest/)
- **有风险，必须实测**：开发者的说法互相矛盾——有人说侧载的包关追踪能启动，有人说只有商店装的行；2026-04 有人在 Quest 3 上报告清单写了 `false` 启动时仍被要求打开追踪（[Meta 论坛](https://communityforums.atmeta.com/discussions/Questions_Discussions/quest-3-v203-forces-6dof-headset-tracking-when-launching-an-app-but-i-need-to-us/1373300)，没有官方答复）。
- **Skybox 证明这件事由应用决定，而且容易被一次升级搞坏**：2019 年专门支持关灯 3DoF；2023-05 升级后变成必须开追踪，几天后修好；2025-09 的 v2.0.1 又坏了，用户「没法睡前看片」，官方让回滚（[Skybox 论坛](https://forum.skybox.xyz/d/2861)）。
- **躺着用是另一个系统功能**：「躺着使用应用」（Quest 3 从 v64 起，原在实验功能，新版移到「辅助功能」）。开了以后躺着长按 Meta 键，整个虚拟空间转 90°，天花板变成「前方」（[UploadVR](https://www.uploadvr.com/quest-v63-lying-down/)）。4XVR 说的「系统自带躺平模式」就是它。它管姿势、不管黑暗，和 3DoF 应该能一起用（推断，要实测）。应用可以声明退出这个模式，我们不加。
- **系统在丢追踪时的行为**（OpenXR 规范 + 旧帖实测）：会话不结束，头的位置变成「最后已知位置 / 颈部模型」；弹窗期间应用失去焦点（`onSessionStateChanged` → VISIBLE），手柄输入进不来。Spatial SDK 不告诉应用「位置有没有被追踪」。
- **手柄**：Touch Plus 靠红外灯，原理上全黑也能被看到；但头显是 3DoF 时手柄还有没有位置没查到。推断射线方向还准、起点会偏；按键、摇杆不受影响。所以**关灯时的操作尽量靠按键**，面板按钮做大。
- 不改代码的兜底：几十块钱的红外补光灯，关灯后 6DoF 也不丢。

---

## 3. 观看体验：要改什么

### 3.1 先修的（不用用户拍板，属于缺陷）

| 项 | 怎么改 | 依据 |
|---|---|---|
| 开系统菜单、摘下头显时视频还在播 | 接 `onSessionStateChanged`（VISIBLE 暂停、FOCUSED 恢复）、`onHMDUnmounted / Mounted`、`onVRPause / Ready`。暂停期间照常报 Progress（`IsPaused`）；应用退到后台报 Stopped（规则和 `PlaybackSession` 对齐，改完同步 `docs/client/playback.md`） | 官方 MediaPlayerSample / PremiumMediaSample |
| 长按 Meta 键重置后画面、面板不一定回到眼前 | 接 `onRecenter`，调现在的 `recenter()`；设置卡片里的「重置视角」走同一个函数 | 官方生命周期文档 |
| 开播后靠「0.8 秒后再摆一次」 | 换成等头的位置有了再摆（`HeadCheckerSystem` 写法） | PremiumMediaSample |
| 缓冲上限没起作用 | 加 `largeHeap`，设字节上限，数值实测后定 | media3 源码 |
| 扳机「收起面板还是点面板」靠 180 毫秒计时 | 改成每帧看射线指着哪块面板 | PremiumMediaSample |

### 3.2 交接文档第 3 节的 7 条待微调

都要用户在头显里试了才知道，第 6 步实测时逐条问（面板大小位置、缩放速度、快进顺滑、扳机误收、VR 片大小、摇杆回弹过滤、调试日志）。其中「面板每米 850 dp」比 Meta 默认的 500 密，字会偏细，片库面板不照这个数。

### 3.3 可以加的（用户 2026-10-30 挑了前 6 行里的：上下平移、单眼、几点看完、握持 + 摇杆换段、快进加速、亮度对比度锐化）

| 功能 | 谁有 | 成本 |
|---|---|---|
| 2D 屏幕**上下平移**（不只是倾斜） | Skybox 被骂最久的一条 | 小 |
| 握持 + 摇杆左右 = 上一段 / 下一段（握持时手柄不动才算，避免和拖画面冲突） | Skybox | 小 |
| 快进按住越久越快，跳时画面中间浮出「+30 秒 → 12:34」 | CloudDrive、HereSphere 用户建议 | 小 |
| 单眼模式（3D 片当 2D 看，`StereoMode.MonoLeft`） | Skybox、4XVR | 小 |
| 亮度 / 对比度 / 暗部提亮（`setColorScaleBias`，要先试能不能用） | Skybox、4XVR | 小，不确定 |
| 画面锐化 / 超采样（`layerFilters`） | 4XVR 的「清晰」口碑 | 小，要实测效果 |
| 控制条显示「几点看完」 | JellyTheatre | 小 |
| 拖进度条看缩略图（Emby BIF） | DeoVR、JellyTheatre | 中。**用户定不要**（要在 Emby 里开缩略图生成，NAS 跑 8K 太久） |
| 场景（影院、虚空以外的环境） | Skybox、JellyTheatre | 中，关灯看用处不大 |
| AB 循环、曲面屏、瞳距、字幕延时 | 4XVR | 小～中 |

---

## 4. 片库搬进头显

### 4.1 结构：一个沉浸 Activity 管到底

照 PremiumMediaSample：`PlayerActivity` 改名（或拆出）成整个应用的沉浸 Activity，状态机三种状态：

| 状态 | 显示什么 | 摇杆归谁 |
|---|---|---|
| 片库（含详情） | 片库大面板；视频面板不存在或暂停隐藏 | 面板（滚动） |
| 播放 | 视频 + 控制条那一套（现在的） | 我们（快进、缩放） |
| 播放中开片库 | 视频暂停变暗，片库面板摆到视线前方 | 射线指着面板时归面板，否则归我们 |

- 一个 ExoPlayer 全程复用；视频面板每次播放运行时注册、换片或回片库时注销（PremiumMediaSample 的写法，换投影本来就要重建）。
- 从 2D 的 EmbyJav 交过来（`embyjavvr://play?d=…`）时直接进「播放」；从 Quest 主页打开时进「片库」。

### 4.2 数据从哪来

- **Kotlin 直接连 Emby**，照 `client/lib/emby/emby_client.dart` 手写十来个接口：全部作品（分页 500）、继续观看、剧集分段、单部详情、PlaybackInfo、图片地址、上报（已有 `EmbyReporter`）。不用 Jellyfin 的 Kotlin SDK：它只认 Jellyfin 10.11+，认证头和字段都和 Emby 分叉了。
- 接口、图片用系统自带的 `HttpURLConnection`，一律 `Proxy.NO_PROXY`（硬约束 5）。原打算用 OkHttp，实现时改了：不加依赖，Windows 那台编译不用多下载东西。
- **片库只放内存，不存盘**（和 EmbyJav 一样，`docs/client/structure.md`「片库为什么一次读完」；硬约束 1）。图片存盘缓存，缓存键规则照 `client/lib/emby/image_cache.dart`（不含服务器地址、带图片 tag、宽度用固定几档）。
- **登录**（用户 2026-10-30 定：**头显里自己登录**）：登录页输入服务器地址、用户名、密码，用系统键盘（清单加回 `VIRTUAL_KEYBOARD`、`overlay_keyboard`）；记住最近用过的服务器地址，免得每次重输。令牌、用户 ID、设备 ID、选的媒体库存在自己的私有存储里，**不存密码**（和 EmbyJav 的 `client/lib/session_store.dart` 一样）。选媒体库的规则和 EmbyJav 一样：上次选的 →「视频」→ 第一个（合集、播放列表不算），不另做选择页。从 EmbyJav 交片过来时照旧用交过来的令牌播那一部，不影响自己的登录。

### 4.3 Dart 里的片库规则怎么在 Kotlin 这边用

三条路：

| 做法 | 好处 | 问题 |
|---|---|---|
| **A. Kotlin 重写需要的那部分规则（推荐）** | 界面能专门为头显设计（大字、射线、摇杆、躺着）；技术上没有未知数；需要重写的规则不多（`client/lib/library/work.dart` 178 行：番号规范化、同番号合并、版本后缀、主版本、VR、中文字幕、看过 / 看到一半；`client/lib/ui/vr_actions.dart` 的 `projectionOf`；继续观看的归并；演员统计） | 两份规则会不会走样 → 用一份**共用的测试样例**（JSON：输入 Emby 条目 → 期望的作品合并、版本、VR、投影），Dart 和 Kotlin 的单测都跑它，哪边改了规则另一边的测试就红 |
| B. 把 EmbyJav 的 Flutter 界面整个放进头显的面板（Meta 有「给现成 2D 应用加沉浸场景」的教程） | 一份界面、一份规则 | 要把两个工程合成一个 APK（之前就是因为 AGP / Kotlin 版本和 `libossdk` 清单要求合不到一起才拆的）；Flutter 只能当 Activity 面板（最贵的一档，2 块就掉帧）；界面是为平板触屏设计的，射线点小按钮、躺着看都不合适；Flutter 在 Spatial 面板里跑没人做过。要先花 1–2 天做技术验证 |
| C. 在播放器里嵌 Flutter 模块（add-to-app） | 同 B | 同 B，外加两份 Flutter 引擎 |

**推荐 A**。第一版只重写片库浏览要用的规则；标签整理（`tag_map.dart`）、想要清单、补头像这些「整理类」的继续只在 EmbyJav 里做。

### 4.4 界面

- **一块大面板**，Compose 画，内部自己切页（不用 Activity 面板）。起点：约 1280×800 dp、每米 600 dp（约 2.1 × 1.3 米）、放 1.8 米远、视线略下方，占视野约 60°；可以握持抓着挪、摇杆推拉远近；字号不小于 18。数值实测后调。
- 版式参考 UISetSample 的 `HorizonPatternOne`；配色用 EmbyJav 的「暗房画廊」（墨黑底、香槟金 `#D9B98A` 强调），**控制条也从 Skybox 的黄色改成香槟金**，整个应用一个调性（用户定）。
- 面板摆放（用户定）：每次打开摆到当前视线前方（躺着也是），之后固定不动；握持键能抓着挪、摇杆推拉远近。不做一直跟头。
  2026-11-17 起片库照头的真实朝向摆（抬头多少跟多少、侧躺跟着头转），见第 5 节「片库叫出来摆在哪」。
- **左侧导航**（用户定）：首页、VR、全部、演员、搜索（第一版）；厂牌、系列、标签筛选以后再做。
- **首页**：第一行「继续观看」（Emby 的 Resume，多段片归到作品），第二行「最近加入的 VR」，第三行「最近加入」。
- **拖动条**（10-30 实测后用户要的）：VR、全部、演员列表、单个演员页的网格右边有一条，射线按住扳机拖滑块（或点轨道某处）直接跳到那里，几百部片不用一点点滚。滑块中心跟着射线走，按下就跳（不等拖动阈值，射线手抖）；判定区 48 dp 宽。代码 `LibraryPanel.kt` 的 `GridScrollbar`。
- **作品卡片**：**横版封面**（不裁竖版）、番号大字、第一位演员、角标（VR / 多段 N 段 / 中文字幕 / 4K）、底部进度条。一行 4 张，握持 + 摇杆上下改成 3 / 5 张。
- **详情**：大封面、番号、标题、演员头像（点了进演员页）、厂牌 / 系列 / 标签（点了就是筛选）、分段列表（每段看到哪）、版本、「继续播放」「从头播放」两个大按钮。从详情返回回到刚才的滚动位置。
- **搜索**：番号用专用小键盘（字母 + 数字 + 片库里最常见的几个前缀），边打边出结果；演员用头像墙。系统键盘只给全文搜索兜底。
- 不做悬停播预览视频（8K 播放时会抢解码）；悬停只放大卡片、显示完整标题。

### 4.5 播放和片库之间

- 控制条上方圆钮加「片库」；**X 键**（左手）在任何时候开关片库。没在播片时片库收不起来，X 是**把片库重新摆到眼前**（2026-11-17 加，以前这时 X 什么都不做）。B 键不变（先收卡片、再收面板、面板藏着时连按两次退出）。
- 开片库：视频暂停（报 Progress，`IsPaused`），画面变暗，片库摆到**当前视线方向**（躺着也是）。关片库：接着播。在片库里选了别的片：先给当前片报 Stopped，再开新片。
- 多段片自动接下一段（现在就是）。整部看完：显示「看完了」卡片，列同演员 / 同系列的几部 +「回片库」，不自动播下一部。
- 退出应用：报 Stopped；从 EmbyJav 交过来的才回 EmbyJav，从主页打开的直接退出。

---

## 5. 关灯、躺着看

**用法上推荐**（写进给用户的说明）：关灯看之前，在系统里开「躺着使用应用」；关灯后弹「追踪丢失」时选「不用追踪继续」；躺下后长按 Meta 键把画面拉到眼前。

**应用要做的**：

| 项 | 做法 | 为什么 |
|---|---|---|
| 清单 | `android.hardware.vr.headtracking` 改成 `required="false" android:version="1"`，注释写原因 | 声明没追踪也能跑（第 2.4 节） |
| 系统重置（长按 Meta 键） | 长按 Meta 键与应用内「重置视角」走同一个重置入口。片库、播放画面、控制条和字幕共用 OpenXR 双眼中心，双眼视图暂不可用时回退至 SDK 位姿 | 用户 2026-11-17、11-27 确认关追踪时要像 Skybox 一样把整套界面摆到面前 |
| 片库叫出来摆在哪 | 摆到**头现在真实的朝向**前方：抬头 / 低头多少就跟多少，没有「不到 25° 当平视」；歪头不到 20° 面板保持水平，侧躺（头横过来）时面板跟着头转；几乎正对天花板时上沿朝头顶。算法在 `PanelPlacement.kt` 的 `gazeFrame`，单测 `PanelPlacementTest` | 躺着时最重要的一条（Skybox 被骂 8 年的地方）。2026-11-17 以前片库和画面共用「抬头超过 25° 才跟视线」，半躺着视线只抬十几度时片库落在视野下半截，重置也没用（用户 11-16 晚实测报的） |
| 控制条叫出来摆在哪 | 和片库一样照头的真实朝向摆（`gazeFrame`），再往下 12° | 2026-11-17 以前抬头不到 25° 当平视，半躺时控制条落在视线下面 |
| 画面摆在哪 | 手动重置时画面中心对准视线，平面屏本次使用中的高度偏移归零。自动摆放的 25° 阈值和倾角调节范围 -45°–120° 仍适用 | 自动摆时用户可能正低头点卡片；手动重置时用当前视线确定观看方向 |
| 画面「上」是哪 | 显式重置时与片库一致，轻微歪头仍摆平，侧躺或正对天花板时用头顶方向 | 坐姿和躺姿下可读方向不同，控制条和字幕随这一组位姿移动 |
| 弹窗失焦 | `onSessionStateChanged` 变 VISIBLE 时暂停，FOCUSED 时恢复（第 3.1 节同一处） | 「追踪丢失」弹窗期间手柄进不来，视频不该自己往下播 |
| 关灯时的操作 | 常用操作都有按键（A 暂停、X 片库、B 返回、摇杆快进）；面板按钮不小于 60 dp | 射线起点在 3DoF 下可能偏 |
| 外观 | 背景纯黑、面板不刺眼 | 关灯看不晃眼 |

本轮实测按 `docs/Quest沉浸应用实测.md` 第 6 节执行，分别记录关追踪后的冷启动、运行中进入 3DoF，以及两种重置入口的居中表现。

---

## 6. 分几步做

每步做完在 Windows 上编译、装到 Quest 上请用户试，确认了再做下一步。步骤按「先修观看，再搭片库骨架，再补片库功能」排。

| 步 | 内容 | 用户在头显里要试什么 |
|---|---|---|
| 0 | 关灯 / 无追踪实测（只改清单，编一个包）；量 Quest 堆上限、解码器能力、Wi-Fi 吞吐（adb 命令，Windows 上的 AI 能做） | 关灯开播、播放中关灯、躺着长按 Meta 键 |
| 1 | 第 3.1 节的缺陷全部修掉；缓冲字节上限；躺着时面板跟视线俯仰角 | 开系统菜单 / 摘头显会不会暂停，Emby 里状态对不对；长按 Meta 键画面回不回来；8K 快进 |
| 2 | 第 3.3 节用户挑中的微调项；控制条改香槟金；交接第 3 节 7 条按用户反馈调 | 逐条 |
| 3 | 片库骨架：Kotlin Emby 接口、作品合并规则 + 共用测试样例、头显里登录、片库大面板（首页 + VR + 全部 + 详情）、主页打开直接进片库、播放 ↔ 片库切换 | 登录（系统键盘能不能输）；选片播放、X 键回片库、换片；进度在 Emby / Infuse 里对不对 |
| 4 | 搜索番号（小键盘）、演员（头像墙、演员页）、排序 | 找片顺不顺 |
| 5 | 以后再做：厂牌、系列、标签筛选；「看完了」推荐 | |
| 6 | 收尾：发布签名、放进 GitHub Actions 安装包、文档 | |

估计：第 1–2 步约 2–3 天，第 3 步约 4–6 天，第 4–5 步约 4–6 天（都是估计，按一个人加 AI、每步要等晚上实测算）。

### 进度（2026-10-30）

第 0–4 步代码都写完了，**全部待 Quest 实测**：今晚在 Windows 上照 `docs/Quest沉浸应用实测.md` 测（准备、按键、A–E 五组测试项、结果表、出问题怎么查）。

| 步 | 状态 |
|---|---|
| 0、1 | 清单无追踪、`largeHeap`；接了系统菜单 / 弹窗、摘戴头显、后台 / 前台、长按 Meta 键；等头的位置读到再摆；躺着照视线摆；缓冲字节上限；扳机射线检测 |
| 2 | 2D 屏幕上下平移、单眼、几点看完、握持 + 摇杆换段、快进按住加速并浮出累计、亮度 / 对比度 / 锐化（合成层接口，最不确定）、香槟金配色 |
| 3、4 | 头显里登录、片库面板（首页、VR、全部、详情、演员、搜索番号小键盘 + 系统键盘）、X 键开关片库（播放中暂停变暗）、片库选片播放、关闭回片库、主页打开直接进片库 |

### 2026-11-17：躺着时片库不在视线正中间

用户 11-16 晚关灯躺床上用，报「片库不在视线正中间，重置视角也不行」。没有当时的日志，**原因是读代码推的，没在头显里核实**（`docs/QA_PENDING.md`）：

- 片库以前和画面共用「抬头超过 25° 才跟视线」。半躺着视线只抬十几度时按平视摆，面板中心比视线低二十多度；重置走同一条规则，所以重置没用。
- 没在播片时（从 Quest 主页打开就是这样）X 键在片库里什么都不做，应用里没有「摆到眼前」，只能长按 Meta 键。

改了：片库照头的真实朝向摆（第 5 节）；没在播片时 X = 把片库摆到眼前；长按 Meta 键后 0.15 秒、0.6 秒各摆一次；每次摆片库都打一行日志
「片库摆到眼前（原因）：抬头 N°，歪头 N°，头在 (x, y, z)」。查过 SDK（反编译 0.14.0）：片库面板上的 `Grabbable` 只在握持键抓着时才转面板，平时不动它，不是原因。

**同一天用户看了上面的推测后补充**：感觉不是这个原因。关灯时是**关掉追踪**用的；别的应用（Skybox）重置视角会把整个界面摆到面前；
我们的会重置（片库会动），但落在**偏下**的位置，不在眼前。据此又查、又改了：

- 头的位置是不是读错了：当时写的「头实体的位姿就是 `scene.getViewerPose()`」**说错了**（11-19 更正）：反编译看到的是 SDK 的手柄射线
  （`vr/InputSystem`）用 `getViewerPose()`，「头」实体的 Transform 是原生代码写的，Java 层看不到，两者在关追踪时一不一样不知道。
  片库是「头的位置 + 方向 × 1.8 米」，没有写死的高度，所以不是 Wolvic 浏览器那种按固定高度摆、关追踪后窗口掉到地面的问题
  （https://github.com/Igalia/wolvic/issues/89 ）。
- 照旧代码，「重置后片库会动、但落在视线下方」只有一种算法会这样：读到的抬头角度在 0–25° 之间被当成平视。这和关不关追踪没有直接关系。
  **仍然是读代码推的**；关追踪时系统重置到底怎么换坐标系（带不带抬头角度）、0.15 秒时读到的位姿是不是新的，没查到资料，也没法在 Mac 上试。
- 用户要的是「整个界面」到面前，上面只改了片库。又改了：**控制条**也照头的真实朝向摆；**用户自己重置时画面**抬头超过 10° 就跟
  （以前 25°）；系统自己发起的重置、打开应用、开始播还是 25°。日志「摆正（用户重置 / 自动）：倾角 N°；抬头 N°，歪头 N°，头在 (x, y, z)」。

**用户再补充：当时基本平躺**。那「抬头 0–25° 被当成平视」就对不上了（平躺时抬头接近 90°），按平躺重新算旧代码，找到一个确实存在的算错：

- 旧代码的抬头角度只看视线的高低（`asin`），最多算到 90°。平躺不垫高时头会稍微往后仰过正上方，实际 97° 被折回成 83°，
  片库、画面就摆到脚那头去了。偏下的量 = 仰过头角度 × 2 + 片库本来的 5°（用旧公式算的）：

  | 实际抬头 | 80° | 90° | 92° | 95° | 97° | 100° | 超过约 101° |
  |---|---|---|---|---|---|---|---|
  | 旧代码把片库摆在视线下方 | 5° | 5° | 9° | 15° | 19° | 25° | 面板是倒的 |

- 这和用户说的对得上（平躺、会重置、落在偏下），**但用户当时是不是仰过了正上方没核实**；关追踪时系统给的朝向是什么样也还是不知道。
  F8 的日志里抬头角度超过 90° 才算对上。
- 片库、控制条用的 `gazeFrame` 直接拿视线和头顶两个方向算，本来就不受这个影响（补了 95°、100°、110° 的单测）。
  **画面**原来会错，改了：抬头角度能算到 90° 以上（`PanelPlacement.kt` 的 `truePitch`：视线朝上、头顶朝下、两者的水平方向在同一边 = 仰过头），
  画面倾角的上限从 90° 放到 120°（设置里的倾角、握持键拖动同一个上限）。日志里的抬头角度也照这个算，不会再把 97° 记成 83°。

Mac 上单测 25 条通过、`assembleRelease` 通过，**待 Quest 实测**（`docs/Quest沉浸应用实测.md` 第 5 节）。

### 2026-11-19：装了上面的版本，两个问题

用户装了 11-17 的版本（d48537a）后报：

1. **打开时被强制要求开追踪**，关灯不追踪时用不了。这次提交**没动清单**，Mac 上编出的包 `aapt2 dump badging` 仍是
   `uses-feature-not-required: android.hardware.vr.headtracking`。查到的：Horizon OS v203 起，系统设置里关了追踪再打开应用会弹窗
   要求开追踪，清单写了 `required="false"` 也一样，拒绝就关掉应用；有人用空应用试过也这样
   （https://communityforums.atmeta.com/discussions/Questions_Discussions/quest-3-v203-forces-6dof-headset-tracking-when-launching-an-app-but-i-need-to-us/1373300 ）。
   Unity 的「Allow Optional 3DoF Head Tracking」据说只对商店装的应用有效、侧载的不行
   （https://communityforums.atmeta.com/discussions/dev-unity/add-ability-to-start-app-when-tracking-disabled/1266581 ）。
   Skybox 能用是因为它是商店应用（推断）。**应用这边没找到办法**；能试的用法：开着追踪（开着灯）打开应用，再关灯，
   系统弹「追踪丢失」时选「不用追踪继续」。这条以前（D4）没测过。以前能直接关追踪打开、是不是系统升级后才这样，没核实。
2. **关灯躺着重置视角后，界面还在视线下方。** 11-17 起片库已经是照读到的头的朝向摆的，还在下方，说明**读到的朝向和人眼看的不一样**
   （或者读的时机不对），前面几轮按算法推的原因都没对上。改了：头的位姿改取 `scene.getViewerPose()`（SDK 手柄射线用的那个），
   读不到再退回头实体；长按 Meta 键后 0.15、0.6、1.5 秒各摆一次；日志每行同时记两个来源（「观看者 … ｜头实体 …」）。
   **这也是推断**，要实测的日志才能定（`docs/Quest沉浸应用实测.md` F9）。

### 2026-11-27：关闭追踪和正中间重置复查

- 代码确认片库原来固定下移 5°，播放画面手动重置有 10° 俯仰阈值，平面片还会叠加之前设置的高度。现在片库和显式重置的画面按视线中心摆放，当前播放的控制条、卡片、字幕以同一位姿移动，保持各自相对画面的布局。重置时平面高度偏移在当前应用会话归零，已保存的设置在重新打开应用时读取。
- 升到 Spatial SDK 0.15.0，使用 Meta 对 `onRecenter` 重复回调和旧位姿的修复。应用每次重置采用一次位姿，取消之前待执行的重置；首次摆放等待 SDK 就绪，头部平移为零也可以使用。日志继续记录观看者和头实体两份位姿。[Meta Spatial SDK 0.15.0 发布说明](https://developers.meta.com/vr/downloads/package/meta-spatial-sdk/)
- APK 仍声明可选 3DoF。2026-11-19 的冷启动强制开追踪有真机记录；Horizon OS v203 的类似报告来自开发者论坛。这轮没有连接 Quest，冷启动、运行中关闭追踪以及躺着重置的实际效果都待测。[Horizon OS v203 报告](https://communityforums.atmeta.com/discussions/Questions_Discussions/quest-3-v203-forces-6dof-headset-tracking-when-launching-an-app-but-i-need-to-us/1373300)

### 2026-11-28：关追踪能用了，平躺重置还是偏下

用户 11-27 晚装 2348614 实测：关追踪的问题没了；平躺重置后界面还在偏下的位置。当晚日志第二天早上已被 logcat 冲掉。改了：

- 长按 Meta 键后先照读到的位姿摆，再盯 2 秒：两次采样之间转得比人头快（每秒 900° 以上、至少 8°）或一下挪了 25 厘米以上，
  就当作系统刚换完坐标系，按新位姿再摆（`PanelPlacement.kt` 的 `poseJumped`）。人自己转头不触发，所以不会像 11-19 版本那样定时重摆把界面挪走。
  这是按排除法推的（`docs/QA_PENDING.md`），不是确认的原因。
- 日志另写进头显上的文件（`VrLog.kt`，`/sdcard/Android/data/com.localemby.vrplayer/files/vr_log.txt`），盯的 2 秒里每 250 ms 记一行姿势。
- 重置提示里带读到的抬头角度，用户躺着看一眼就能说读数对不对。

### 2026-12-04：关追踪平躺重置偏下复盘

**根因在摆放原点的高度。** 在 Quest 3 的测试会话中，`scene.getViewerPose()` 和本地头实体的 `Transform` 都返回零平移。用于渲染的 OpenXR 双眼中心在同一 `LOCAL_FLOOR` 空间里却约高 1.4 米。以 SDK 零平移作为布局原点，方向正确时，片库、播放画面和控制条仍会整体偏低。`0x7` 有朝向有效、位置有效和朝向正在追踪三个标志，未设置位置正在追踪标志。运行时提供的位置仍可用于摆放。

**为什么之前几轮没有解决。**

| 之前的处理 | 实测或代码说明 |
|---|---|
| 去掉片库下移和手动重置的俯仰阈值，修正仰过 90° 的折返 | 这些改动修正了摆放角度，仍沿用同一个布局原点。12-03 录屏中片库依旧偏下，次日播放重置时三路俯仰同为 0°，高度差仍约 1.39 米。 |
| 在头实体和 `scene.getViewerPose()` 间切换 | 两个接口在该模式下都返回零平移。两路读数一致时，还要与实际渲染使用的视图核对。 |
| 升级 Spatial SDK、延时重摆、监听坐标突变 | 这些处理覆盖回调过早、重复回调和参考空间变化。12-03 录屏对应的重置及 12-04 验收中的重置均记录为两秒内零突变，反复从旧接口读到的原点仍偏低。 |

**修复与验收。** `RenderViewPose.kt` 复用 SDK 的 OpenXR 会话，在布局使用的 `LOCAL_FLOOR` 空间，以 SDK 给出的预测显示时间调用 `xrLocateViews`。JNI 获取双眼中心，Kotlin 转换坐标约定。片库先切换并经用户确认改善，随后播放开始、两种重置入口和单独叫出控制条也统一取眼位。字幕和弹出卡片随原有布局移动。会话恢复时最多等 400 毫秒，双眼位置仍无效时回退到 SDK 位置，双眼朝向也无法读取时回退到完整 SDK 位姿。摘着头显冷启动后，戴回时会给曾回退的布局补取眼位。追踪会话恢复时还会刷新播放布局原点，保留当前观看角度。

用户实测确认关追踪平躺、长按 Meta 后播放画面和底部控制条位置正常。00:14:02 的播放重置使用 OpenXR 眼位高度 1.39 米，两路 SDK 高度都是 0 米，三路俯仰都是 0°。00:14:15 单独叫出控制条也使用约 1.39 米的眼位。完整的精简日志和验证范围见 `docs/Quest沉浸应用实测.md` 第 8 节。

重置后的观察窗口一旦用到有效眼位，后续缺帧时保留当前布局，避免把临时回退到 SDK 零高度的过程误当成坐标突变。只有眼位失效时，连续采样才读取 SDK 回退位置；摆放日志仍会对照 SDK 两路位姿。

优化版 `1b7d08b` 经用户在头显里复测，关追踪平躺时播放中长按 Meta 后，画面和底部控制条位置正常。本轮长按回调只记录在片库中，开始播放和单独叫出控制条的日志记录了有效眼位。分开的实测结论和日志时间见 `docs/Quest沉浸应用实测.md` 第 8 节。

**下次怎么查。** 把录屏与同时间的持久化日志对上，比较同一参考空间中的双眼视图、SDK 观看者位姿、头实体位姿及面板最终使用的值。一起比较位置、方向、有效标志和会话状态。重置后参考空间可能改变，日志里的 0° 不能单独用来判断人是否平躺。取位姿的改动要分别通过片库、播放开始、播放重置、单独叫出控制条以及会话恢复这些入口验证。

### 代码在哪

都在 `quest_player/app/src/main/java/com/localemby/vrplayer/` 下：

| 文件 | 管什么 |
|---|---|
| `PlayerActivity.kt` | 整个应用唯一的沉浸 Activity：播放、画面摆放、控制条显隐、系统事件、片库面板的显隐和摆放（「片库面板」一节）、从 EmbyJav 交片 / 片库选片都走 `startRequest` |
| `ControlsPanel.kt` | 控制条、圆钮（关闭、片库、分段）、弹出卡片、字幕层；配色常量（片库也用） |
| `ControllerInput.kt` | 手柄：A 暂停、X 片库、B 返回、扳机（带射线检测）、摇杆、握持；片库开着时让出摇杆和握持 |
| `PanelPlacement.kt` | 视线居中、布局朝向、自动摆放、3DoF 位姿校验、重置后的位姿突变判断，可在 Mac 上单测 |
| `RenderViewPose.kt` | 读取并转换 OpenXR 双眼视图，供片库和播放界面摆放。JNI 在 `quest_player/app/src/main/cpp/view_pose.cpp` |
| `VrLog.kt` | 日志同时写 logcat 和头显上的 `vr_log.txt`（隔夜实测后还能取） |
| `emby/EmbyApi.kt`、`EmbyModels.kt`、`VrSession.kt` | 连 Emby（照 `client/lib/emby/emby_client.dart`）、条目和播放信息、本机登录信息（不存密码） |
| `library/Work.kt`、`Library.kt` | 作品规则（照 `client/lib/library/work.dart`）、内存里的片库、续播从哪段开始、组装播放请求 |
| `library/LibraryController.kt`、`LibraryPanel.kt` | 片库的状态和操作、片库面板的界面（Compose） |
| `library/EmbyImages.kt` | 封面、头像的内存 + 磁盘缓存（键规则照 `client/lib/emby/image_cache.dart`） |

**作品规则两份要一致**：Dart（`client/lib/library/work.dart`、`client/lib/ui/vr_actions.dart` 的 `projectionOf`）和 Kotlin（`library/Work.kt`）共用 `client/test/fixtures/work_rules.json`。改任何一边的规则，先改样例，再让两边的测试都过：`client/` 下 `~/flutter-sdks/flutter/bin/flutter test test/work_rules_fixture_test.dart`，`quest_player/` 下 `./gradlew testReleaseUnitTest`。

### 在 Mac 上看片库面板

Quest 没有能跑沉浸应用的模拟器（Meta Spatial Simulator 只支持 2D 应用）。片库面板是纯 Compose，调试包里有一个平面预览入口（`app/src/debug/…/PanelPreviewActivity.kt`，调试包的清单不强制要 Quest 的系统库）：

1. 起假 Emby：`python3 client/integration_test/demo_emby.py 8798`。
2. 开一个 API 34 以上的 arm64 模拟器（数据分区要有 1 GB 空余，包 86 MB），把屏幕调成横向大屏：`adb shell wm size 2700x1700`、`adb shell wm density 320`（用完 `wm size reset`、`wm density reset` 还原）。
3. `./gradlew assembleDebug`，`adb install -r app/build/outputs/apk/debug/app-debug.apk`，`adb shell am start -n com.localemby.vrplayer/.PanelPreviewActivity`。
4. 地址填 `http://10.0.2.2:8798`，用户名密码随便填。模拟器的返回键当 B 键；选片后不播放，只在日志里打「预览：要播 …」。

2026-10-30 在模拟器里看过：登录、首页、VR、详情（多段、续播按钮、分段进度）、演员、搜索小键盘、返回后滚动位置保留。顺带查出并修了：海报缓存目录没建好导致图片全不显示；多段片详情的时长只算了一段；返回后列表跳回顶上。

---

## 7. 用户定的（2026-10-30）

| 问题 | 定了什么 |
|---|---|
| 片库做法 | **Kotlin 重写头显专用片库**（第 4.3 节做法 A） |
| 第一版片库 | 首页、VR、全部、详情 + **搜索番号、演员**；厂牌、系列、标签筛选以后再做 |
| 登录 | **头显里自己登录**（第 4.2 节） |
| 从 Quest 主页打开 | **直接进片库**；从 EmbyJav 交片过来的照旧直接播 |
| 可选观看功能 | 2D 屏幕上下平移、单眼模式、几点看完、握持 + 摇杆换段、快进越按越快、亮度对比度锐化（第 3.3 节） |
| 拖进度条缩略图 | **不要** |
| 配色 | **全部统一成香槟金**（控制条也改） |
| 片库面板摆放 | 叫出来摆到眼前、可抓着挪，不一直跟头 |

还没定、要实测的在 `docs/QA_PENDING.md`。

---

## 8. 主要来源

Meta 官方：
- Spatial SDK 文档索引：https://developers.meta.com/horizon/llmstxt/documentation/spatial-sdk/llms.txt/
- 媒体播放：https://developers.meta.com/horizon/documentation/spatial-sdk/spatial-sdk-media-playback/
- 运行时性能指南（面板开销表）：https://developers.meta.com/horizon/documentation/spatial-sdk/spatial-sdk-runtime-guidelines/
- 合成层（16 层上限）：https://developers.meta.com/horizon/documentation/spatial-sdk/os-compositor-layers/
- 生命周期：https://developers.meta.com/horizon/documentation/spatial-sdk/spatial-sdk-activity-lifecycle/
- 面板分辨率：https://developers.meta.com/horizon/documentation/spatial-sdk/spatial-sdk-2dpanel-resolution/
- 输入组件（搜索框弹键盘）：https://developers.meta.com/horizon/documentation/spatial-sdk/spatial-sdk-ui-input/
- 混合应用：https://developers.meta.com/horizon/documentation/spatial-sdk/hybrid-apps-overview/
- 给现成 2D 应用加沉浸场景：https://developers.meta.com/horizon/documentation/spatial-sdk/add-spatial-sdk-to-app
- 设计规范：位置距离 https://developers.meta.com/horizon/design/mr-design-guideline/ 、字体 https://developers.meta.com/horizon/design/styles_typography/ 、点击目标 https://developers.meta.com/horizon/design/styles_inputs_hit_targets/ 、面板 https://developers.meta.com/horizon/design/panels/
- 官方示例（本机 `_ref/Meta-Spatial-SDK-Samples`）：PremiumMediaSample（结构）、MediaPlayerSample（`onSessionStateChanged`）、UISetSample（片库版式）、HybridSample

播放器和用户评价：
- Skybox 论坛：躺着菜单不跟随 https://forum.skybox.xyz/d/2085 、Emby 直连的评价 https://forum.skybox.xyz/d/3015 、关灯不能用 https://forum.skybox.xyz/d/2861 、键位 https://forum.skybox.xyz/d/952 、屏幕太高 https://forum.skybox.xyz/d/999
- JellyTheatre：https://github.com/valentinp72/JellyTheatre
- JellyQuest：https://github.com/JoeCotellese/JellyQuest
- HereSphere 更新日志：https://heresphere.itch.io/heresphere-vr-video-player-quest-2/devlog
- 躺着用应用（Quest 系统实验功能）：https://www.uploadvr.com/quest-v63-lying-down/

8K 播放：
- media3 版本说明：https://github.com/androidx/media/blob/release/RELEASENOTES.md
- Meta 媒体规格：https://developers.meta.com/horizon/documentation/android-apps/media-requirements/
