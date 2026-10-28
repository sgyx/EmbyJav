# QA_PENDING

> 知识库主入口：`docs/index.json`

本文件记录 AI 在编写 / 修改代码 / 审查文档时遇到的不确定项。
**用户确认后**，由 AI 把答复回填到对应 `docs/<category>/<file>.md`（涉及方案的同时回填 `docs/方案.md`），并把条目移到「已解决」归档区。

---

## 待确认

### [2026-10-28] P3-1 还没连真实 Emby 验证界面

代码完成、`flutter test` 通过，但 2026-10-28 在 Mac 上测试时连不上 Emby：Tailscale 显示 NAS 在线（`tailscale ping` 经旧金山中转约 350ms 能通），
但 8096（Emby）和 5000（DSM）端口都没有响应。需要用户确认 NAS 和 Emby 是否正常，或回家在内网测。待验证项：
版本合并是否正确（如 `ABF-007` 和 `ABF-007-C`）、各筛选的数量（VR 约 215 部）、继续观看是否对、首次读库耗时。

### [2026-10-28] Windows 客户端白屏

用户在 Windows 上运行是白屏。已把启动改成先显示启动页、失败时把错误显示在窗口里（`client/lib/main.dart`），
但还没在 Windows 上重新运行。用户说先放着。

### [2026-10-28] 演员头像覆盖率

P3 设计决定缺头像的用 Gfriends 补（`docs/P3界面设计.md`）。客户端演员页已显示「有头像 X / Y」；
详细统计和补头像的脚本 `tools/gfriends_avatars.py` 已写好（`docs/tools/gfriends_avatars.md`），**待用户在 Windows 上跑**：
先只读出报告，再 `--apply --limit 20` 试跑确认 Emby 接受 base64 上传，最后跑全部。
Gfriends 多个目录都有同一人时取哪张（现在是优先 `AI-Fix`，其次目录顺序第一个）是推断的，看效果再调。

已知一类坏头像（2026-10-28 实测）：部分演员的图片在 Emby 里是外链（如 `seejav.cyou`），NAS 不走代理连不上，
Emby 请求图片时直接返回 500，客户端显示灰色占位。摸底时把这类单独统计出来，用 Gfriends 补成本地图片。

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

### [2026-10-26] P1 备份什么时候删

`Z:\_localemby_backup\series_nfo\` 和 Windows 上的 `_scrape` 文件夹，方案里写的是「确认一段时间没有问题后再删」，没有具体时间。

### [2026-10-26] 客户端状态管理方案（P3 前要定）

现在全是 `setState` + 构造参数传递。P3-1 用一个 `AppServices`（`client/lib/ui/app_shell.dart`）把 client / store / repo 传给各页面，
没有引入状态管理库，目前够用。页面再多、出现跨页面同步问题时再和用户讨论要不要引入。

### [2026-10-26] 普通影视（「电影」「剧集」库）是否支持

用户说「在考虑中」。暂定第一版只做 JAV；接口层和播放器层不区分内容类型，留好扩展余地。

---

## 已解决

### [2026-10-26 → 2026-10-27] P0 ④ 客户端播放验证的结果

用户确认 4 项都通过：登录读库、直传播放、进度上报、Infuse / Emby 网页续播。内网实测 4K 流畅；VR（8K HEVC）在手机上掉帧，
但 VR 只在 Quest 上用 DeoVR 看，不影响方案。已回填 `client/playback.md`、`architecture/overview.md`、`docs/方案.md` 第 14、15 节。
