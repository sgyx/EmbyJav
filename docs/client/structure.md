# 客户端结构与页面

> 类别：client · 更新：2026-10-26 · 状态：P0 播放验证版；P3 正式界面未开始

## 一图流

```
main.dart
  ├── MediaKit.ensureInitialized()
  ├── SessionStore.restore()  ── 有令牌 → LibraryPage
  │                           └─ 没有   → LoginPage
  │
  ├── ui/  浏览界面层（JAV 专属）
  │     LoginPage ──登录成功──▶ LibraryPage ──Movie──▶ PlayerPage
  │                                   │
  │                                   └──Series──▶ SeriesPage ──分段──▶ PlayerPage
  │
  ├── player/  播放器层（不区分内容类型）
  │     PlaybackSession：media_kit Player + 上报节奏
  │
  └── emby/  接口层（不区分内容类型）
        EmbyClient、EmbyItem、PlaybackTicket、EmbyException
```

依赖方向：`ui/ → player/ → emby/`，`ui/ → emby/`。`emby/`、`player/` 不准引用 `ui/`。

## 文件职责

| 文件 | 职责 |
|------|------|
| `client/lib/main.dart` | 初始化 media_kit，按是否有保存的令牌决定首页；深色主题，种子色粉色 |
| `client/lib/session_store.dart` | `shared_preferences` 存服务器地址、`userId`、令牌、设备 ID、上次选的媒体库 ID。**不存密码** |
| `client/lib/emby/emby_client.dart` | 全部 Emby 请求，见 `docs/emby/api_usage.md` |
| `client/lib/emby/models.dart` | `EmbyItem`（只保留用得到的字段）、`PlaybackTicket` |
| `client/lib/player/playback_session.dart` | 播放与上报，见 `docs/client/playback.md` |
| `client/lib/ui/login_page.dart` | 服务器地址 + 用户名 + 密码；上次的服务器地址会预填 |
| `client/lib/ui/library_page.dart` | 选媒体库（过滤掉合集和播放列表，默认「视频」）、按加入时间倒序列 120 部、卡片显示番号 + 演员 + 进度条 + 「多段」角标 |
| `client/lib/ui/series_page.dart` | 多段片：原标题、演员、各段的播放状态 |
| `client/lib/ui/player_page.dart` | media_kit 自带控件 + 底部状态条（直传格式、文件大小、最近上报的位置和时间、错误） |

## `EmbyItem` 的派生属性

| 属性 | 含义 |
|------|------|
| `isMultiPart` | `type == 'Series'`，即多段片 |
| `displayCode` | 卡片上的番号：`code`（外部 ID `num`）优先，没有用 `name`，统一大写 |
| `resumePosition` / `runTime` | tick 换算成 `Duration` |

## 状态管理

目前全部是 `StatefulWidget` + `setState`，`EmbyClient` 和 `SessionStore` 通过构造参数一路传下去。
页面返回时（`Navigator.push(...).then`）重新拉列表，以刷新进度条。

P3 页面变多后是否引入状态管理库**还没定**，引入前先登记到 `docs/QA_PENDING.md` 与用户确认。

## 测试

| 文件 | 内容 |
|------|------|
| `client/test/widget_test.dart` | `EmbyItem.fromJson`：Series 识别、番号取外部 ID、演员、续播位置换算 |
| `client/test/login_check_test.dart` | 连真实 Emby 用不存在的账号登录，期望 401（证明请求没被代理拦成 502）。不传 `--dart-define=EMBY=…` 时跳过 |

## 怎么改 / 怎么新增

**加一个页面：**

1. 放在 `client/lib/ui/`，构造参数接收 `EmbyClient`（需要的话再加 `SessionStore`）。
2. 数据一律通过 `EmbyClient` 取；需要新接口先加到接口层（`docs/emby/api_usage.md`）。
3. 有播放入口的，push `PlayerPage(client:, itemId:, title:)`，返回时刷新数据。
4. 更新本篇的一图流和文件职责表。

**加一个本地设置：** 在 `SessionStore` 加 key 常量和读写方法。只存 Emby 存不下的东西，不缓存片库数据。

## 约定与禁止事项

- ❌ 禁止在 `emby/`、`player/` 里写 JAV 专属逻辑（番号合并、VR 判断、标签映射）。
  原因：方案里这两层要给以后的「普通影视」界面复用（`docs/方案.md` 5.3）。
- ❌ 禁止保存用户密码。原因：令牌够用；令牌失效时让用户重新登录。
- ✅ 界面文案用中文。
- ✅ 当前页面标题写着「localemby 播放验证」，是 P0 验证版的临时界面，**P3 会重做**，不要在它上面堆功能。

## 已知风险 / 待确认

见 `docs/QA_PENDING.md`。
