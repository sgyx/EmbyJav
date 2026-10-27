# 播放与进度上报

> 类别：client · 更新：2026-10-26 · 状态：已实现；Infuse 续播的验证结果待回填

核心目标：**在自研客户端看到一半，换到 Infuse 或 Emby 网页能接着看。** 观看记录只存在 Emby 里。

## 一图流

```
PlayerPage.initState
  └── client.item(id)                  取最新的 UserData（续播位置、是否已看完）
  └── PlaybackSession.open(item)
        ├── client.playbackInfo(id)    → PlaybackTicket（直传地址 + 会话 ID）
        ├── player.open(Media(url, start: 续播位置))
        ├── 监听 playing：
        │     首次变成 playing → reportStart（Playing）
        │     之后每次切换    → reportProgress（event = pause / unpause）
        ├── 每 10 秒          → reportProgress（event = timeupdate）
        ├── seek()            → reportProgress（event = timeupdate）
        └── 播放完 / 页面关闭 → stop() → reportStopped（Stopped）→ pause
```

代码：`client/lib/player/playback_session.dart`，界面：`client/lib/ui/player_page.dart`。

## 续播起点

- `item.played == true`（已看完）→ 从头播。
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

## Quest3 / VR（计划，未实现）

- Quest 上装 Android 版，平面窗口浏览；VR 片通过 Android「打开方式」把 Emby 直传地址交给 Skybox。
- Skybox 不回传进度，所以 VR 片只能记「已播放」。
- Skybox 不认外部地址或投影时：地址加 `_180_sbs` 后缀；再不行改用 DeoVR（`deovr://` 跳转 + JSON 写投影）。

## 怎么改 / 怎么新增

- **改上报间隔**：只改 `PlaybackSession.progressInterval`。间隔太长会让「换设备接着看」差出一大截；太短会刷 Emby 日志。
- **加外挂字幕、切音轨、切版本**：在 `PlaybackSession` 里加，`PlayerPage` 只负责界面。切版本时要重新 `playbackInfo` 换 `MediaSourceId`。
- **加「标记已看 / 未看」**：走 Emby 的 `UserPlayedItems` 接口，加到 `EmbyClient`，不要在本地记。

## 约定与禁止事项

- ❌ 禁止在本地保存播放进度。原因：Emby 是唯一数据源，本地存一份必然和 Infuse 对不上。
- ❌ 禁止去掉 `stop()` 里的 `_stopped` 防重入。原因：播放完成和页面关闭都会调 `stop()`，防重入保证一次播放会话只报一次 Stopped。
- ❌ 禁止把直传换成 Emby 转码地址。原因：Emby 没有 Premiere，不能硬件转码；方案定的是客户端直接播放原始文件、不依赖转码（`docs/方案.md` 第 7 节）。
- ✅ 验证播放流畅度要在内网测。原因：Tailscale 走中转时慢，不代表播放器有问题（`docs/architecture/build_and_env.md`）。

## 已知风险 / 待确认

见 `docs/QA_PENDING.md`。
