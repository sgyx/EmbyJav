# 代码风格与注释要求

> 类别：conventions · 更新：2026-10-26 · 状态：已生效

## 语言与技术栈基线

| 项 | 取值 | 出处 |
|----|------|------|
| 客户端 | Dart / Flutter 3.47.8，Material 3 深色主题 | `client/pubspec.yaml`、`client/lib/main.dart` |
| Lint | `flutter_lints` 默认规则，排除平台目录 | `client/analysis_options.yaml` |
| 格式 | `dart format`（2026-10-26 全量格式化过一次，提交 `511b8c6`） | |
| 播放 | media_kit（libmpv） | `client/lib/player/playback_session.dart` |
| HTTP | `package:http` + `IOClient`（为了能关掉代理） | `client/lib/emby/emby_client.dart` |
| 工具脚本 | Python 3.9+，**只用标准库**，`from __future__ import annotations` + 类型标注 + `pathlib` | `tools/*.py` |
| 后台程序（P2） | Python + FastAPI + SQLite（计划） | `docs/方案.md` 5.2 |

## 注释

- **注释和文档一律用中文。**
- **写「为什么」，不写「做了什么」。**

  ```dart
  // ❌ 设置代理为直连
  // ✅ Emby 只在家里内网或 Tailscale 上访问，一律直连：不走系统里配置的 HTTP 代理。
  //    代理转发 Tailscale 地址会返回空的 502（本机的 HTTP_PROXY=127.0.0.1:7890 就是这样）。
  ```

- 类和非平凡方法写 `///` 文档注释，说明职责和约束（参考 `PlaybackSession` 的类注释写了上报规则）。
- 单位不自明的字段要注明：Emby 的 `*Ticks` 是 100 ns。
- Python 脚本开头的 docstring 必须写：做什么、是否只读、输出在哪、Windows 上的用法示例。

## 命名

- Dart 按职责分目录：`emby/`（接口）、`player/`（播放）、`ui/`（界面），不按页面镜像。
- 页面类后缀 `Page`；Emby 返回的数据统一用 `EmbyItem`，不要为每种条目再造一套模型，除非字段差异大到无法共用。
- 用户可见的概念用 JAV 的说法：「作品」「多段」「片段」「番号」，不用 Emby 的「剧集」「集」。

## 会改文件的脚本：四件套

任何会写 NAS 或改 Emby 的脚本都必须：

1. **默认只预览**，打印每一项会做什么，并把完整结果存到 `_survey/` 下。
2. **`--apply` 才执行**。
3. **执行前先备份**，备份放在媒体库外（如 `_localemby_backup/<脚本名>/`），并写 manifest 记录做了什么。
4. **支持 `--rollback`**，按 manifest 还原。

推荐的执行顺序：全量预览 → 单部 `--apply` → 在 Emby 里确认 → 全量 `--apply`。
参考实现：`tools/series_nfo.py`。

## 约定与禁止事项

- ❌ 禁止在代码和提交的文件里写真实 IP、账号、密码。示例地址写 `100.x.x.x`、`192.168.1.10`。
- ❌ 禁止工具脚本引入第三方依赖。原因：Windows 主机上只装了 Python，用户要能直接 `py -3` 运行。
- ❌ 禁止删除或移动 NAS 上的文件，清理也只能「移到媒体库外的备份目录」。原因：设计原则第 4、6 条。
- ✅ 错误要给用户看得懂的中文提示（参考 `EmbyException.toString()`）。

## 已知风险 / 待确认

见 `docs/QA_PENDING.md`。
