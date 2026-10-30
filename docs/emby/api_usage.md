# 客户端用到的 Emby 接口

> 类别：emby · 更新：2026-10-28 · 状态：P3-1 在用

全部封装在 `client/lib/emby/emby_client.dart` 的 `EmbyClient`。工具脚本里的 Python 版本（`tools/survey_emby.py` 的 `Emby` 类）
用的是同一套接口，只读。

## 一图流

```
登录  POST /Users/AuthenticateByName  → AccessToken + User.Id（存进 SessionStore）
  │
  ├─ 浏览  GET /Users/{uid}/Views                      媒体库列表
  │        GET /Users/{uid}/Items?ParentId=…           某库全部作品（Movie + Series），分页读完（allWorks）
  │        GET /Users/{uid}/Items/Resume?ParentId=…    看到一半的条目（resumeItems，首页「继续观看」）
  │        GET /Shows/{seriesId}/Episodes              多段片的分段
  │        GET /Users/{uid}/Items?IncludeItemTypes=BoxSet  全部合集（系列，collections）
  │        GET /Users/{uid}/Items?ParentId={合集}       合集成员 ID（collectionItemIds，不要图片和观看记录）
  │        GET /Users/{uid}/Items/{id}                 单个条目（播放前取续播位置）
  │        POST /Users/{uid}/PlayedItems/{id}           标记已播放（VR 片交给 4XVR / Skybox 时，markPlayed）
  │        GET /Items/{id}/Images/Primary?tag=…        竖版海报 / 演员头像（personId）
  │        GET /Items/{id}/Images/Backdrop/0?tag=…     横版封面（backdropUrl）
  │
  ├─ 存数据 GET/POST /DisplayPreferences/{id}?UserId=…&Client=embyjav   本程序的自定义设置（customPrefs，想要清单和订阅）
  │
  ├─ 管理  GET /Users/{uid}                             是不是管理员（isAdministrator）
  │        GET /Items/{personId}/Images                 演员头像存在哪（primaryImagePath）
  │        POST /Items/{personId}/Images/Primary        上传头像，请求体是 base64（uploadPrimaryImage）
  │        DELETE /Items/{personId}/Images/Primary      删除头像（405 时退回 POST …/Delete）
  │        POST /Library/Refresh                        让 Emby 扫描（导入、撤回后）；回 204 时扫描才刚开始
  │        GET /ScheduledTasks                          看「扫描媒体库」（Key RefreshLibrary）扫完没有（libraryScanState）
  │
  └─ 播放  POST /Items/{id}/PlaybackInfo               取 MediaSourceId + PlaySessionId + 外挂字幕
           GET  /Videos/{id}/{媒体源}/Subtitles/{序号}/Stream.{格式}   外挂字幕（给 media_kit）
           GET  /Videos/{id}/stream?Static=true&…       原始文件直传（给 media_kit）
           POST /Sessions/Playing                       开始
           POST /Sessions/Playing/Progress              进度 / 暂停 / 继续 / 拖动
           POST /Sessions/Playing/Stopped               停止
退出  POST /Sessions/Logout
```

所有路径前面都有 `/emby`：`EmbyClient._uri` 拼成 `{server}/emby{path}`。

## 服务器地址

`EmbyClient._normalize` 会：去掉结尾的 `/` 和 `/emby`、没写协议时补 `http://`。登录页可以直接填 `100.x.x.x:8096`。

## 鉴权头

用 **Emby 用户登录**拿令牌，不用 API 密钥。原因：观看记录要记在用户名下，以后加用户不用改。

```
X-Emby-Authorization: Emby UserId="…", Client="localemby", Device="<主机名>", DeviceId="<本机随机 ID>", Version="0.1.0", Token="…"
X-Emby-Token: …
```

- `DeviceId` 由 `SessionStore.deviceId()` 首次生成 16 字节随机 hex 后固定，Emby 后台的「设备」列表靠它区分。
- 直传地址是给播放器直接打开的，带不了请求头，所以令牌放在查询参数 `api_key` 里。

## 列表请求要带 Fields

Emby 默认只返回很少的字段。`allWorks` 用的是（`EmbyClient._workFields`）：

```
IncludeItemTypes=Movie,Series  Recursive=true  StartIndex / Limit=500 分页
Fields=ProviderIds,OriginalTitle,People,Studios,TagItems,Genres,UserData,DateCreated,PremiereDate,Path,RecursiveItemCount
```

| 字段 | 漏了会怎样 |
|------|-----------|
| `ProviderIds` | 没有番号，同番号的版本合并不起来 |
| `UserData` | 没有看过 / 看到一半 / 进度条 |
| `Path` | 认不出 `-C`、`-4K` 等版本 |
| `RecursiveItemCount` | 多段片不知道一共几段，进度算不出来 |
| `TagItems` | Emby 4.8 起标签在这里，只要 `Tags` 会是空的 |

`ImageTags`、`BackdropImageTags`、`RunTimeTicks` 默认就会返回。新增字段时先改 `_workFields`。

## 播放与上报

- `playbackInfo` 取第一个 `MediaSource`，拼 `Static=true` 的直传地址：**不经过 Emby 转码**（NAS 没有 Premiere，也转不动），解码全靠 media_kit。
- 上报体（`_progressBody`）：`ItemId`、`MediaSourceId`、`PlaySessionId`、`PositionTicks`、`IsPaused`、`CanSeek`、`PlayMethod: DirectStream`、可选 `EventName`（`pause` / `unpause` / `timeupdate`）。
- **时间单位是 tick**：1 tick = 100 ns，`PositionTicks = 微秒 × 10`；反过来 `Duration(microseconds: ticks ~/ 10)`。
- 外挂字幕：`playbackInfo` 从 `MediaSources[0].MediaStreams` 里挑 `Type == Subtitle`、`IsExternal`、`IsTextSubtitleStream != false` 的，地址带 `api_key`。
- 上报节奏见 `docs/client/playback.md`。

## 错误处理

两类异常，`toString()` 都是给界面直接显示的中文，**界面上不出现 SocketException 之类的原文**：

| 异常 | 什么时候 | 显示 |
|------|---------|------|
| `EmbyUnreachableException` | 连不上（`_send` 捕获超时、`SocketException`、`HandshakeException`、`ClientException`） | `连不上 Emby（主机:端口）：{原因}`，原因是「连接超时」「对方拒绝连接…」「找不到这个地址」「网络不通」等 |
| `EmbyException` 401 | 令牌失效或账号密码错 | 登录已失效或账号密码错误 |
| `EmbyException` 502 / 504 且响应体为空 | 被代理拦截 | 请求可能被代理拦截，或服务器不可达 |
| `EmbyException` 其他 | Emby 回了错误 | `Emby 返回错误 {状态码}：{响应体第一行，最多 120 字}` |

超时：建立连接 10 秒（`connectTimeout`，地址填错时尽快报错），整个请求 60 秒（`requestTimeout`，读片库一页走 Tailscale 中转要几秒）。

启动读片库时（`AppShell._load`）：`EmbyUnreachableException` 和 401 **直接回登录页**，标题下显示原因；其他错误显示「重试」和「更换服务器」。
`GET /Users/{uid}`（`checkSession`）用来在换地址时验证原来的令牌：同一台 Emby 换个地址访问，令牌照样有效。

## 怎么改 / 怎么新增

**加一个接口：** 在 `EmbyClient` 里加方法，内部用 `_get` / `_post`（自动带鉴权头、自动解码、自动抛 `EmbyException`），
返回 `EmbyItem` 或新的模型类；不要在 `ui/` 里直接拼 HTTP 请求。加完更新本篇的一图流。

## 约定与禁止事项

- ❌ 禁止改用 API 密钥访问。原因：见「鉴权头」。
- ❌ 禁止去掉 `IOClient(HttpClient()..findProxy = (_) => 'DIRECT')`。原因：本机代理转发不了 Tailscale 地址，返回空的 502。图片（`Image.network`）不走这个 client，靠 `main.dart` 的 `HttpOverrides.global` 直连，也不准去掉。
- ❌ 禁止依赖 Emby 的搜索接口找片。原因：搜索结果受媒体库设置影响，「视频」库曾因「从全局搜索中排除」（`ExcludeFromSearch`）整个搜不到（2026-10-30 用户关掉后恢复）；Emby 4.9.5 的 `Search/Hints` 返回空、`Items?SearchTerm=` 的 `TotalRecordCount` 恒为 0（`tools/emby_search_check.py`）。客户端按片库数据本地搜索。
- ✅ 接口层不区分内容类型，JAV 专属的逻辑（番号合并、VR 判断、标签映射）放在 `client/lib/library/`。
  原因：以后要加「普通影视」浏览界面时，接口层和播放器层要能直接复用。

## 已知风险 / 待确认

见 `docs/QA_PENDING.md`。
