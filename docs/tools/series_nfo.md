# 多段片补 tvshow.nfo

> 类别：tools · 更新：2026-10-26 · 状态：220 部已全部执行，验证通过

## 背景

多段片在 Emby 里是剧集（Series），剧集层资料要从文件夹里的 `tvshow.nfo` 读。摸底发现：

- 219 部多段片的剧集层演员、番号等全是 0%。
- 分段 NFO 是影片格式（`<movie>`），Emby 当作分集读不了；而且其中 219 部的分段 NFO 本身也是空壳（约 10 个字段，像是 Emby 写回的）。
- 只有 `IPVR-256` 的分段 NFO 有完整资料。

所以资料只能**对占位文件重新刮削**，再转成 `tvshow.nfo`。全程不碰视频、不改分段 NFO，观看进度不受影响。

## 一图流

```
① --prepare-scrape _scrape
     每个缺资料的番号 → _scrape\input\{番号}.mp4（0 字节占位）
② JavSP 刮削占位目录（脚本会打印整行命令）
     → _scrape\output\{num}\*.nfo
③ --scraped _scrape\output            预览
   单部 --apply → Emby 里刷新该剧集元数据确认 → 全量 --apply
     刮削 NFO → as_tvshow() → 文件夹\tvshow.nfo
     原来的空壳 → 备份到 {媒体库上一级}\_localemby_backup\series_nfo\{文件夹名}\
```

## 判定逻辑（`plan`）

| 状态 | 条件 |
|------|------|
| `problem` | 文件夹里没有 `SxxEyy` 命名的视频；或各分段 NFO 番号不一致；或来源 NFO 的番号与文件夹不一致 |
| `skip` | 已有**带资料**的 `tvshow.nfo` |
| `create` / `replace` | 有可用来源：分段 NFO 本身有资料（取字段最多的那份），否则取刮削结果；`tvshow.nfo` 不存在为 create，存在（空壳）为 replace |
| `scrape` | 以上都没有，需要刮削 |

- **「有资料」= 有 `<actor>` 或有番号**（`has_data`）。只有标题、时长的算空壳。
- **番号比较忽略前导零**（`code_key`）：文件夹 `PRDVR-44` 与刮削结果 `PRDVR-044` 是同一部。

## 转换（`as_tvshow`）

- 根标签改成 `<tvshow>`。
- 去掉分集和文件技术信息字段：`season`、`episode`、`displayseason`、`displayepisode`、`showtitle`、`fileinfo`、`aired`。
- `genre`、`tag` 里被 JavSP 拼成一串的（`a,b,c`，中英文逗号都算）拆回多条并去重。

## 备份与还原

- `apply` 先写 `manifest.json`（记录是否替换了原文件、来源路径），有空壳就先 `copy2` 备份，再写新文件。
- **同一个文件夹已有 manifest 时拒绝再执行**，要重做先 `--rollback`。
- `rollback` 按 manifest：替换过的放回原文件，新建的直接删掉，然后清掉备份目录。
- 备份在 `Z:\_localemby_backup\series_nfo\`，确认一段时间没问题后再删，Windows 上的 `_scrape` 也那时一起删。

## JavSP 占位刮削的参数

由 `prepare_scrape` 打印，要点：

| 参数 | 原因 |
|------|------|
| `--oscanner.minimum_size 0` | 占位文件是 0 字节，默认会被当成太小的文件跳过 |
| `--oscanner.skip_nfo_dir false` | 不跳过已有 NFO 的目录 |
| `--osummarizer.path.output_folder_pattern "{output}\{num}"` | 按番号分目录输出，`--scraped` 按番号索引 |
| `--osummarizer.subtitle.enabled false`、`extra_fanarts.enabled false` | 只要 NFO，不要字幕和剧照 |
| `--oother.interactive false` | 非交互，批量跑 |

## 执行结果（2026-10-26）

220 个文件夹：218 个靠刮削，`IPVR-256` 用自己的分段 NFO，`PRDVR-44` 修了前导零比较后也匹配上。
剧集层演员、番号、类型、标签、发行日期 100%，厂牌和原标题 99%，简介 72%；观看记录总数不变。

## 怎么改 / 怎么新增

- **以后新导入的多段片**：P2 的导入流程应直接生成 `tvshow.nfo`，不再走这个脚本。在那之前，新加的多段片可以重复本流程（`--root` 全量预览会把已补过的标成 `skip`）。
- **改 `DROP` 字段表或拆分规则**：改完先对 1 部 `--apply`，在 Emby 里刷新该剧集元数据，确认演员、番号、厂牌都在，再批量。

## 约定与禁止事项

- ❌ 禁止放宽 `has_data`。原因：第一版只要找到分段 NFO 就当来源，全量预览才发现是在拿空壳换空壳（方案审查记录第 14 条）。
- ❌ 禁止去掉「已执行过就拒绝」的检查。原因：重复执行会让备份目录里的原文件被新文件覆盖，`--rollback` 就还原不回去了。
- ❌ 禁止让真实视频参与刮削。原因：JavSP 开了移动文件（`move_files true`），对真实目录刮削会把视频挪走。
- ✅ 刮削前确认「视频」库 NFO 写回已关闭，否则 Emby 可能把新资料再写回成空壳。

## 已知风险 / 待确认

见 `docs/QA_PENDING.md`。
