# 「视频」库的片库约定

> 类别：emby · 更新：2026-10-28 · 状态：P1 补资料后的现状

数据来自三次 Windows 摸底（`docs/方案.md` 第 11–13 节）。本篇说**客户端读数据时该怎么理解它**。

## 一图流

```
视频/                                 ← Emby 媒体库「视频」（混合内容）
├── ABF-007-C/                        单文件片：一个版本一个文件夹 → Emby Movie
│   ├── ABF-007-C.mp4
│   ├── ABF-007-C.nfo                 JavSP 写的，uniqueid type="num" → ProviderIds.num
│   ├── poster.jpg / fanart.jpg
│   └── ABF-007-C.srt                 外挂字幕（可选，与视频同名）
├── cawd-186-4K/                      同一番号的另一个版本 → 另一个 Movie，客户端按 num 合并
└── dsvr-047/                         多段片 → Emby Series
    ├── tvshow.nfo                    P1 补的，剧集层资料都在这里
    ├── dsvr-047 S01E01.mp4           分段 → Episode（分段 NFO 是空壳，不要指望它）
    └── dsvr-047 S01E02.mp4
```

## 规模（2026-10-26 第三次摸底）

| 内容 | 数量 |
|------|------|
| 单文件片（Movie） | 1765 |
| 多段片（Series） | 220（分段约 729 个；其中 8 部只有 1 段） |
| 番号前缀含 `VR` 的多段片 | 215 |
| 合集（来自 NFO `<set>`） | 125 |
| 非 JAV 媒体库「电影」「剧集」 | 182 部 / 151 集，第一版客户端不处理 |

## 字段怎么读

| 要什么 | 从哪取 | 注意 |
|--------|--------|------|
| 番号 | `ProviderIds.num` | 单文件 99% 有，多段片剧集层 220/220 有。没有时退回 `Name`。**文件夹名大小写不统一、可能缺前导零**（`PRDVR-44` 实为 `PRDVR-044`），不要用文件夹名当番号 |
| 另一种番号 | `ProviderIds.cid` | DMM 的内部 ID，如 `13dsvr00047` |
| 标题 | `OriginalTitle`（日文原标题） | `Name` 通常就是番号 |
| 演员 | `People` 里 `Type == "Actor"` 的 | 头像用 `People[].Id` + `PrimaryImageTag`（`EmbyPerson`）。覆盖率：客户端演员页显示「有头像 X / Y」，详细统计和补头像用 `tools/gfriends_avatars.py` |
| 厂牌 | `Studios` | |
| 类型 / 标签 | `Genres` + `TagItems`（4.8 起；旧版本是 `Tags`） | 客户端合并成 `EmbyItem.tags`。很脏，见下文「标签」 |
| 系列 | 合集（BoxSet） | 合集不属于某个媒体库，要读每个合集的成员再按本库作品过滤（`LibraryRepository.loadSeries`）；电影库的合集也在里面 |
| 海报 / 背景图 | `ImageTags.Primary` / `BackdropImageTags` | 100% 都有。竖版卡片用 Primary，横版卡片和详情页大图用 Backdrop |
| 续播位置 | `UserData.PlaybackPositionTicks` | tick 单位，见 `docs/emby/api_usage.md` |
| 看过 / 播放次数 / 最近播放 | `UserData.Played` / `PlayCount` / `LastPlayedDate` | 首页「常看演员」按播放次数排 |
| 多段片进度 | 剧集的 `UserData.UnplayedItemCount` + `RecursiveItemCount` | 还剩几段没看 / 一共几段 |
| 版本后缀 | `Path`（文件夹名或文件名） | `-C` 中文字幕、`-UC` 无码、`-4K` 4K；规则在 `client/lib/library/work.dart` |
| 入库 / 发行日期 | `DateCreated` / `PremiereDate` | 片库按这两个排序 |

## 多段片

- **结构保持 Emby 剧集**：`{番号} S01E01`。客户端把 Series 读成一部作品，把 Episode 读成片段。
- **作品信息只看剧集层**，分段条目没有演员、番号（摸底实测）。
- 播放和进度**按分段**：每段各自有 `UserData`。
- `IPVR-256` 原本被当成单文件片，补 `tvshow.nfo` 后变成剧集，观看记录没丢。

## 多版本

- 一个版本 = 一个文件夹 = 一个 Emby 条目，文件夹名后缀表示版本：`-C`（内嵌中文字幕）、`-4K`、`-UC` 等。
- **不依赖 Emby 的多版本识别**（它要求文件名以文件夹名开头，现有结构不满足）。客户端按 `num` 合并成一张卡，详情页切换版本（P3-1 已实现，`client/lib/library/work.dart`）。

## VR

- 留在「视频」库，不单独建库。**番号前缀含 `VR` 即判定为 VR**，例外用标签兜底。
- 投影默认 180° 左右分屏；例外的片打标签（如 `VR360`、`VR180-TB`）。
- 非 VR 的多段片目前已知 3 部：`OFJE-176`、`OFJE-252`、`SOE-960`。`FSVSS-003/004` 是否 VR 待确认（见 QA_PENDING）。

## 字幕

- 内嵌：文件夹名和文件名带 `-C`，NFO 带「内嵌字幕」标签。
- 外挂：与视频同名的 `.srt`（现有 661 个）。

## NFO 与标签

- 「视频」库**只读本地 NFO**：在线元数据和图片下载器全部关闭；**NFO 写回已关闭**（Emby 中文界面叫「元数据存储方式 → Nfo」，
  不要和「元数据读取器」混淆，后者必须保持勾选）。
- 标签繁体、简体、日文混用，还有 `スレンダー,主観,単体作品,巨尻` 这种整串拼成一条的脏标签（来源是 JavSP 的
  `custom_tags_fields: ['{genre}', ...]` 配置），以及 `精选?综合` 这种乱码（JavSP 类型翻译）。
  **只在客户端用标签映射表统一显示，不改 NFO。**

## 怎么改 / 怎么新增

- **客户端要读一个新字段**：先在 `docs/emby/api_usage.md` 确认请求里的 `Fields` 参数带上了它（Emby 默认不返回大部分字段），
  再改 `client/lib/emby/models.dart`，最后更新本篇「字段怎么读」。
- **片库结构有变化**（比如导入流程改了目录形态）：先改 `docs/方案.md` 5.1 的约定，再改本篇。

## 约定与禁止事项

- ❌ 禁止把多段片改成多段影片（`-cd1/-cd2`）或移动 VR 片。
  原因：移动或改名会让 Emby 当成新条目、丢观看进度；而 Emby 网页和 Infuse 现在的显示已经够用（审查记录第 8、12 条）。
- ❌ 禁止用分段 NFO 或 Episode 条目当作品资料来源。原因：它们是空壳。
- ❌ 禁止在客户端实现番号识别正则来补 `num`。原因：同一套规则要维护两份；`num` 覆盖率已经是 99%+。

## 已知风险 / 待确认

见 `docs/QA_PENDING.md`。
