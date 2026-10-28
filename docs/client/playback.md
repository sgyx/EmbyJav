# 播放与进度上报

> 类别：client · 更新：2026-10-28 · 状态：已实现并验证（2026-10-27：Mac、Android 播放、上报、Infuse 续播都通过）；字幕已实现，真实片子待测

核心目标：**在自研客户端看到一半，换到 Infuse 或 Emby 网页能接着看。** 观看记录只存在 Emby 里。

## 一图流

```
PlayerPage.initState
  └── client.item(id)                  取最新的 UserData（续播位置、是否已看完）
  └── PlaybackSession.open(item, fromStart:)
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

代码：`client/lib/player/playback_session.dart`，界面：`client/lib/ui/player_page.dart`。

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
- `lastReported` / `lastReportedAt` 只为了在状态条上确认上报在工作，正式界面可以去掉。

## 字幕

- **外挂字幕**（视频旁边的同名 `.srt` 等）：直传播放时播放器看不到，`playbackInfo` 从 `MediaStreams` 里挑出 `IsExternal` 且是文本的字幕，拼成 Emby 字幕地址（`/Videos/{id}/{媒体源}/Subtitles/{序号}/Stream.{格式}`）。图形字幕（PGS）跳过。
- **自动加载**：等 `player.stream.duration` 第一次大于 0 再挂，太早挂会被播放器丢掉。优先中文（语言码或标题含「中」），其次 Emby 标记为默认的，否则第一条。
- **内嵌字幕**：视频文件里的轨道由 media_kit 自己识别；外挂字幕挂上后也会出现在轨道列表里，用标题前缀 `外挂：` 区分。
- **切换**：播放页右上角菜单：关闭 / 外挂 / 内嵌。状态条显示当前字幕。
- `-C` 版大多是字幕烧在画面里，没有字幕轨道，菜单会显示「这部片没有字幕轨道」，这是正常的。

## Quest3 / VR（已定方案，P3-3 / P4 实现）

- 2026-10-27 实测后定为 **DeoVR**：客户端生成写明投影（180° 左右分屏）、包含全部分段的 JSON，通过 `deovr://` 跳转。Skybox 作备选。测试记录见 `docs/Quest测试流程.md`。
- **VR 不做续播**：每次从头播，跳转时把作品在 Emby 里标记为「已播放」。
- 待解决：DeoVR 运行中不响应新的跳转；Quest 上的客户端怎么在本机提供 JSON（`docs/方案.md` 第 15 节）。
- 手机、电脑上播 VR 片会持续掉帧（8K HEVC），不作为主要场景；详情页会提示去 Quest 看。

## 怎么改 / 怎么新增

- **改上报间隔**：只改 `PlaybackSession.progressInterval`。间隔太长会让「换设备接着看」差出一大截；太短会刷 Emby 日志。
- **切音轨**：在 `PlaybackSession` 里加，`PlayerPage` 只负责界面。
- **切版本**：同番号的版本是不同的 Emby 条目，由详情页选版本后用对应条目的 ID 打开 `PlayerPage`，不在播放器里切。
- **加「标记已看 / 未看」**：走 Emby 的 `UserPlayedItems` 接口，加到 `EmbyClient`，不要在本地记。

## 约定与禁止事项

- ❌ 禁止在本地保存播放进度。原因：Emby 是唯一数据源，本地存一份必然和 Infuse 对不上。
- ❌ 禁止去掉 `stop()` 里的 `_stopped` 防重入。原因：播放完成和页面关闭都会调 `stop()`，防重入保证一次播放会话只报一次 Stopped。
- ❌ 禁止把直传换成 Emby 转码地址。原因：Emby 没有 Premiere，不能硬件转码；方案定的是客户端直接播放原始文件、不依赖转码（`docs/方案.md` 第 7 节）。
- ✅ 验证播放流畅度要在内网测。原因：Tailscale 走中转时慢，不代表播放器有问题（`docs/architecture/build_and_env.md`）。

## 已知风险 / 待确认

见 `docs/QA_PENDING.md`。
