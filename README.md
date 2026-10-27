# EmbyJav

个人用的 JAV 片库方案：**Emby 负责管理和观看记录，自研客户端负责按 JAV 的方式展示和播放。**

完整方案、摸底结论和每一步的决定见 [docs/方案.md](docs/方案.md)。

## 目录

| 目录 | 内容 |
|---|---|
| [docs/](docs/) | 方案文档 + AI 知识库（入口 `docs/index.json`，AI 协作规范见 [CLAUDE.md](CLAUDE.md)） |
| [client/](client/) | Flutter + media_kit 客户端（Mac / Windows / Android / Quest），见 [client/README.md](client/README.md) |
| [tools/](tools/) | 在 Windows 上运行的摸底与维护脚本：Emby 摸底、NAS 摸底、多段片补 `tvshow.nfo`、按路径查 Emby 条目、Quest 播放测试准备（`quest_test.py`，配合 [docs/Quest测试流程.md](docs/Quest测试流程.md)） |

## 工具脚本

在 Windows 上使用：复制 `.env.example` 为 `.env`（或 `.env.txt`），填写 Emby 地址、账号和 NAS 挂载路径，然后双击 `run_survey.bat`，或单独运行 `tools\` 下的脚本。所有会改动文件的脚本都默认只预览，加 `--apply` 才执行，并支持 `--rollback`。
