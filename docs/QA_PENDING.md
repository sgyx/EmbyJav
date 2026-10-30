# QA_PENDING

> 知识库主入口：`docs/index.json`

本文件记录 AI 在编写 / 修改代码 / 审查文档时遇到的不确定项。
**用户确认后**，由 AI 把答复回填到对应 `docs/<category>/<file>.md`（涉及方案的同时回填 `docs/方案.md`），并把条目移到「已解决」归档区。

---

## 待确认

### [2026-10-30] EmbyJav VR 传私有发布渠道：headtracking 过不过上传检查

流程在 `docs/client/quest_vr_app.md`「装进正式应用库」，包上的改动在分支 `quest-alpha-channel`。（用哪把密钥已定，见「已解决」。）

**`headtracking required="false"` 过不过得了上传检查**：Meta 说 ALPHA 包也要符合正式包的打包要求，公开上架要求 `true`。过不了的话：改 `true`（关灯、没追踪时能不能启动就没保证），还是不走发布渠道、继续 adb 装并固定到任务栏。

### [2026-10-30] 作品规则里三处可疑的地方（2D 版本来就这样，没改）

把 `client/lib/library/work.dart` 搬到 Quest 播放器（`library/Work.kt`）、写共用测试样例时发现的。两边现在一致，样例把现在的行为锁住了，**要不要改等用户定**：

1. **日期番号会被合并**：`120115_001` 和 `120115-001` 都规范成 `120115-001`，片库里会被当成同一部片的两个版本。CLAUDE.md 说分隔符 `_` / `-` 是片商的区别（一本道、加勒比这类无码片）。
2. **只输数字搜不到**：搜 `001` 找不到 `BBB-001`（搜 `1` 能找到）：没有字母前缀时不去前导零，作品番号那边去了。
3. **`VR180` 这类标签不算 VR**：只有标签正好是 `VR`、或番号前缀里有 VR 才算。

### [2026-10-30] EmbyJav VR 做成完整沉浸应用：要实测的

今晚的完整测试清单在 `docs/Quest沉浸应用实测.md`（片库、观看微调、系统事件、躺着关灯、从 EmbyJav 交片）。下面是方案阶段记下的、要实测才能定的：

方案在 `docs/client/quest_vr_app.md`，用户 2026-10-30 已定的写在它第 7 节（Kotlin 重写片库、头显里自己登录、主页打开进片库等）。
要在 Quest 上实测才能定的（第 5 节「实测步骤」、第 2.3 节）：

- 清单 `headtracking` 改成 `required="false"` 后，侧载包在关追踪时能不能启动（网上说法矛盾，2026-04 有人说新系统仍强制要追踪）。
- 3DoF 下长按 Meta 键能不能把画面拉回来；「躺着使用应用」和 3DoF 能不能一起用；全黑时手柄射线准不准。
- Quest 3 上应用的堆上限（缓冲字节上限按它定）；8K 片的关键帧间隔、moov 位置。
- 沉浸应用里弹系统键盘要不要加回 `VIRTUAL_KEYBOARD` 清单项；系统键盘有没有中文、日文。
- 没有 Premiere 的 Emby 能不能生成 BIF 缩略图（拖进度条预览用），NAS 生成 8K 的要多久；生成的 `.bif` 放在视频旁边时，片库体检（`backend/importer/health.py`）会不会把它当杂项。
- `SceneLayer.setColorScaleBias` 能不能给视频层调亮度 / 对比度。

### [2026-10-29] 新播放页还没在安卓手机上试

播放控制层改版（`docs/client/playback.md`「播放页」）在 Windows 上连真实 Emby 验证过：鼠标、键盘、倍速、字幕面板与样式、
信息面板、自动隐藏、多段接着播；手机竖屏 / 横屏的布局和双击快进是在 Windows 上按手机尺寸、模拟触屏跑的。
**没在真机上试**：安卓手机的触屏手势（双击、长按 2 倍速）、横屏全屏沉浸。
Quest 上用手柄的体验用户 2026-10-29 试过：「可以」。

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

### [已解决 2026-10-30] EmbyJav VR 用单独的一把发布密钥

用户定：不沿用安卓版 EmbyJav 的密钥，单独生成。在 Windows 上生成了 `_secrets/embyjav-vr-release.jks`（PKCS12、RSA 4096、有效期 100 年、别名 `embyjav-vr`），密码在同目录 `embyjav-vr-release.txt`，`quest_player/key.properties` 指向它（都不提交）。
证书 SHA-256：`f9b23a70b62ec6d0831316ed191ff9c932732fb72ce1f7bf6f88136d5b817adb`。原件在这台 Windows 的 `D:\JavEmby\_secrets\`，2026-10-30 拷了一份到 NAS 的 `Z:\项目\JavEmby\_secrets\`（同目录还有仓库的 `JavEmby.bundle` 和说明）；没进 GitHub Secrets（CI 不编 VR 播放器）。

### [已解决 2026-10-30] Quest 播放方向：EmbyJav VR 为主，4XVR 兜底，DeoVR 不用了

用户 2026-10-29 晚在 Quest 上实测后定（`docs/client/quest_players.md`「实测结果和方向」、`docs/方案.md` 第 15 节末尾）：
自做的 EmbyJav VR（`quest_player/`）能播、进度报回 Emby，控制体验照 Skybox 继续微调（`docs/Quest播放器交接.md`）；
4XVR 从 EmbyJav 交过去体验好但不报进度，**4XVR 自己连 Emby 会报进度**（2026-10-30 用户确认）；DeoVR 不考虑了，代码 2026-10-30 删掉。
观看体验对齐后把片库也搬进沉浸式（用户定），还没设计。

### [已解决 2026-10-30] Quest：宽屏布局、普通片交给别的播放器

宽屏：Quest 上是侧栏布局，窗口 `w1024dp h640dp`，清单里的默认窗口生效了（2026-10-29 实测）。
普通片交给 Skybox 正常播放（用户 2026-10-30 确认）。交给 DeoVR 那条作废（DeoVR 不用了）。
交出去后普通片没被标已看：没专门验证（代码里普通片不调 `markPlayed`）。

### [已解决 2026-10-30] Quest 上的 DeoVR 跳转待实测

作废：DeoVR 不用了（见上），本机 JSON 服务、`deovr://` 跳转的代码已删。

### [已解决 2026-10-30] Emby 网页端搜索搜不到「视频」库

原因是「视频」库的库选项「从全局搜索中排除」（`ExcludeFromSearch=True`），和关掉 NFO 写回（P1 ①）无关。
2026-10-29 晚 `tools/emby_search_check.py` 对比各库设置时发现，用户 2026-10-30 在 Emby 网页端关掉后，网页端能搜到了。
排查过程见 `docs/Quest4XVR测试.md` 第 7 节；`dsvr-047` 搜不到（`docs/conventions/pitfalls.md` 2026-10-26）也是同一个原因。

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
