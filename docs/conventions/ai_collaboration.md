# AI 协作元规范

> 类别：conventions · 更新：2026-10-26 · 状态：已生效

本篇是**给 AI 看的操作规则**。每次进入本仓库工作，先读完这篇再动手。

---

## 一图流 / 入口关系

```
CLAUDE.md             每次会话自动加载。只放最高频硬约束 + 知识库导航。
      ↓
docs/index.json       根索引：有哪些分类、什么任务下读哪类
      ↓
docs/<类>/_index.json 分类索引：每篇文档的摘要 / 关键词 / 章节
      ↓
docs/<类>/<主题>.md   真正的知识，含代码路径
      ↓
源码                  只在文档不够用时才进入

docs/方案.md          方案与决策记录：为什么这样设计、摸底数据、审查记录。想知道「为什么」时查
```

| 入口文件 | 用途 |
|---------|------|
| `CLAUDE.md` | 会话级硬约束、目录表、常用命令、高风险区域、当前进度。**不放**能在 `docs/` 找到的细节 |
| `AGENTS.md` | 给非 Claude agent 的速查，内容指向 `CLAUDE.md` |
| `docs/index.json` | 知识库主入口，选分类 |
| `docs/方案.md` | 方案文档（有版本号）。知识库写「现在是什么、怎么改」，方案写「为什么、怎么决定的」 |
| `docs/QA_PENDING.md` | 不确定项登记处。**禁止把猜测写成事实** |

---

## 标准工作流（4 步，不要跳）

1. **读根索引** `docs/index.json`，按 `when_to_read` 选 1–3 个分类。
2. **读分类索引** `docs/<类>/_index.json`，看 `keywords` 和 `sections.about` 选具体文档。
3. **读文档**，按文档里给出的路径直接打开源码，不要全仓 grep。
4. **改完代码回查**「变更 → 文档同步表」，该更新的文档和代码放在同一次提交里，然后跑 `python3 tools/check_docs.py`。

---

## 任务 → 文档映射速查表

| 你要做的事 | 先读 |
|-----------|------|
| 第一次进仓库、判断某件事归哪个组件 | `architecture/overview.md` |
| 搭环境、编译报错、装到手机、连不上 Emby | `architecture/build_and_env.md` + `conventions/pitfalls.md` |
| 从 Emby 读数据、判断番号 / 多段 / 多版本 / VR | `emby/library_conventions.md` |
| 加或改 Emby 请求、鉴权、报错文案 | `emby/api_usage.md` |
| 加页面、改导航、动本地存储 | `client/structure.md` |
| 改播放、续播、进度上报 | `client/playback.md` + `emby/api_usage.md` |
| 改摸底脚本、给 Windows 重新打包 | `tools/survey_scripts.md` |
| 补 NFO、动 NAS 上的文件 | `tools/series_nfo.md` + `conventions/code_style.md`（改文件规则） |
| 开始写后台程序（P2） | `architecture/overview.md` + `docs/方案.md` 5.2 |
| 写代码前确认风格、注释语言 | `conventions/code_style.md` |

---

## 变更 → 文档同步表

| 改动 | 必须同步的文档 |
|------|---------------|
| 改 `client/pubspec.yaml`、换 Flutter SDK、改平台工程配置 | `architecture/build_and_env.md`、`client/README.md` |
| `EmbyClient` 增删接口、改请求参数或 `Fields` | `emby/api_usage.md` |
| `EmbyItem` 增删字段 | `emby/library_conventions.md`「字段怎么读」、`client/structure.md` |
| 改 `PlaybackSession` 的上报时机或间隔 | `client/playback.md` |
| 增删页面、改导航、改 `SessionStore` | `client/structure.md` |
| 改 `tools/` 下任何脚本 | 对应的 `tools/*.md`；记得重新打包 `localemby-survey.zip` |
| 片库结构或 Emby 设置有变化 | `docs/方案.md` 5.1 + `emby/library_conventions.md` |
| 阶段完成、路线图变化 | `architecture/overview.md` + `CLAUDE.md`「当前进度」+ `docs/方案.md` 路线图 |
| 新增顶层目录（如 `backend/`） | `architecture/overview.md` + `CLAUDE.md` 目录表 + `docs/index.json` 加分类 |
| 踩到新坑 | `conventions/pitfalls.md`（**带日期**） |
| 改作品规则：`client/lib/library/work.dart`、`client/lib/ui/vr_actions.dart` 的 `projectionOf`，或 Quest 播放器的 `library/Work.kt` | 先改共用样例 `client/test/fixtures/work_rules.json`，Dart 和 Kotlin 两边的测试都要过（`docs/client/quest_vr_app.md`「代码在哪」） |
| 用户回答了 QA_PENDING 里的问题 | 回填到对应文档，条目移到「已解决」 |

---

## 反模式表

| ❌ AI 常犯 | ✅ 正解 |
|-----------|--------|
| 没核实就下结论（「信息应该在剧集层」） | 先写只读检查拿到数据再下结论。真实案例：方案审查记录第 13 条，假设剧集层有资料，摸底后发现全是空的 |
| 只看「找到了文件」就当作有数据 | 检查内容本身。真实案例：`series_nfo.py` 第一版把空壳 NFO 当资料来源（审查记录第 14 条） |
| 在客户端写番号识别正则 | 读 Emby 外部 ID `num` |
| 为了展示效果去改 NAS 上的文件名或目录 | 现有文件一律不动，展示由客户端决定（设计原则第 6、7 条） |
| 用 `~/flutter` 跑命令 | 用 `~/flutter-sdks/flutter/bin/flutter` |
| 看到 502 就以为 Emby 挂了 | 先查是不是走了代理（`pitfalls.md`） |
| 网络慢就怀疑播放器 | 先看 Tailscale 是不是走了 DERP 中转 |
| 直接让用户在生产片库上跑 `--apply` | 先全量预览 → 单部 `--apply` → Emby 里确认 → 再批量 |
| 在 `CLAUDE.md` 里堆细节 | `CLAUDE.md` 每次会话全量加载，是最贵的上下文。细节下沉到 `docs/` |
| 拿不准就在正文里写「应该是 / 大概」 | 写进 `docs/QA_PENDING.md` 等用户确认，正文只写确定的事 |

---

## 和用户协作的方式

- **用中文回答。**
- 用户不在 Windows 主机旁边时，Windows 上的操作要给**完整步骤**（在哪个文件夹、用 PowerShell 还是双击、粘贴哪一整行命令），
  用户跑完会把输出或文件发回来。
- 用户在 Windows 上通过双击 `JavSP.exe` 运行 JavSP；命令行参数要写成能在 `JavSP.exe` 所在文件夹的 PowerShell 里直接粘贴运行的一整行。
- 结论性的发现（摸底数据、方案调整）写进 `docs/方案.md`，并在文首更新版本号。

---

## 回复模板（三段式）

```
## 变更摘要
- 改了什么，为什么

## 验证
- 跑了哪条命令 / 在设备上怎么核对的，结果如何（贴关键输出）

## 剩余风险 / 待确认
- 没覆盖到的场景；已记入 QA_PENDING 的条目
```

---

## AI 自检 Checklist（每次回复前过一遍）

- [ ] 文档里引用的每一个代码路径都真实存在（`python3 tools/check_docs.py`）
- [ ] 改了代码的，对照「变更 → 文档同步表」同步了文档
- [ ] 改了客户端的，`flutter analyze` 和 `flutter test` 通过
- [ ] 改了会动文件的脚本的，「预览 / `--apply` / 备份 / `--rollback`」四件套都在
- [ ] 新写的代码有中文注释，且注释写的是「为什么」不是「做了什么」
- [ ] 没有把真实 IP、账号、片库路径写进提交的文件
- [ ] 不确定的事进了 `QA_PENDING.md`，没有在正文里编
- [ ] 报告结果是实话：测试失败就说失败并贴输出，跳过的步骤明确说跳过了

---

## 约定与禁止事项

- ✅ 文档给**路径 + 职责**，代码示例控制在 3–10 行。
  原因：贴长代码的文档必然滞后于代码，而滞后的文档比没有文档更有害。
- ✅ 每条「禁止」都要写原因。
  原因：不写原因的话，下一个 AI 会认为这是洁癖并绕过去。
- ❌ 禁止为了让验证通过而放宽判据（例如 `has_data`）。
- ❌ 禁止在没有跑通构建 / 测试的情况下声称「已完成」。

---

## 已知风险 / 待确认

见 `docs/QA_PENDING.md`。
