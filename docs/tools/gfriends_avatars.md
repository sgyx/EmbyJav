# 演员头像统计与 Gfriends 补头像

> 类别：tools · 更新：2026-10-28 · 状态：脚本完成，用假 Emby 自测通过；还没在真实 Emby 上跑

## 背景

P3 设计决定第 5 条：做演员页前先统计 Emby 里的头像覆盖率，缺的用 [Gfriends](https://github.com/gfriends/gfriends) 头像库补。
2026-10-28 发现另一类坏头像：图片在 Emby 里只是一个外部网址（如 `seejav.cyou`），NAS 不走代理连不上，Emby 取图直接返回 500，
客户端只能显示灰色占位。这类也一起补。

改的是 **Emby 的演员图片**（存在 Emby 自己的元数据目录），不碰 NAS 上的视频和 NFO。

## 一图流

```
py -3 tools\gfriends_avatars.py              只读
  登录 Emby → 读「视频」库全部作品的演员（People.Type == Actor）
  → 每位演员看头像：没有 / 本地文件 / 外部网址（外部网址实际取一次，分能取到和取不到）
  → 下载 Gfriends 索引 Filetree.json（缓存 7 天：_survey\gfriends_Filetree.json）→ 按名字匹配
  → 写 _survey\avatar_report.md

py -3 tools\gfriends_avatars.py --apply --limit 20     先试 20 位（按作品数从多到少）
py -3 tools\gfriends_avatars.py --apply                全部
  「没有头像」和「外部网址取不到」且 Gfriends 有的 → 下载 → 先写清单 → 上传到 Emby

py -3 tools\gfriends_avatars.py --rollback
  按清单逐个删掉上传的头像，清单改名为 manifest.rolledback.<时间>.json
```

Windows 主机要能访问 GitHub（`raw.githubusercontent.com`），走系统代理即可；访问 Emby 和其他摸底脚本一样。

## 判定与匹配

| 现状 | 处理 |
|---|---|
| 本地头像 | 不动 |
| 外部网址，能取到 | 不动（报告里列出来） |
| 外部网址，取不到 | 用 Gfriends 替换 |
| 没有头像 | 用 Gfriends 补 |

- 名字匹配：全角转半角、去空格后完全相等。`名前（旧名）` 这样带括号的，括号外和括号里的名字都试。
  Gfriends 的文件名是日文名，和 JavSP 写进 NFO 的演员名一致；中文译名对不上。
- 同一个人在多个厂牌目录都有时：优先文件名带 `AI-Fix` 的（放大修复过），其次取 Filetree 里目录顺序的第一个。
  这个优先级是推断的，Gfriends 的官方工具可能不同，记在 `docs/QA_PENDING.md`。

## 备份与还原

- 清单：`_survey\avatar_backup\manifest.json`，每位记 Emby 演员 ID、名字、原状态、原外部网址、图片来源。
- **先写清单再上传**：上传到一半中断，还原也能找到它。
- 清单存在时拒绝再次 `--apply`，要重做先 `--rollback`。
- 还原就是删掉上传的头像。原来是「外部网址取不到」的，删掉后变成没有头像；在 Emby 里刷新这位演员的资料会重新写回网址。

## Emby 接口

| 用途 | 请求 |
|---|---|
| 演员列表 | `GET /Users/{uid}/Items?ParentId={库}&Recursive=true&IncludeItemTypes=Movie,Series&Fields=People` |
| 头像存在哪 | `GET /Items/{personId}/Images` → `Primary` 那条的 `Path`（网址开头就是外部网址） |
| 上传 | `POST /Items/{personId}/Images/Primary`，**请求体是 base64 文本**，`Content-Type` 是图片类型 |
| 删除 | `DELETE /Items/{personId}/Images/Primary`，405 时退回 `POST …/Primary/Delete` |

上传和删除要管理员账号（`.env` 里的 `EMBY_USER` 本来就是管理员）。

## 自测

`_scratch/mock_avatar_emby.py` 是只为这个脚本写的假 Emby（4 位演员：没头像有 Gfriends、外链坏、本地有图、没头像也没 Gfriends）。
自测用了真实的 Gfriends 索引和图片：预览 → `--apply`（上传 2 张）→ 再次 `--apply` 被拒绝 → `--rollback`（删除 2 张）都符合预期。
**没验证的**：真实 Emby 对 base64 上传的反应。第一次请先 `--apply --limit 20`，在客户端演员页确认头像出来了再跑全部。

## 约定与禁止事项

- ❌ 禁止去掉「先写清单再上传」。原因：中断后没有清单就不知道传了谁，还原不了。
- ❌ 禁止替换本地已有的头像。原因：本地头像是 JavSP 或用户自己放的，质量不一定比 Gfriends 差。
- ✅ 新的头像来源（如别的头像库）加在 `build_index` / `match`，判定和备份逻辑不用动。
