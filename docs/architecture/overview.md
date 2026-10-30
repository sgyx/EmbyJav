# 系统组成与当前进度

> 类别：architecture · 更新：2026-10-28 · 状态：P0 / P1 进行中

设计缘由、被否决的方案和摸底数据都在 `docs/方案.md`，本篇只讲「现在是什么样」。

## 一图流

```
┌──────────── 自研客户端 client/（Flutter + media_kit）────────────┐
│  macOS · Windows · Android · Quest3（装 Android 版，平面窗口）      │
└──────┬───────────────────────────────────┬─────────────────────┘
       │ 浏览、直传播放、进度上报（已实现）     │ 导入、想要清单、订阅（P2 起，未实现）
       ▼                                   ▼
┌──────────────┐   SMB(Z:)   ┌─────────────────────────────────┐
│ Emby（NAS）   │◀───────────│ Windows 常开主机                   │
│ 群晖 DS920+   │   API 刷新  │ · JavSP（sgyx/JavSP fork）          │
│ 4.9.5.0       │◀───────────│ · tools/ 脚本（摸底、补 NFO）        │
│ 无 Premiere   │            │ · backend/ 后台程序（P2，未建）       │
└──────────────┘             └─────────────────────────────────┘
       ▲
       │ Infuse（iPhone / iPad）、Skybox（Quest3 VR 播放）、Emby 网页（备用）
```

外网访问走 Tailscale；Quest3 只在内网用。

## 组件职责

| 组件 | 位置 | 职责 | 状态 |
|------|------|------|------|
| Emby | NAS | 文件、元数据、用户（只考虑 `sgyx`）、观看记录 —— **唯一数据源** | 运行中 |
| JavSP | Windows 主机 | 刮削（写 NFO、海报、背景图） | 运行中，作为外部命令调用，不改它的代码 |
| 客户端 | `client/` | 按 JAV 维度浏览，直传播放，上报进度 | P0 验证版 |
| 工具脚本 | `tools/` | 只读摸底、多段片补 `tvshow.nfo`、按路径查条目 | 已用于 P0 / P1 |
| 后台程序 | `backend/`（未建） | 导入任务、订阅检查、SQLite 小数据库 | P2 |

## 仓库目录

| 路径 | 内容 |
|------|------|
| `client/` | Flutter 工程，平台目录只保留 `android/`、`macos/`、`windows/` |
| `tools/` | Python 脚本，`run_survey.bat` 在仓库根目录 |
| `quest_player/` | Quest 上自己做的沉浸式 VR 播放器（试验，2026-10-29）：独立安卓工程（Kotlin + Meta Spatial SDK），EmbyJav 用 `embyjavvr://` 把片交给它，进度它自己报回 Emby。见 `docs/client/quest_players.md` |
| `docs/方案.md` | 方案、摸底结论、审查记录（版本号写在文首） |
| `docs/` 其余 | 本知识库 |
| `.env.example` | 工具脚本的配置模板（复制成 `.env` 填写，`.env` 不提交） |
| `_ref/`、`_scratch/`、`_survey_in*/`、`localemby-survey*.zip` | 本机文件，不提交（见 `.gitignore`） |

## 路线图与当前进度

| 阶段 | 内容 | 状态 |
|------|------|------|
| P0 | ① Emby 摸底 ② 设置检查 ③ 剧集层检查 | ✅ |
| P0 | ④ Flutter + media_kit 播放验证（Mac / Android / Windows 播放 + 进度在 Infuse 可见） | ✅ Mac、Android 通过（2026-10-27）；字幕已实现待实测；Windows 白屏是远程桌面导致，本机正常 |
| P0' | Quest：Skybox / DeoVR 唤起、投影、多段、流畅度 | ✅ 2026-10-27 定为 DeoVR；2026-10-29 改为自做沉浸播放器 `quest_player/`（进度报回 Emby），4XVR 兜底，DeoVR 不用了（`docs/方案.md` 第 15 节末尾、`docs/client/quest_players.md`） |
| P1 | ① 关闭「视频」库 NFO 写回 ② 多段片补 `tvshow.nfo` | ✅ 220 部全部补齐 |
| P1 | ③ 查清 `_Conflict.nfo` 冲突文件来源 ④ 清理 `.torrent`、`.db` 缩略图缓存等杂项 | 🟡 ④ 做成客户端「设置 → 片库体检」（`docs/backend/health.md`），代码完成待在 Windows 上跑；③ 待用户查群晖，冲突文件先只列出、默认不勾 |
| P2 | 后台程序 + 一键导入（番号识别规则合并、预览 / 执行 / 撤回） | 🟡 代码完成（`docs/backend/import.md`），待在 Windows 上实测 |
| P3 | 客户端 MVP。P3-1 导航、首页、片库、详情、搜索；P3-2 演员 / 厂牌 / 系列、标签映射；P3-3 VR 专区与 Quest 布局（`docs/P3界面设计.md`） | 🟡 P3-1、P3-2、P3-3 代码完成（标签整理待用户核对、补演员头像已搬进客户端设置、待实际补一次、DeoVR 跳转待在 Quest 上实测），连真实 Emby 的界面验证未完成 |
| P4 | Quest 适配（VR 专区、交给 EmbyJav VR / 4XVR / Skybox） | 🟡 Quest 上实测过；EmbyJav VR 的观看体验照 Skybox 微调中（`docs/Quest播放器交接.md`） |
| P5 | 演员订阅 + 想要清单 + 红点提醒 | 🟡 代码完成（数据存在 Emby 里各设备共用，`docs/client/wants.md`）；检查新片用 r18.dev + jav321（Mac 上实测通过），存进真实 Emby 待实测 |

## 怎么改 / 怎么新增

- **新增一个组件**（例如开始写 `backend/`）：先在本篇的组件表和目录表里登记，再在 `docs/index.json`
  加分类；后台程序只监听内网和 Tailscale，接口要带口令（`docs/方案.md` 5.2）。
- **阶段完成**：同时更新本篇路线图、`CLAUDE.md`「当前进度」和 `docs/方案.md` 的路线图标记（✓）。

## 约定与禁止事项

- ❌ 禁止让客户端依赖后台程序才能浏览和播放。
  原因：后台程序在 Windows 主机上，主机关机时浏览和播放必须照常可用；后台连不上时客户端只隐藏导入 / 订阅入口。
- ❌ 禁止自研部分存一份片库或观看记录。
  原因：两份数据必然不一致，而 Infuse、Emby 网页只认 Emby 里的记录。小数据库只存 Emby 存不下的东西（想要清单、订阅、导入记录、演员别名）。
- ❌ 不做 iPhone / iPad 客户端、不做自动下载、不做自动更新（`docs/方案.md` 第 8 节）。

## 已知风险 / 待确认

见 `docs/QA_PENDING.md`。
