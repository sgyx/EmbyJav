# QA_PENDING

> 知识库主入口：`docs/index.json`

本文件记录 AI 在编写 / 修改代码 / 审查文档时遇到的不确定项。
**用户确认后**，由 AI 把答复回填到对应 `docs/<category>/<file>.md`（涉及方案的同时回填 `docs/方案.md`），并把条目移到「已解决」归档区。

---

## 待确认

### [2026-10-29] Quest：宽屏布局、普通片交给 DeoVR / Skybox 待实测

2026-10-29 Quest 3 实测反馈后改的，都没在 Quest 上跑过（Mac 上只连着一台安卓手机）：
1. 打开 App 是不是侧栏布局；用 `adb shell dumpsys activity top` 看窗口的 `w…dp`，记下 Quest 平面窗口的实际宽度，
   确认 `AndroidManifest.xml` 里 `<layout android:defaultWidth="1024dp" …>` 有没有生效（`docs/client/structure.md`「Quest 布局」）。
2. 普通片「在 DeoVR 播放」是不是平面大屏（JSON `screenType: flat`、`stereoMode: off` 是按 DeoVR 格式推的）；多段片片单能切段。
3. 普通片「用 Skybox」会不会被当成 VR 片显示。
4. 交给 DeoVR / Skybox 后 Emby 里**不应**标成已看，Infuse 的续播位置不变。

### [2026-10-29] Quest 播放方向：继续用 DeoVR，还是自己做 VR 播放

用户觉得 DeoVR 除了多段片单都不好用。调研（`docs/client/quest_players.md`）结论：没有现成播放器能同时被拉起、多段连播、把位置报回 Emby。
**用户 2026-10-29 晚实测后定：以自己做的播放器为主，控制体验对齐 Skybox / 4XVR 后完全替代，4XVR 兜底**（结果见 `quest_players.md`「实测结果和方向」）。用户要了全部 7 项（屏幕距离和大小、手柄快进 / 音量、字幕、面板自动隐藏、倍速、躺着看、记住投影），当晚做了第一版并试过：「基本没问题，还有很多细节问题」，细节待逐条记下来改。
观看体验对齐后，片库也搬进沉浸式（用户定），还没设计。
原先：**用户 2026-10-29 定：先验证 4XVR，体验还不好再自己做。** App 里已加「用 4XVR」，验证步骤见 `quest_players.md`「先验证 4XVR」。
同一天又按用户要求做了自己的最小可用播放器 `quest_player/`（只编译过，没在 Quest 上跑过），当晚和 4XVR 一起测（`docs/Quest4XVR测试.md` 第 5.6 节）。下面几条等 4XVR 的结果出来再看：
1. 先做「阶段 0」（1 天）：在 Quest 上装 Meta Spatial SDK 官方示例，换成一部 8K 片的 Emby 直传地址，看流不流畅；顺利就自己做（最小可用版估计 5–8 天）。
2. 要不要先给 DeoVR 接 Remote Control API 做过渡（估计 1–2 天，能报进度、能续播，但还是 DeoVR）。
3. 在 Quest 上跑 `quest_players.md` 末尾的命令，确认 SKYBOX、4XVR 的实际拉起方式。

### [2026-10-29] 新播放页还没在安卓手机、Quest 上试

播放控制层改版（`docs/client/playback.md`「播放页」）在 Windows 上连真实 Emby 验证过：鼠标、键盘、倍速、字幕面板与样式、
信息面板、自动隐藏、多段接着播；手机竖屏 / 横屏的布局和双击快进是在 Windows 上按手机尺寸、模拟触屏跑的。
**没在真机上试**：安卓手机的触屏手势（双击、长按 2 倍速）、横屏全屏沉浸；Quest 手柄射线点画面会被当成触屏还是鼠标（决定单击是暂停还是显示控制栏）。

### [2026-10-28] Emby 网页端搜索搜不到「视频」库

用户反馈：「视频」库关闭元数据存储方式（P1 ①）以后，Emby 网页端搜索失效。
接口实测（只读）：`SearchTerm=pred` / `PRED-792` / `葵つかさ` 都是 0 条，`NameStartsWith=pred` 有 71 条；
电影库 `1917`、`Strong` 能搜到，中文部分匹配（`勇士`）搜不到。
「视频」库 `MetadataSavers: []`、`SaveLocalMetadata: false`。原因未确认，详见 `docs/Windows夜间测试.md` 第 8 节「用户反馈」4。
2026-10-29 加了只读排查脚本 `tools/emby_search_check.py`，放进当晚的 `docs/Quest4XVR测试.md` 第 5.5 节跑；会改东西的试验等结果出来、用户同意后再做。
**2026-10-29 晚排查结果**（`docs/Quest4XVR测试.md` 第 7 节）：「视频」库的库选项 **`ExcludeFromSearch=True`**（电影、剧集、合集库都是 False），
不限定库的搜法全是 0、限定在视频库里能搜到，和这个设置对得上；和 NFO 写回（`MetadataSavers`）无关的可能性大。
**待用户决定**：在 Emby 网页端「媒体库 → 视频 → 编辑」里把排除搜索的选项关掉试一下（只改搜索范围，不碰 NAS 上的文件、不开 NFO 写回）。改了能搜到就结案。

### [2026-10-28] P3-1 还没连真实 Emby 验证界面

代码完成、`flutter test` 通过，但 2026-10-28 在 Mac 上测试时连不上 Emby：Tailscale 显示 NAS 在线（`tailscale ping` 经旧金山中转约 350ms 能通），
但 8096（Emby）和 5000（DSM）端口都没有响应。需要用户确认 NAS 和 Emby 是否正常，或回家在内网测。待验证项：
版本合并是否正确（如 `ABF-007` 和 `ABF-007-C`）、各筛选的数量（VR 约 215 部）、继续观看是否对、首次读库耗时。

### [2026-10-28] 演员头像覆盖率

P3 设计决定缺头像的用 Gfriends 补（`docs/P3界面设计.md`）。客户端演员页已显示「有头像 X / Y」；
补头像已搬进客户端「设置 → 演员头像」（`docs/tools/gfriends_avatars.md`），Mac、Windows 都能用，**待用户实际补一次**：
先「检查」看统计，再「先补前 20 位试试」确认 Emby 接受 base64 上传、演员页头像出来了，最后补全部。要管理员账号，代理填能访问 GitHub 的那个。
Gfriends 多个目录都有同一人时取哪张（现在是优先 `AI-Fix`，其次目录顺序第一个）是推断的，看效果再调。

已知一类坏头像（2026-10-28 实测）：部分演员的图片在 Emby 里是外链（如 `seejav.cyou`），NAS 不走代理连不上，
Emby 请求图片时直接返回 500，客户端显示灰色占位。摸底时把这类单独统计出来，用 Gfriends 补成本地图片。

### [2026-10-28] 检查新片：r18.dev 是个人站点

用户比较后选定 r18.dev（作品列表）+ jav321（演员名换编号），都是公开页面、不用过验证（`docs/client/wants.md`「新片来源」）。
r18.dev 哪天停了：现在会自动退回 jav321 演员页（慢）；长期备选是申请 DMM 官方 API。无码片（一本道、加勒比）订阅不到，只能手动加。

### [2026-10-28] 想要清单存进 Emby 的 DisplayPreferences 待实测

`/DisplayPreferences/embyjav-wants?UserId=…&Client=embyjav` 读写在假 Emby 上测过，真实 Emby 4.9 上没试。
验证：在一台设备订阅一位演员、手动加一个番号，到另一台设备打开「想要」看是否一样。

### [2026-10-28] Windows 安装包和导入待实测

代码完成：JavSP 已并入（`backend/javsp/`），导入工具打包成 exe 随安装程序带，设置都在客户端里。
在 Mac 上用 PyInstaller 打包后，对真实番号跑过一次导入（刮削、移动、NFO、封面、字幕都对）。还没验证的：
1. GitHub Actions 第一次跑：Flutter 3.47.8、PyInstaller、Inno Setup 在 windows-latest 上都能装上；安装程序能生成并发到 Releases。
2. 装好后在 Windows 上：侧栏有「导入」；设置里选两个文件夹、填代理；预览正常。
3. **调用导入工具时不闪黑色窗口**（打包成无窗口程序，`cli.py` 自己接上管道）；如果读不到输出，改回有窗口程序或换别的传输方式。
4. 真导入一部：刮削走代理正常、`Z:\临时` → `Z:\视频` 是瞬间移动、Emby 扫描后出现、撤回能复原。
5. Emby 扫描用的是客户端的登录，`sgyx` 要是 Emby 管理员；不是的话导入页会提示手动扫描。
6. 番号回归：`backend\check_codes.py`（开发用，读 `.env`）。

### [已解决 2026-10-28] P2 需要 Windows 上 JavSP 的实际配置

用户给了 `config.yml`（含个人翻译密钥，未进仓库）：`move_files: false`、字幕已开、`custom_tags_fields` 仍会拼脏标签。后台程序沿用它，只用命令行覆盖导入需要的几项，脏标签在写 NFO 时拆开。

### [2026-10-28] Quest 上的 DeoVR 跳转待实测

P3-3 代码完成（`docs/client/playback.md`「Quest3 / VR」），安卓包能编译，但没在 Quest 上跑过。要验证：
1. Quest 识别：装到 Quest 后默认页应是 VR 专区、字变大。
2. **客户端退到后台后 DeoVR 还能不能读到本机 127.0.0.1 上的 JSON**。系统可能冻结后台应用；读不到时考虑前台服务，或等 P2 后台程序在 Windows 上提供 JSON。
3. **`FLAG_ACTIVITY_CLEAR_TASK` 能不能让运行中的 DeoVR 读新 JSON**（实测过 DeoVR 运行中不响应跳转）。不行的话界面上提示先退出 DeoVR。
4. 多段片在 DeoVR 片单里切到第 2 段时（又要读本机 JSON）是否正常。
5. 跳转后 Emby 里是否标成已看。

### [2026-10-28] 标签映射表待核对

`client/lib/library/tag_map.dart` 按摸底样本和 JavSP 常见标签写的，还没在全部 388 个标签上核对过。
客户端「设置 → 标签整理」列出了合并、丢弃、不变的标签，**用户核对后打开开关才生效**（默认关）。
有争议的几条：「单体作品」留着（几乎每部都有，但用户可能想按单体 / 多人筛）；「剧情」既是 JAV 类型又是电影类型，留着；
画质、字幕、4K、无码、马赛克类全部丢弃（已由角标和版本表示）。

### [2026-10-26] `FSVSS-003`、`FSVSS-004` 是不是 VR？

番号前缀不含 `VR`，但是多段片；已刮到资料（演员新ありな）。客户端按「前缀含 VR」判断时会把它们当普通片。
是 VR 的话，需要打 `VR` 标签兜底（`emby/library_conventions.md`）。

### [2026-10-26] `_Conflict.nfo` 冲突文件的来源（P1 ③）

`Z:` 是 SMB 映射的网络盘，所以冲突文件不是 Windows 端同步产生的。待查群晖 Synology Drive 管理控制台：
共享 `sgyx` 是否被启用为团队文件夹、是否有别的设备在同步它。查清之前不要清理这些文件。
片库体检（`docs/backend/health.md`）里把它们单列为「同步冲突文件」，默认不勾；查清后再决定要不要默认勾上。

### [2026-10-26] P1 备份什么时候删

2026-10-28 用户定：做成「设置 → 备份」里的删除按钮，自己决定（`docs/backend/health.md`）。Windows 上的 `_scrape` 文件夹不在备份目录里，还是要手动删。

`Z:\_localemby_backup\series_nfo\` 和 Windows 上的 `_scrape` 文件夹，方案里写的是「确认一段时间没有问题后再删」，没有具体时间。

### [2026-10-26] 客户端状态管理方案（P3 前要定）

现在全是 `setState` + 构造参数传递。P3-1 用一个 `AppServices`（`client/lib/ui/app_shell.dart`）把 client / store / repo 传给各页面，
没有引入状态管理库，目前够用。页面再多、出现跨页面同步问题时再和用户讨论要不要引入。

### [2026-10-26] 普通影视（「电影」「剧集」库）是否支持

用户说「在考虑中」。暂定第一版只做 JAV；接口层和播放器层不区分内容类型，留好扩展余地。

---

## 已解决

### [2026-10-29] Windows 上平面播放 8K HEVC 的 VR 片会让程序崩溃

用户定（2026-10-29）：不要崩溃，放不了就提示后退出播放页。崩溃是 Flutter 渲染引擎里的 FATAL，Dart 接不住，只能事先拦：
Windows 上画面超过 4096×2160 的片在打开前拦下（`PlaybackSession.maxVideoPixels`），弹窗说明后退出播放页。
实测这些片在这台电脑上本来也看不了（掉帧、0.3–0.6 倍速），见 `docs/conventions/pitfalls.md` 2026-10-29。

### [2026-10-28] Windows 客户端白屏

用户确认：远程桌面连到 Windows 时白屏，在本机直接运行正常。不是客户端的问题（远程桌面下的图形环境），不用处理。
启动失败时把错误显示在窗口里的改动（`client/lib/main.dart`）保留。

### [2026-10-26 → 2026-10-27] P0 ④ 客户端播放验证的结果

用户确认 4 项都通过：登录读库、直传播放、进度上报、Infuse / Emby 网页续播。内网实测 4K 流畅；VR（8K HEVC）在手机上掉帧，
但 VR 只在 Quest 上用 DeoVR 看，不影响方案。已回填 `client/playback.md`、`architecture/overview.md`、`docs/方案.md` 第 14、15 节。
