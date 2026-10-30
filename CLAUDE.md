# CLAUDE.md

> EmbyJav（本地目录 localemby）—— 个人 JAV 片库方案：**Emby 负责管理和观看记录，自研 Flutter 客户端负责按 JAV 的方式展示和播放**，Windows 版客户端还带导入和刮削（JavSP 已并入）。目标是**一个程序做完以前所有流程**，普通人也会用。

## 知识库导航（先读这里，不要盲扫仓库）

- **入口**：`docs/index.json`
- **流程**：根索引 → 分类 `_index.json` → 具体 `.md` → 必要时再回查代码
- **方案与决策记录**：`docs/方案.md`（为什么这样设计、摸底数据、每一步的决定）
- **不确定项一律记入 `docs/QA_PENDING.md`，禁止把猜测当事实回填**

开工前至少读 `docs/conventions/ai_collaboration.md`（含任务→文档映射表、变更→文档同步表）。

| 我要做的事 | 先读 |
|-----------|------|
| 搭环境 / 编译报错 / 装到手机 | `docs/architecture/build_and_env.md`、`docs/conventions/pitfalls.md` |
| 了解整体架构、路线图、做到哪一步了 | `docs/architecture/overview.md` |
| 读片库数据、判断番号 / 多段 / 多版本 / VR | `docs/emby/library_conventions.md` |
| 调 Emby 接口、改登录或请求头 | `docs/emby/api_usage.md` |
| 改客户端页面、加新页面 | `docs/client/structure.md` |
| 改播放、进度上报、续播 | `docs/client/playback.md` |
| Quest 上用哪个播放器、自己做 VR 播放、改 `quest_player/` | `docs/client/quest_players.md` |
| 改摸底脚本 / 在 Windows 上跑脚本 | `docs/tools/survey_scripts.md` |
| 改 `series_nfo.py` / 动 NAS 上的 NFO | `docs/tools/series_nfo.md` |
| 改导入工具、导入规则、客户端导入页 | `docs/backend/import.md`、`docs/P2导入设计.md` |
| 片库体检、清理杂项、删除备份 | `docs/backend/health.md` |
| 想要清单、演员订阅、检查新片 | `docs/client/wants.md` |
| 在 Windows 上让 AI 自己测新功能 | `docs/Windows夜间测试.md`（`tools/check_emby_features.py`、`tools/make_test_sandbox.py`） |
| 接着改 Quest 沉浸播放器（`quest_player/`，照 Skybox 的界面和手柄） | `docs/Quest播放器交接.md`（现状、待微调、踩过的坑、怎么编译调试），细节在 `docs/client/quest_players.md` |
| 在 Windows + Quest 上让 AI 测 4XVR、排查 Emby 搜索 | `docs/Quest4XVR测试.md`（`tools/quest_test.py`、`tools/emby_progress.py`、`tools/emby_search_check.py`） |
| Quest 沉浸应用的方案、头显里的片库、关灯无追踪；今晚的实测清单 | `docs/client/quest_vr_app.md`、`docs/Quest沉浸应用实测.md` |
| 补演员头像（客户端「设置 → 演员头像」）/ 改 `gfriends_avatars.py` | `docs/tools/gfriends_avatars.md` |

## 项目概览

- **Emby**（群晖 DS920+，4.9.5.0，无 Premiere）是唯一的管理方：文件、元数据、用户、观看记录都以它为准。
- **客户端**（`client/`，Flutter + media_kit）直连 Emby，直传播放原始文件并按 Emby 规范上报进度，
  Infuse 等其他客户端能接着看。目标平台 macOS / Windows / Android / Quest3（Android 版）。
- **工具脚本**（`tools/`，Python，在 Windows 上运行）：只读摸底、多段片补 `tvshow.nfo`、按路径查条目、演员头像统计与 Gfriends 补头像（补头像已搬进客户端「设置 → 演员头像」，脚本留作对照）。
- **导入工具**（`backend/`，Python）：番号识别、导入预览、执行、撤回，片库体检（杂项移到备份、能撤回）、备份管理（自己决定删哪批），刮削（`backend/javsp/`，由用户的 JavSP fork 拷进来改的）。**不常驻**：Windows 版客户端点「导入」时运行一次。打包成 `embyjav-tool.exe` 随安装程序带，用户不用装 Python；设置都在客户端里，没有配置文件。
- **安装包**：GitHub Actions 自动打包三个平台（`.github/workflows/release.yml`）：Windows 安装程序、Mac DMG、安卓 APK（手机和 Quest 通用），在仓库 Releases 下载；发布页说明取自 `CHANGELOG.md`。

当前阶段：P3 客户端界面（P3-1、P3-2、P3-3 代码完成），待 Quest 实测。详见 `docs/architecture/overview.md` 的「当前进度」。

## 目录表

| 目录 | 内容 | 是否提交 |
|------|------|---------|
| `client/lib/emby/` | Emby 接口层：登录、读片库、播放地址、进度上报 | ✅ |
| `client/lib/player/` | 播放器层：media_kit 播放 + 上报节奏 | ✅ |
| `client/lib/library/` | JAV 领域层：番号规范化、同番号合并、版本识别、本地筛选 / 排序 / 搜索、演员 / 厂牌 / 系列、标签整理、补演员头像（Gfriends）、想要清单与订阅 | ✅ |
| `client/lib/ui/` | 浏览界面层：导航框架、首页、片库、详情、搜索、演员、厂牌、系列、VR 专区、标签整理、设置、播放页 | ✅ |
| `client/lib/platform.dart` + `android/…/MainActivity.kt` | 认出 Quest、唤起 EmbyJav VR / 4XVR / Skybox 的方法通道 | ✅ |
| `client/lib/session_store.dart` | 本地保存服务器地址、令牌、设备 ID、上次选的媒体库 | ✅ |
| `tools/` | Windows 上运行的摸底与维护脚本 | ✅ |
| `quest_player/` | Quest 上自己做的 VR 播放器（试验）：独立安卓工程，Kotlin + Meta Spatial SDK，EmbyJav 把片交给它播、它把进度报回 Emby | ✅（`build/` 不提交） |
| `backend/` | 导入工具：`cli.py` 命令行入口，`importer/` 番号识别、预览、执行与撤回、片库体检，`javsp/` 刮削，`tests/` 单测，`embyjav-tool.spec` 打包配置 | ✅ |
| `backend/.venv/` | 开发用的 Python 虚拟环境（`requirements.txt`） | ❌ |
| `client/lib/backend/` | 客户端的导入设置、运行导入工具（只在 Windows 上用） | ✅ |
| `packaging/`、`.github/workflows/`、`CHANGELOG.md` | Windows 安装程序（Inno Setup）、应用图标原图和生成脚本（`packaging/icons/`）、三平台打包与发布流程、发布页说明脚本、更新日志 | ✅ |
| `_secrets/` | 安卓发布签名的密钥和要填进 GitHub Secrets 的值 | ❌ |
| `docs/` | 方案文档 + AI 知识库 | ✅ |
| `_ref/` | 参考仓库（peach、JavSP fork） | ❌ |
| `_scratch/` | 临时脚本（如 `mock_emby.py` 假 Emby） | ❌ |
| `_survey_in*/` | Windows 上跑出的摸底结果，含片库路径等个人数据 | ❌ |

依赖方向（客户端）：`ui/ → library/ → emby/`，`ui/ → player/ → emby/`。`emby/` 和 `player/` 不区分内容类型，**不准**引用 `ui/`、`library/`。

## 常用命令

```bash
# Flutter 一律用这个 SDK（3.47.8），不要用 ~/flutter（3.13.1）
~/flutter-sdks/flutter/bin/flutter run -d macos      # 在 client/ 下运行
~/flutter-sdks/flutter/bin/flutter analyze           # 静态检查
~/flutter-sdks/flutter/bin/flutter test              # 单测（连真实 Emby 的那条默认跳过）
client/integration_test/run_tour.sh                  # 界面巡检：假 Emby + 真 Mac App，截图到 _scratch/shots/latest/
python3 tools/check_docs.py                          # 知识库自检
cd backend && .venv/bin/python -m unittest -q        # 导入工具单测（假刮削，不联网、不碰真实文件；第一次先建 .venv 装 requirements.txt）
```

## 分支

- **日常开发在 `dev` 分支**；要出 Windows 安装包时把 `dev` 合并到 `main` 再推送（用户 2026-10-28 定）。
- 推 `main` 会触发 GitHub Actions 打包三个平台（`.github/workflows/release.yml`，一次约用掉 150 分钟免费额度，macOS 最贵）；推 `dev` 不打包。
- **合并到 `main` 前，把这一批的改动写进 `CHANGELOG.md` 的「未发布」**：发布页的「更新内容」就取自这里。
- 正式版：先把 `CHANGELOG.md` 的「未发布」改成 `## v1.2.3（日期）`，再在 `main` 上打 `v1.2.3` 标签推上去。

## 最高频硬约束

1. **Emby 是唯一数据源。** 客户端不存片库副本、不存观看记录；进度只通过 Emby 的 `Sessions/Playing*` 接口上报。
2. **番号读 Emby 外部 ID `num`**，不在客户端写番号识别规则。没有 `num` 时退回名称。
3. **多段片 = Emby 剧集（Series），分段 = 集（Episode）。** 作品信息取剧集层，播放和进度按集。不要改成多段影片。
4. **NAS 上现有视频文件一律不动。** 会改文件的脚本必须「默认预览 → `--apply` 执行 → 先备份 → 支持 `--rollback`」。
5. **请求 Emby 必须直连，不走系统代理（图片也算）。** 本机 `HTTP_PROXY=127.0.0.1:7890` 转发不了 Tailscale 地址，会返回空的 502。
6. **注释和文档用中文，写「为什么」不写「做了什么」。**
7. **不提交凭据和个人数据。** `.env`、`_survey_in*/`、`_ref/`、摸底 zip 都在 `.gitignore` 里；仓库是私有的，但也不要在代码里写真实 IP、账号。

## 高风险区域

| 位置 | 为什么危险 |
|------|-----------|
| `client/lib/emby/emby_client.dart` 的 `_http`、`client/lib/main.dart` 的 `_DirectHttpOverrides` | `findProxy = DIRECT` 是故意的（后者管封面、头像）。删掉后在开了代理的机器上请求 502，且报错看起来像服务器挂了 |
| `client/lib/emby/emby_client.dart` 的 `_progressBody` | Emby 的时间单位是 tick（1 tick = 100 ns，`微秒 × 10`）。单位错了不报错，只表现为 Infuse 里续播位置离谱 |
| `client/lib/player/playback_session.dart` | 上报顺序 Playing → Progress → Stopped 不能乱；漏报 Stopped 时 Emby 会一直显示「正在播放」，续播位置也可能不更新 |
| `client/lib/emby/image_cache.dart` 的 `keyFor` | 缓存键故意不含服务器地址（内网 / Tailscale 共用一份）。键里要留着 Emby 的图片 tag，去掉的话换了封面也一直显示旧图。键里有宽度，所以请求的宽度要用固定几档，不能按显示大小算（头像用 `PersonAvatar.fetchWidth`） |
| `client/lib/emby/models.dart` 的 `fromJson` | 字段名大小写要和 Emby 一致（`ProviderIds.num` 也兼容 `Num`）。取错字段不报错，只是卡片上没番号 |
| `tools/series_nfo.py` 的 `apply` / `rollback` | 直接写 NAS 上的 `tvshow.nfo`。备份路径是媒体库根目录上一级的 `_localemby_backup/series_nfo/`，改备份逻辑前先读 `docs/tools/series_nfo.md` |
| `tools/gfriends_avatars.py` 的 `apply`、`client/lib/library/avatar_fill.dart` 的 `apply` | 直接改 Emby 的演员图片。必须先写清单再上传，否则中断后还原不了 |
| `client/lib/library/gfriends.dart` 的 `proxyRule` | 访问 GitHub 的 HttpClient 自己配代理。不要改成跟全局走（全局是直连，国内连不上 GitHub），也不要为它去掉全局直连 |
| `tools/series_nfo.py` 的 `has_data` | 「有演员或番号才算有资料」。放宽判据会拿空壳 NFO 替换空壳，之前真的发生过（方案审查记录第 14 条） |
| `quest_player/…/EmbyReporter.kt` | 试验播放器自己报进度，规则必须和 `_progressBody` / `PlaybackSession` 一样（tick、Playing → Progress → Stopped、Stopped 只报一次、直连不走代理） |
| `backend/importer/health.py` 的 `_classify_file` / `CATEGORIES` | 决定哪些东西会被移出片库。任何视频都不能进能移的类（硬约束 4）；「没有视频的文件夹」遇到不认识的文件必须不算 |
| `client/test/fixtures/work_rules.json` 和 `quest_player/…/library/Work.kt` | 作品规则 Dart、Kotlin 各一份，靠这份共用样例保持一致。改任何一边先改样例、两边测试都要过 |
| `client/lib/library/wants.dart` 的 `WantsStore.update` | 想要清单整份存在 Emby 里，必须「读最新的 → 改 → 写回」；直接拿内存里的旧数据写回会冲掉别的设备刚加的 |
| `backend/importer/backups.py` 的 `delete_batch` | 真的删除（不进回收站）。类型、批次名的检查和路径校验不能放宽；导入的备份里是旧版本视频 |
| `backend/importer/execute.py` 的 `run_batch` / `undo` | 真的移动 NAS 上的视频。每一步必须先记清单（`Manifest.add`）；去掉或调换顺序，中断后就撤回不了 |
| `backend/javsp/config.py` 的 `configure()` | 必须在第一次 `Cfg()` 之前调（各抓取器导入时就读设置，比如 javdb 的地址）；换设置要清 `Cfg.confz_instance` |
| `backend/javsp/LICENSE` | JavSP 是 GPL-3.0，不能删；安装包只自用 |
| `backend/importer/codes.py` 的日期番号 | 分隔符 `_` / `-` 是片商区别，统一成一种会让 JavSP 刮到别的片 |
| `client/android/app/build.gradle.kts` 的签名、`_secrets/embyjav-release.jks` | 安卓发布签名每次必须一样，换了密钥或丢了密钥，所有设备都只能卸载重装。密钥不能提交 |
| `quest_player/app/build.gradle.kts` 的签名和 `versionCode`、`quest_player/key.properties`、`_secrets/embyjav-vr-release.jks` | 传到 Meta 私有发布渠道后签名不能换（换了要在后台另建应用、头显卸载重装）；`versionCode` 是提交数，每次上传必须变大。`key.properties` 和密钥不能提交 |
| `client/pubspec.yaml` 的 `enable-swift-package-manager: false` | 本机 CocoaPods 1.12.1 读不了 SPM 引用，去掉后 macOS 编不过 |

## 当前进度

- ✅ P0 ①②③ Emby 摸底、设置检查、剧集层检查（结论在 `docs/方案.md` 第 11、12 节）
- ✅ P1 ① 关闭「视频」库 NFO 写回 ② 220 部多段片补 `tvshow.nfo`，演员 / 番号覆盖 100%
- ✅ P0 ④ 客户端播放验证：Mac、Android 播放、上报、Infuse 续播通过；字幕已实现待实测；Windows 白屏是远程桌面导致的，本机运行正常
- ✅ P0' Quest 播放器：2026-10-29 改为自做沉浸播放器 `quest_player/`（能播、进度报回 Emby，`docs/Quest播放器交接.md`），4XVR 兜底，DeoVR 不用了（代码已删）
- 🟡 Quest 沉浸应用（`docs/client/quest_vr_app.md`）：2026-10-30 方案定了；第 0–4 步（关灯清单、系统事件、躺着摆放、观看微调、头显里登录和片库）代码完成，待 Quest 实测（`docs/Quest沉浸应用实测.md`）
- 🟡 P3-1 导航、首页、片库、详情、搜索：代码完成、测试通过，连真实 Emby 的界面验证未完成
- 🟡 P3-2 演员、厂牌、系列、标签整理：代码完成、测试通过；映射表待用户核对；补演员头像已搬进客户端（设置 → 演员头像），待实际补一次
- 🟡 P3-3 / P4 VR 专区、Quest 布局、交给 EmbyJav VR / 4XVR / Skybox：Quest 上实测过（侧栏布局、各播放器能拉起）；EmbyJav VR 的观看体验照 Skybox 微调中
- 🟡 P2 一键导入 + JavSP 并入：代码完成（导入工具 35 条单测；打包后的工具在 Mac 上真实刮削、导入通过；设置都在客户端里）；待 GitHub Actions 出 Windows 安装包、在 Windows 上试一部
- 🟡 P1 ④ 杂项清理：做成客户端「设置 → 片库体检」，代码完成待在 Windows 上跑；③ 冲突文件来源待用户查群晖（体检里先只列出、默认不勾）
- 🟡 P5 想要清单 + 演员订阅：代码完成，数据存在 Emby 的 DisplayPreferences 里各设备共用；检查新片用 r18.dev + jav321（公开接口，Mac 上实测通过，只覆盖 DMM 收录的片）；存进真实 Emby 待实测
- ✅ AI 知识库（`docs/`）+ `tools/check_docs.py` 自检
