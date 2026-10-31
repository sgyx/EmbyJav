# 客户端结构与页面

> 类别：client · 更新：2026-10-29（片库页顶部随滚动收起、保留筛选排序） · 状态：P3-1、P3-2、P3-3 已实现（导航框架、首页、片库、作品详情、搜索、演员、厂牌、系列、标签整理、VR 专区、Quest 布局、DeoVR 跳转）；连真实 Emby 的界面验证和 Quest 实测未完成

## 一图流

```
main.dart  migrateOldWindowsDirs()（改名前的 Windows 数据目录搬过来）→ AppPlatform.init()（认出 Quest，第一帧之前）→ StartupPage：先画界面，再初始化（失败时把错误显示在窗口里）
  ├── MediaKit.ensureInitialized()
  └── SessionStore.restore()  ── 有令牌 → AppShell
                              └─ 没有   → LoginPage ──登录成功──▶ AppShell
AppShell 读片库时连不上 / 令牌失效 ──▶ LoginPage（带原因；令牌还在时只换地址、不填密码也能连）
设置「更换地址」 ──▶ LoginPage（不退出登录）

AppShell（ui/app_shell.dart）
  ├── 选媒体库（默认「视频」）→ LibraryRepository.load() 一次读完全部作品 → 后台 loadSeries() 逐个读合集
  ├── 宽度 ≥ 600（navBreakpoint）：左侧浮起式侧栏 SideNav（首页、片库、演员、厂牌、系列、VR、想要；设置在底部），可收成图标条
  │   窄屏：底部 NavigationBar（首页、片库、演员、想要），设置在首页右上角，厂牌 / 系列 / VR 在片库标题右侧
  ├── HomePage            继续观看 / 最近入库 / 常看演员 / VR 新入库
  ├── LibraryBrowserPage  片库
  ├── VrPage              VR 专区：大横版封面，筛选未看 / 演员，排序入库 / 发行；Quest 上是默认页
  ├── ActorsPage          演员头像网格（含头像覆盖率）
  ├── GroupListPage       厂牌 / 系列列表
  ├── SettingsPage        服务器、重新读取片库、标签整理、外观、退出登录
  ├── ImportPage          导入（只在 Windows 上有；本机运行 backend/cli.py；有待导入时侧栏红点），见 docs/backend/import.md
  └── 想要（P5）目前是占位页

任意页面 ──作品卡片──▶ WorkDetailPage ──播放──▶ PlayerPage
演员头像 / 演员胶囊 ──▶ 演员页（WorkCollectionPage + 演员页头）
厂牌、系列卡片 / 详情页的厂牌、系列 ──▶ WorkCollectionPage
任意页面 ──搜索图标──▶ SearchPage

分层：ui/ → library/ → emby/，ui/ → player/ → emby/
```

依赖方向：`ui/ → library/ → emby/`、`ui/ → player/ → emby/`。`emby/`、`player/` 不准引用 `ui/` 和 `library/`。

## 文件职责

| 文件 | 职责 |
|------|------|
| `client/lib/main.dart` | `StartupPage`：先显示启动页再初始化 media_kit、读登录状态；初始化失败时显示错误和调用栈（远程桌面下 Windows 会白屏，本机正常；这个改动留着排查启动问题）。启动时读回深浅色偏好；`MaterialApp` 用 `theme.dart` 的深浅两套主题，监听 `themeModeSetting` |
| `client/lib/platform.dart` | `AppPlatform`：`isQuest`（Mac 上可用 `--dart-define=QUEST=true` 假装）、`isInstalled`、`launch`、`openWeb`（浏览器打开网页）。安卓实现在 `MainActivity.kt`，Mac 的 `openWeb` 在 `MainFlutterWindow.swift`，Windows 用 rundll32 |
| `client/lib/ui/window_chrome.dart` | 桌面版窗口标题栏跟着界面配色（用户 2026-10-30 嫌系统标题栏不搭）：Windows 把 DWM 标题栏改成界面底色（`windows/runner/flutter_window.cpp`，Windows 11 才能改色）；Mac 标题栏透明、界面铺满，顶部留 28 点同色条给红黄绿按钮（`MainFlutterWindow.swift`），全屏时收起；播放页打开时换成黑色（`windowChromeOverride`） |
| `client/lib/data_dir_migration.dart` | Windows 上程序改名（ProductName localemby → EmbyJav）后数据目录变了：启动时把旧目录里新目录没有的东西搬过去，见 `conventions/pitfalls.md` |
| `client/lib/session_store.dart` | `shared_preferences` 存服务器地址、`userId`、令牌、设备 ID、上次选的媒体库 ID、深浅色偏好和播放器偏好（退出登录时保留）、用户名、最近用过的服务器地址。**不存密码** |
| `client/lib/emby/emby_client.dart` | 全部 Emby 请求，见 `docs/emby/api_usage.md` |
| `client/lib/emby/image_cache.dart` | 封面、头像的磁盘缓存（`EmbyImageCache` + `EmbyImageProvider`），见下文「图片缓存」 |
| `client/lib/emby/models.dart` | `EmbyItem`、`EmbyPerson`、`PlaybackTicket`、`ExternalSubtitle` |
| `client/lib/library/work.dart` | **JAV 专属**：`codeKey` / `searchKey` 番号规范化、`WorkVersion`（从文件夹或文件名后缀认版本）、`Work`（同番号合并的一部作品）、`groupWorks` |
| `client/lib/library/library_repository.dart` | **JAV 专属**：一次读完媒体库、按番号归并、本地筛选 / 排序 / 搜索（`query` 可限定在一组作品里）、继续观看、演员统计与常合作演员、厂牌分组、系列（合集）读取与反查、标签整理开关 |
| `client/lib/library/wants.dart`、`web_image.dart` | **JAV 专属**：想要清单和订阅的数据、规则、存进 Emby（`WantsStore`）；库外作品封面（走代理、落盘）。见 `docs/client/wants.md` |
| `client/lib/library/avatar_fill.dart`、`gfriends.dart` | **JAV 专属**：补演员头像（检查、补、撤回最近一批，清单在程序数据目录 `avatar_backup/`）；Gfriends 索引和下载，访问 GitHub 单独配代理。见 `docs/tools/gfriends_avatars.md` |
| `client/lib/library/tag_map.dart` | **JAV 专属**：标签整理规则（拆分、繁简 / 日文新字体转换、同义词、丢弃表），见下文「演员、厂牌、系列、标签」 |
| `client/lib/player/playback_session.dart` | 播放、上报、字幕，见 `docs/client/playback.md` |
| `client/lib/player/vr_handoff.dart` | Quest 上把片交给 EmbyJav VR（`vrPlayerUri` / `playInVrPlayer`）或 4XVR / Skybox（`hintedUrl` 地址带投影标记、`playByView`）；`QuestPlayer`、`VrProjection`。见 `docs/client/playback.md`「Quest3 / VR」 |
| `client/lib/ui/app_shell.dart` | `AppServices`（各页面共用的 client / store / repo，以及打开详情、搜索的方法）、导航框架、读库进度和失败重试 |
| `client/lib/ui/home_page.dart` | 首页四块 |
| `client/lib/ui/library_browser_page.dart` | 快速筛选（未看、看到一半、中文字幕、4K、VR、多段）、演员 / 厂牌 / 年份筛选（带搜索的底部弹层）、排序。往下滑整个顶部（搜索框、标题、筛选区）收起，往上滑一点筛选区浮回来（`PageScaffold` 的 `slivers` + `floating`）。筛选和排序存在所在路由的 `PageStorage` 里：切标签页时这个页面会被拆掉，切回来接着用；重启 App 回到默认 |
| `client/lib/ui/work_detail_page.dart` | 顶部氛围光（`_Ambient`：同一张封面极小解码再拉大、渐隐进底色）；封面、资料（英文小标「厂牌 · 年份」、番号特大标题、标题、事实行 `_FactStrip`（厂牌 / 系列可点、发行、时长）、加大的播放按钮（继续 / 从头）、演员胶囊（可点）、版本切换（`Pill`）、`#` 标签）、分段列表（抬起的表面、大号序号 01/02，最宽 892）、同系列作品、同演员作品。窗口宽 ≥ 760 时左封面右资料，内容最宽 1280 |
| `client/lib/ui/search_page.dart` | 输入即搜；顶部是和一级页面同款的胶囊输入框 |
| `client/lib/ui/settings_page.dart` | 分组卡片（`SettingsGroup` / `SettingsRow`，最宽 720）：连接（服务器、更换地址）；片库（重新读取、标签整理、演员头像、图片缓存）；导入与维护（只在 Windows 上：导入与刮削、片库体检、备份）；外观（跟随系统 / 浅色 / 深色）；退出登录 |
| `client/lib/ui/library_health_page.dart` | 设置 → 片库体检（只在 Windows 上有）：按类列出杂项和问题文件，勾选的移到备份，撤回上次清理。见 `docs/backend/health.md` |
| `client/lib/ui/wants_page.dart`、`wants_actions.dart` | 想要页（检查新片、手动添加、订阅管理、三个分组）；检查新片、演员页「库外作品」、共用的 `WantRow`。见 `docs/client/wants.md` |
| `client/lib/ui/backups_page.dart` | 设置 → 备份（只在 Windows 上有）：按类列出导入、片库体检、补 tvshow.nfo 的备份批次，删除（有视频的要多勾一下确认） |
| `client/lib/ui/avatar_page.dart` | 设置 → 演员头像：代理、检查（进度、四种状态统计、要补的演员列表）、补全 / 先补 20 位、撤回上一批；不是管理员时只能检查 |
| `client/lib/ui/actors_page.dart` | 演员列表（按名字过滤、按作品数 / 最近入库 / 名字排序、头像覆盖率；和片库一样往下滑顶部收起、往上滑一点筛选区回来）、`ActorTile`、演员页（`actorPage`：头像、统计、常合作演员 + 作品网格） |
| `client/lib/ui/group_list_page.dart` | 厂牌、系列列表：并排三张海报的卡片，异步加载（系列要等合集读完） |
| `client/lib/ui/work_collection_page.dart` | 一组作品的页面（演员、厂牌、系列共用）：可自定义页头 + 筛选（未看、看到一半、中文字幕、VR）+ 排序（默认发行日期）+ 网格，页头跟着网格滚 |
| `client/lib/ui/vr_page.dart` | VR 专区 |
| `client/lib/ui/fast_scroller.dart` | `FastScroller`：右侧快速拖动条，各端共用。滑动时出现、停下 1.5 秒淡出，桌面上鼠标移到右边也出现；按住滑块拖或点轨道直接跳，按住时变金色变粗；没出现时不拦触摸，内容不到两屏不显示；包住的滚动视图关掉 Flutter 自带的滚动条。用在 `PageScaffold` 的 slivers 模式（片库、演员）、`WorkCollectionPage`（单个演员、厂牌、系列的作品）、VR 专区、厂牌 / 系列列表 |
| `client/lib/ui/vr_actions.dart` | `projectionOf`（按标签判断投影，JAV 约定所以放在 ui 层而不是 player 层）、`handOffVr`（跳转提示和报错） |
| `client/lib/backend/import_settings.dart` | 导入与刮削设置（文件夹、代理、字幕、高清封面、翻译、站点地址），写成 JSON 给导入工具；`normalizeProxy`（代理存成 `127.0.0.1:7897`，不要求写 `http://`） |
| `client/lib/backend/import_tool.dart` | 找导入工具（安装版的 `tools\embyjav-tool\embyjav-tool.exe`；开发时 `backend/cli.py`），按需运行、按行读 JSON（进度和结果） |
| `client/lib/ui/import_link.dart` | 设置读写、每次运行前写设置文件、待导入数（侧栏红点）；不轮询 |
| `client/lib/ui/import_page.dart` | 导入页：预览分组（需要填番号 / 可导入 / 下载中 / 已跳过）、改番号、冲突处理、导入进度、撤回上一批；导入和撤回后用本机的 Emby 登录通知扫描；没设置时引导去设置 |
| `client/lib/ui/import_settings_page.dart` | 设置 → 导入与刮削（只在 Windows 上有）：两个文件夹（可点「选择…」）、代理、字幕、高清封面、翻译引擎和密钥、站点地址（每个刮削站点的地址和开关，默认地址从导入工具的 `sites` 命令取） |
| `client/lib/ui/exit_guard.dart` | 安卓二次返回退出，见「返回与退出」 |
| `client/lib/ui/tag_review_page.dart` | 标签整理：把映射表套在当前片库上，列出合并、丢弃、不变的标签，开关「使用整理后的标签」 |
| `client/lib/ui/theme.dart` | 视觉风格：`AppTokens`（深浅两套颜色、圆角、控件高度）和 `buildTheme`；`Glass`（毛玻璃，安卓 / Quest 上不模糊，见 `cheapGlass`）、`eyebrowStyle`（英文小标）；`themeModeSetting`（当前深浅色模式，全局 `ValueNotifier`） |
| `client/lib/ui/side_nav.dart` | 宽屏侧栏：抬起一档的圆角面板，顶部字标 `BrandMark` + EmbyJav + 片库名，可收成图标条（收起时点字标展开）；悬停 / 选中只铺淡色，选中项图标用强调色 |
| `client/lib/ui/widgets.dart` | 共用控件：`PageScaffold`（胶囊搜索 + 英文小标 + 大标题，代替 AppBar；小标按标题查 `pageEyebrows`；给 `slivers` 时顶部跟着内容滚，`floating` 往上滑一点就浮回来，用的是 `SliverFloatingHeader`，不用预先知道高度）、`SubpageBar`（二级页面顶部：返回按钮 + 标题或输入框）、`RoundIconButton`（毛玻璃圆钮）、`BackGlassButton`（返回：细左尖角）、`BrandMark`（字标：就是应用图标，图片 `assets/brand_mark.png`，由 `packaging/icons/make_icons.swift` 生成）、`HoverLift`（作品卡片：悬停封面浮起、按下缩一下）、`EmptyHint`（空状态）、`FilterPanel` / `FilterDivider` / `SortButtons`（筛选区；数量和排序放得下时一行，放不下排序整排换到下一行，不再一行里从右往左滚，手机上「入库时间」被挡住过）、`InlineSearchField`、`GroupTile`、`WorkSliverGrid`、`SearchPill`、`HoverSurface`（悬停淡色外圈）、`Pill`（筛选胶囊）、`PosterCard`（竖版）、`WideCard`（横版）、`WorkGrid`、`CardRow`、`Section`、`PersonAvatar`、`NetImage`、时间格式化 |
| `client/lib/ui/login_page.dart` | 登录兼「换地址」：服务器地址 + 用户名 + 密码（标签在输入框上方），预填上次的地址和用户名，最近用过的地址（最多 5 个）列成胶囊点一下就填上；`notice` 显示为什么来到这里。还留着令牌时密码可以不填，用原令牌在新地址上验证（在家内网地址 ↔ 在外面 Tailscale 地址来回切换） |
| `client/lib/ui/player_page.dart` | **固定深色**（不跟随 App 设置，黑边旁边放浅色控件太刺眼）；`PlayerPart` 播放列表（多段片各段），每段一个播放会话，播完倒数接下一段；全屏；读写播放器偏好；`fromStart` 用于「从头播放」 |
| `client/lib/ui/player_controls.dart` | `PlayerView`：画面 + 自己画的控制层（顶栏、`SeekBar`、底栏、倍速 / 字幕与音轨 / 字幕样式 / 画面与信息面板、提示、鼠标触屏键盘交互），见 `docs/client/playback.md`「播放页」 |
| `client/lib/ui/player_prefs.dart` | `SubtitleStyle` / `PlayerPrefs`（字幕样式、音量，存本机）、`SubtitleOverlay`（自绘字幕）、倍速档位、时间格式、画面区域计算 |

## Quest 布局

- Quest 跑的是安卓版，`AppPlatform.isQuest` 为真时：默认页是 VR 专区；整个 App 的字放大到 1.15 倍（`main.dart` 的 `builder`）；VR 专区卡片最宽 440（其他设备 380）。
- **Quest 上固定用侧栏布局**（`widgets.dart` 的 `useWideLayout`；手机布局、留白、首页和片库的窄屏入口都按它判断）：2026-10-29 实测 Quest 上显示成了手机样式，
  平面窗口的逻辑宽度可能不到 `navBreakpoint`（具体多宽没量到）。不能改 `navBreakpoint`，那样手机横屏也会变。
  另外 `AndroidManifest.xml` 里给 `MainActivity` 声明了默认窗口 `<layout android:defaultWidth="1024dp" android:defaultHeight="640dp">`，让 Quest 打开就是横屏宽窗口（**待实测**是否生效）。
  `layout_test.dart` 按 Quest 跑了 480×720、1024×640 两种窗口（带侧栏）。
- 详情页 VR 片：Quest 上是「在 EmbyJav VR 播放」（主按钮，能续播）+「用 4XVR」+「用 Skybox」；分段列表点哪段，EmbyJav VR 从哪段开始。其他设备只有「在本机播放（平面）」。
- 详情页普通片：Quest 上在直接播放（继续 / 从头）后面多「在 EmbyJav VR 播放」「用 4XVR」「用 Skybox」（交给 4XVR / Skybox 不标已看，`docs/client/playback.md`「Quest3 / VR」）。

## 视觉风格「暗房画廊」

2026-10-28 改版（用户要「有高级感、有设计感，但偏简约」）。之前参考 peach 的中性灰 + 蓝色，用户觉得太普通。现在是三种风格的组合：

| 来源 | 落在哪里 |
|------|---------|
| **画廊**：界面退后，封面是展品 | 暖调墨黑（深色 `#0C0C0D`）/ 纸白（浅色 `#F6F4F0`）底色，文字同色相不用纯黑纯白；分隔线用半透明细线（0.8px）；内容靠留白分段 |
| **影院**：封面带出氛围 | 详情页顶部是封面化开的一片氛围光，往下渐隐；浮在图上的控件（返回、字幕按钮）是毛玻璃圆钮；封面角标一律半透明黑底白字 |
| **杂志**：排版有层次 | 一级页面大标题（30px 粗体）上方一行拉开字距的英文小标（HOME、LIBRARY）；详情页番号 46px 特大粗体、字距收紧；事实行「小标签在上、值在下」；读数用等宽数字（`tabular`） |

- **唯一的强调色是香槟金**（深色 `#D9B98A`、浅色 `#9A7445`），只给主按钮（播放）、进度条、选中项的图标、悬停时的番号。选中的筛选胶囊仍是实心反色，不用金色，免得到处都是金色。
- 深浅两套，默认跟随系统；设置页「外观」可手动固定，存在本机（`SessionStore.themeMode`）。
- **没有水波纹**：`splashFactory: NoSplash`。悬停和按下只铺一层淡色（`AppTokens.hover`）；作品卡片用 `HoverLift`：悬停封面放大 2.5% 加投影、番号变金色，按下整张缩到 97%（手机、Quest 没有悬停，靠这个反馈）。各状态下卡片的外圈尺寸不变（6px，网格按它对齐）。
- 圆角分档：角标 5、控件 10、封面 10、浮层 / 分组卡片 16、侧栏面板 20；按钮、胶囊、搜索框一律整圆。
- 返回按钮是 `BackGlassButton`（`arrow_back_ios_new_rounded` 细左尖角 + 毛玻璃圆钮，四端一样），不要再用 Material 的 `Icons.arrow_back`。
- 页面不用 AppBar：一级页面顶部胶囊搜索框，下面是小标 + 大标题；推进来的二级页面用 `SubpageBar`。
- 手机底栏是自己画的 `_TabBar`（`app_shell.dart`），不用 Material `NavigationBar`（胶囊指示器太像模板）。
- 颜色、圆角一律从 `AppTokens` 取，不要在页面里写死颜色。例外：封面上的角标、看过标记固定半透明黑底白字（压在任何封面上都要看得清，和深浅主题无关）。
- 应用图标还没设计（各平台仍是 Flutter 默认图标）。给设计师或 AI 的背景资料在 `docs/图标设计背景说明.md`，配色只从上面的色板取；图标定下来后界面里的字标 `BrandMark` 跟着换成一样的。

### 多端（Mac、Windows、安卓手机、Quest）

- **模糊有开销**：`Glass` 在安卓（含 Quest）上不做实时模糊（`cheapGlass`），换成更不透明的同色。Quest 渲染分辨率高，`BackdropFilter` 每帧重算，不值得。
- **氛围光不用实时模糊整页**：`_Ambient` 把封面按 40px 宽解码再拉大（本身就是柔和色块），只在这一块上加一个小半径模糊；必须 `ClipRect`，不然模糊往外渗，底边多出一道线（2026-10-28 出过）。
- 悬停效果只在有鼠标的 Mac / Windows 上看得到，所有可点的东西都要有按下或选中的反馈，不能只靠悬停。
- Quest 上字放大 1.15 倍、卡片更大；新控件都要过 `layout_test.dart` 的 4 种窗口 × 3 种字号。
- `SelectableText` 不要设 `maxLines`：它按最大行数预留高度，短标题下面空一大块（2026-10-28 详情页出过）。

### 改界面后怎么看效果

- `client/integration_test/run_tour.sh`：起假 Emby（`integration_test/demo_emby.py`，虚构数据、代码画的抽象海报）→ 把 Mac 版 App 的服务器地址临时指过去（令牌不动，跑完整份还原）→ 在真实 App 里依次打开首页、详情（单段 / 多段）、片库、演员、厂牌、VR、设置（深浅各一遍）和手机布局，存成 PNG 到 `_scratch/shots/latest/`。
- 截图是 App 自己把画面渲染成 PNG（`RenderRepaintBoundary.toImage`），不用 `screencapture`：本机终端没有录屏权限。排版尺寸在测试里指定（桌面 1280×820、手机 390×844），和窗口大小无关。
- 跑之前 Mac 版不要开着（同一个沙盒、同一份设置）。

- 固定高度的格子（网格比例、`CardRow` 行高）里，封面 / 头像用 `Expanded` 吃掉剩余高度，不要用固定宽高比：字放大时固定比例会把标题挤出格子（2026-10-28 VR 专区出现过）。改界面后跑一遍 `layout_test.dart`。
- 侧栏按「面板里面实际多宽」决定显示文字（为了展开动画中不溢出）。阈值要扣掉内边距**和边框**：Container 把边框也算进内边距，漏算时文字永远不显示（2026-10-28 出过，`side_nav_test.dart` 守着）。
- 宽度会动画变化的容器（侧栏）按 `LayoutBuilder` 给的实际宽度决定显示什么，不要只看目标状态。
- 行里放名字、标题这类长度不定的文字，一律 `Expanded` / `Flexible` 或限宽 + `maxLines: 1` + 省略号（`Section` 标题、页面大标题、`Pill`、演员胶囊）。2026-10-28 手机上「同系列：彼女のお姉さんは…」溢出过。`layout_test.dart` 的测试数据故意用长名字。

## 返回与退出（安卓）

- **关掉预测性返回**：安卓 16 起系统默认开启，Flutter 的安卓默认页面切换（`PredictiveBackPageTransitionsBuilder`）会跟着手势把当前页缩小、松手才返回，用户觉得别扭。`AndroidManifest.xml` 设 `enableOnBackInvokedCallback="false"`，`theme.dart` 的安卓页面切换换成 `FadeForwardsPageTransitionsBuilder`。
- **二次返回退出**：`ExitGuard`（`ui/exit_guard.dart`）套在主框架和作为最底层页面的登录页外面。主框架里不在默认页（手机首页、Quest 的 VR 专区）时先回默认页；在默认页按返回提示「再按一次返回键退出」，两秒内再按才退出。

## 片库为什么一次读完、放在内存里

- 「视频」库约两千部，一次分页读完（`EmbyClient.allWorks`，每页 500）后，筛选、排序、搜索、同番号合并都在本地做，切换筛选是瞬时的。
- **只放内存，不落盘**，App 重启或在设置里点「重新读取」时重新拉。这不违反「客户端不存片库副本」：没有持久化的副本，数据源仍然只有 Emby。
- 观看状态在读库那一刻定格。播放回来后，详情页会重新取当前版本（`client.item` / `client.segments`），首页的「继续观看」每次进首页都重新请求；片库网格上的进度条要等「重新读取」才更新。

## 图片缓存

- 封面、头像都经过 `EmbyImageProvider` → `EmbyImageCache.load`：先查磁盘，没有再下载（直连、10 秒连接超时），写临时文件再改名落盘。
- **缓存键不含服务器地址**：`{条目 ID}_{图片类型}{序号}_{Emby 图片 tag}_w{宽度}`。在家用内网地址、在外面用 Tailscale 地址看到的同一部片、同一位演员只存一份；Emby 换图后 tag 变了，自然取新图。没有 tag 的地址不缓存。内存缓存（Flutter 的 ImageCache）也按这个键认图。
- 目录：系统缓存目录下的 `emby_images/`（macOS 在 `~/Library/Containers/com.localemby.localemby/Data/Library/Caches/…`）。**不设上限、不自动清理**（用户决定，2026-10-28）；设置页「图片缓存」显示占用、可手动清除。
- 只缓存图片，不缓存片库数据，不违反「Emby 是唯一数据源」。
- **宽度要固定**：宽度在键里，按显示大小要图的话换个窗口大小、换个页面就是另一张图。演员头像一律按 `PersonAvatar.fetchWidth`（240）要；竖版海报一律 `posterFetchWidth`（360，片库卡片和厂牌、系列的小封面共用一份，小的地方用 decodeWidth 缩小解码），横版背景图 640 / 1200。别再写 `maxWidth: 显示宽度 * n` 这种（2026-10-28 演员页按窗口宽度算头像大小，同一位演员反复下载）。
- **取不到的图记一天**：Emby 回 404 / 500 时在缓存目录写 `{键}.failed`，一天内不再请求，直接显示占位。外链头像 NAS 连不上时 Emby 要等超时才回 500，不记的话每次都重等。断网、连不上不记；清除缓存会一起清掉；补了头像 tag 变了，不受影响。

## 作品（Work）的规则

| 规则 | 实现 |
|------|------|
| 同一部作品 | 按 `codeKey(ProviderIds.num ?? Name)` 归并：大写、`_` 和空格换成 `-`、数字去前导零 |
| 版本标记 | 在文件夹名或文件名里定位番号，看它后面的后缀：`C` / `CH` → 中文字幕，`UC` / `U` → 无码，`4K` / `2160P` → 4K，都没有 → 原版 |
| 主版本 | 有演员资料的优先，其次中文字幕版、原版、4K；卡片和详情页的资料取自主版本 |
| VR | 番号前缀含 `VR`，或带 `VR` 标签 |
| 中文字幕 | 有中文字幕版本，或标签含「中文字幕」「内嵌字幕」 |
| 看过 / 看到一半 | 单文件片看 `UserData.Played` / `PlaybackPositionTicks`；多段片看剧集的 `UnplayedItemCount` 和 `RecursiveItemCount` |
| 搜索 | 纯字母数字的输入按番号比对（忽略大小写、连字符、前导零）；含中文、日文的输入只比对演员、标题、厂牌 |

番号本身仍然读 Emby 的外部 ID `num`，这里只做规范化和后缀识别，不从文件名里识别番号。

## 演员、厂牌、系列、标签

| 项目 | 规则 |
|------|------|
| 演员 | 按名字归并（同名即同一人，别名要等 P5 小数据库）。作品数、VR 数、看过数、最近入库；头像取任意一部作品里带 `PrimaryImageTag` 的那条记录。列表页的「有头像 X / Y」就是覆盖率 |
| 常合作演员 | 和这位演员同时出现在同一部作品里的次数，取前 12 |
| 厂牌 | `Studios` 分组，按作品数排，组内新入库在前 |
| 系列 | Emby 合集（BoxSet，来自 NFO 的 `<set>`）。合集不属于媒体库、作品也查不到自己在哪个合集，只能逐个读成员：读完片库后在后台 6 个并发读（`loadSeries`），只留成员在本库里的合集（电影库的合集会被过滤掉）。读完缓存到下次「重新读取」 |
| 标签整理 | `tag_map.dart`：逗号拼起来的拆开 → 繁体、日文新字体转简体，全角转半角 → 查丢弃表（画质 / 版本、发行平台、电影刮削器带进来的类型）和同义词表。**默认关闭**，用户在「设置 → 标签整理」核对后打开（P3 设计决定第 3 条）；开关存在 `SessionStore`。只影响显示和筛选（`repo.tagsOf`），VR / 中文字幕 / 4K 判断仍用原始标签 |

改映射表：直接改 `tag_map.dart` 的 `_synonyms` / 丢弃表，键可以写繁体或日文（查找前会规范化），`browse_test.dart` 加用例。

## 状态管理

`StatefulWidget` + `setState`。各页面共用的东西放在 `AppServices`（`app_shell.dart`），通过构造参数传下去，没有引入状态管理库。
引入状态管理库前先登记到 `docs/QA_PENDING.md` 与用户确认。

## 测试

| 文件 | 内容 |
|------|------|
| `client/test/widget_test.dart` | `EmbyItem.fromJson`：Series 识别、番号取外部 ID、演员、续播位置换算 |
| `client/test/library_test.dart` | 番号规范化、版本后缀识别（含番号里本身带 C、文件夹缺前导零）、同番号合并与主版本、VR / 多段 / 看过 / 看到一半、筛选、排序、搜索 |
| `client/test/subtitle_test.dart` | 本机假 Emby：只列外挂文本字幕，字幕地址拼接 |
| `client/test/browse_test.dart` | 标签整理（繁简、日文、同义词、丢弃、拆分）；本机假 Emby 上的演员统计与常合作演员、厂牌分组、标签筛选开关、系列只留本库合集并能反查 |
| `client/integration_test/tour_test.dart` | 不是断言测试，是界面巡检截图（见「视觉风格 → 改界面后怎么看效果」）；`flutter test` 默认不跑它，用 `run_tour.sh` |
| `client/test/layout_test.dart` | 布局冒烟：13 个页面 × 4 种窗口（手机 390、640、Mac 默认 800、Quest 1280）× 3 种字号（1.0 / 1.15 / 1.4）不能溢出；宽屏带侧栏。网络请求在测试里都失败，所以「继续观看」卡片、分段列表、系列列表这些要连 Emby 才有的内容没覆盖；播放页没覆盖 |
| `client/test/vr_test.dart` | 直传地址补扩展名；交给 4XVR 的地址带投影标记；交给 EmbyJav VR 的参数和 `PlayRequest.kt` 对得上；按标签判断投影 |
| `client/test/connection_test.dart` | 连不上时的异常和文案（不含 Socket 原文）、Emby 长堆栈只留第一行、换地址时带原令牌验证。要真的发网络请求，**不能和 testWidgets 放一个文件**（那会把 HttpClient 换成一律返回 400 的假实现） |
| `client/test/login_page_test.dart` | 最近地址去重和排序；登录页显示原因、预填用户名、列出最近地址、点胶囊换地址 |
| `client/test/import_tool_test.dart` | 客户端 → 真的 `backend/cli.py` → 假刮削：状态、预览、改番号、导入带进度、撤回、没设置文件夹的中文原因；设置 JSON 和导入工具对得上。要真的起进程，不和 testWidgets 放一起 |
| `client/test/library_page_test.dart` | 片库页（手机 390 宽）：切走再切回来筛选和排序还在；排序每一项都完整在屏幕里；往下滑顶部收起、往上滑一点筛选区回来 |
| `client/test/exit_guard_test.dart` | 安卓上返回：先交给 onBack（回首页），再提示，两秒内第二次才退出 |
| `client/test/image_cache_test.dart` | 换地址缓存键不变、换图键变、没 tag 不缓存；第一次下载落盘、换地址直接读磁盘；要真的发网络请求，不和 testWidgets 放一起 |
| `client/test/login_check_test.dart` | 连真实 Emby 用不存在的账号登录，期望 401（证明请求没被代理拦成 502）。不传 `--dart-define=EMBY=…` 时跳过 |

## 怎么改 / 怎么新增

**加一个页面：**

1. 放在 `client/lib/ui/`，构造参数接收 `AppServices`。
2. 作品数据从 `services.repo` 取；需要新的 Emby 接口先加到接口层（`docs/emby/api_usage.md`）。
3. 打开作品用 `services.openWork(context, work)`，播放 push `PlayerPage(client:, itemId:, title:, fromStart:)`。
4. 要出现在导航里的，加到 `app_shell.dart` 的 `_Dest` 和 `_page`；手机底部只放 4 个，其余从片库或首页进入。
5. 更新本篇的一图流和文件职责表。

**加一个筛选条件：** 在 `library_repository.dart` 的 `WorkFlag`（开关）或 `WorkQuery`（下拉）加字段，`query()` 里加判断，`library_test.dart` 加用例。

**加一个本地设置：** 在 `SessionStore` 加 key 常量和读写方法。只存 Emby 存不下的东西，不持久化片库数据。

## 约定与禁止事项

- ❌ 禁止在 `emby/`、`player/` 里写 JAV 专属逻辑（番号合并、VR 判断、标签映射），这些放 `library/`。
  原因：方案里这两层要给以后的「普通影视」界面复用（`docs/方案.md` 5.3）。
- ❌ 禁止把片库数据写到磁盘缓存。原因：Emby 是唯一数据源，落盘的副本会和 Infuse 等客户端对不上。
- ❌ 禁止保存用户密码。原因：令牌够用；令牌失效时让用户重新登录。
- ✅ 界面文案用中文。
- ❌ 禁止在页面里写死颜色或直接用 Material 默认的 InkWell 水波纹。原因：用户要的是不像模板程序的现代风格（2026-10-28），颜色和交互统一走 `AppTokens`、`HoverSurface`。

## 已知风险 / 待确认

见 `docs/QA_PENDING.md`。
