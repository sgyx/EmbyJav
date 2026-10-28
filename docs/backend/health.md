# 片库体检、清理与备份管理

> 类别：backend · 更新：2026-10-28 · 状态：代码完成，单测通过（后端 4 条 + 客户端调用 1 条 + 布局）；还没在真实片库上跑过

路线图 P1 ③④。摸底（`docs/方案.md` 第 11 节）发现片库里有 3 个 `.torrent`、48 个 `.db` 缩略图缓存、
Synology Drive 留下的 `…_Conflict.nfo`、带转载站前缀的文件名。用户 2026-10-28 定「一个程序做完所有事」，
所以清理做成 Windows 版客户端里的功能，不写单独的脚本。

## 一图流

```
设置 → 片库体检（client/lib/ui/library_health_page.dart，只在 Windows 上有）
  进页面自动检查：embyjav-tool health → importer/health.py scan（只读）
  按类显示：数量、大小、说明；能移的类有勾选框（默认勾哪些由后台定），条目 ≤ 5 的类直接展开
  「移到备份」：clean --ids … → 重新扫描一遍，只移这次还在、属于能移的类的 → 备份目录，记清单
  「撤回上次清理」：clean-undo → 按清单放回原处（和导入共用 execute.undo）
```

备份目录：导入备份的旁边，`{片库上一级}\_localemby_backup\cleanup\<批次>\files\<片库里的相对路径>`，和片库在同一个共享里，移动瞬间完成。
导入和清理各有各的清单目录，「撤回上一批导入」不会撤回清理，反过来也一样。

不用通知 Emby 扫描：移走的都不是视频，Emby 里没有对应的条目。

## 备份管理（设置 → 备份）

备份留多久用户 2026-10-28 定：做成按钮，自己决定删哪批。`backend/importer/backups.py` + `client/lib/ui/backups_page.dart`，只在 Windows 上有。

```
_localemby_backup\              （= 导入设置的 backup 的上一级）
  import\<批次>\                导入：manifest.json + replaced\（被替换下来的旧版本，是视频）
  cleanup\<批次>\               片库体检：manifest.json + files\
  series_nfo\<文件夹名>\         以前 tools/series_nfo.py 补 tvshow.nfo 的备份，整个目录算一项
```

- 每批显示：时间、状态（还能撤回 / 已撤回只剩清单 / 较早的一批）、项数、视频数、大小。「还能撤回」和 `execute.latest_batch` 同一个判法：这一类里最新的没撤回的那批。
- 删除是真的删（`shutil.rmtree`）。备份本来就在片库外，再移一次没意义。
- 只删认得的：类型只能是 `import` / `cleanup` / `series_nfo`，批次名必须是 `20261028-120000-abcd` 这种格式，路径解析后必须还在对应目录里。名字对不上的目录不列、不删。
- 有视频的批次（导入替换下来的旧版本），确认框里要多勾一下「我知道删了就找不回来」，删除按钮才能点（`backups_page_test.dart` 守着）。
- 命令：`backups`、`backup-delete 类型 批次`。

## 分类

| 类 | 判据 | 处理 | 默认 |
|---|---|---|---|
| 下载残留和系统缓存 `junk` | `.torrent` `.url` `.lnk`、下载临时文件（`.xltd` `.td` `.!qb` `.part` `.aria2`…）、`Thumbs.db` `desktop.ini` `.DS_Store`、`._` 开头的 macOS 附属文件 | 移到备份 | 勾 |
| 没有视频的文件夹 `orphan` | 第一层文件夹里只有资料、图片、字幕、杂项（或是空的） | 整个文件夹移到备份 | 勾 |
| 同步冲突文件 `conflict` | 文件名主干以 `_Conflict` 结尾（Synology Drive 的命名：`原名_电脑名_Oct-19-235354-2025_Conflict.nfo`），不是视频 | 移到备份 | **不勾**：来源没查清（`docs/QA_PENDING.md`），清了还会再来 |
| 同步冲突留下的视频副本 `conflict_video` | 同上，但是视频 | 只列出 | — |
| 认不出番号的视频 `unrecognized` | 文件名和所在文件夹名都认不出番号（规则同导入，`codes.extract_code`） | 只列出 | — |
| 文件名带转载站前缀 `promo` | 视频或字幕的文件名经 `codes.strip_promo` 会变（如 `hhd800.com@PRED-792.mp4`），备注里给出应有的名字 | 只列出 | — |
| 很小的视频 `small_video` | 小于导入的门槛（100 MB） | 只列出 | — |
| 不认识的文件 `unknown` | 不是视频、NFO、图片、字幕、`.bif`，也不是杂项（包括没有扩展名的） | 只列出 | — |

- 不进 `.`、`#`、`@` 开头的目录（群晖的 `@eaDir`、`#recycle`），和导入一样。
- 「没有视频的文件夹」要确定：文件夹里有**不认识的文件**就不算（可能是少见格式的视频，如 `.ogv`），改成把那个文件列进「不认识的文件」。
- 判定为「没有视频的文件夹」时，里面的杂项不再单列（整个文件夹一起走）。
- 每一项的 id 是相对路径的 SHA-1 前 12 位；客户端传 id 回来，后台重新扫描后按 id 找，扫描结果变了的不会被误移。

## 文件

| 文件 | 职责 |
|---|---|
| `backend/importer/health.py` | `CATEGORIES`（类的标题、说明、能否移动、默认勾选，客户端照着显示）、`scan`、`clean`、`undo_latest`、`latest` |
| `backend/importer/service.py` | `ImportService.health / clean / undo_clean`；清理的备份目录是 `settings.backup.parent / "cleanup"` |
| `backend/cli.py` | `health`、`clean --ids ID,ID`、`clean-undo` |
| `client/lib/backend/import_tool.dart` | `health()`、`clean(ids)`、`undoClean()`；`HealthReport`、`HealthCategory`、`HealthFinding`、`CleanResult` |
| `client/lib/ui/library_health_page.dart` | 页面；`initialReport` 只给布局测试用 |
| `backend/importer/backups.py` | 备份列表（`list_batches`）、删除（`delete_batch`，只删认得的） |
| `client/lib/ui/backups_page.dart` | 设置 → 备份；`initialList` 只给布局测试用 |
| `backend/tests/test_backups.py`、`client/test/backups_page_test.dart` | 列表的状态和大小、不认得的不删；有视频的要多勾一下 |
| `backend/tests/test_health.py` | 照摸底见过的样子搭片库：分类、只移能移的、视频不动、撤回、命令行 |

## 测试

```bash
cd backend && .venv/bin/python -m unittest -q tests.test_health
cd client && ~/flutter-sdks/flutter/bin/flutter test test/import_tool_test.dart   # 客户端 → cli.py：体检 → 移到备份 → 撤回
```

**没验证的**：真实片库（SMB 上的 `Z:\视频`）的扫描速度和结果。第一次请先看列出的东西对不对，再移。

## 约定与禁止事项

- ❌ 禁止把任何视频放进能移的类（硬约束 4）。冲突副本、广告小视频也只列出。
- ❌ 禁止体检直接删除。移到备份 + 清单，能撤回；备份什么时候删由用户在「设置 → 备份」里定。
- ❌ 禁止放宽 `delete_batch` 的名字检查，也禁止去掉有视频时的「多勾一下」：删除不可恢复。
- ❌ 冲突文件来源查清之前，不要把 `conflict` 改成默认勾选。
- ✅ 加一类：在 `CATEGORIES` 加一行、在 `_classify_file` 里判，`test_health.py` 加用例；客户端不用改。
