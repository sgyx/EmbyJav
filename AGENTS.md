# AGENTS.md

本仓库的 agent 规范与 Claude Code 共用一份，见 **[CLAUDE.md](CLAUDE.md)**。

速查：

- 知识库入口：`docs/index.json`
- 工作流：根索引 → 分类 `_index.json` → 具体 `.md` → 必要时回查代码
- 元规范（必读）：`docs/conventions/ai_collaboration.md`
- 方案与决策记录：`docs/方案.md`
- 不确定项登记：`docs/QA_PENDING.md`
- Flutter：一律用 `~/flutter-sdks/flutter/bin/flutter`（3.47.8），不要用 `~/flutter`（3.13.1）
- 检查：`flutter analyze`、`flutter test`（在 `client/` 下）、`python3 tools/check_docs.py`
- NAS 上的视频文件一律不动；会改文件的脚本默认预览，`--apply` 才执行
