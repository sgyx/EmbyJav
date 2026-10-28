# 演员头像统计与 Gfriends 补头像

> 类别：tools · 更新：2026-10-28 · 状态：**已搬进客户端**（设置 → 演员头像），单测用假 Emby + 假 Gfriends 通过；还没在真实 Emby 上补过。`tools/gfriends_avatars.py` 留作开发对照

## 背景

P3 设计决定第 5 条：做演员页前先统计 Emby 里的头像覆盖率，缺的用 [Gfriends](https://github.com/gfriends/gfriends) 头像库补。
2026-10-28 发现另一类坏头像：图片在 Emby 里只是一个外部网址（如 `seejav.cyou`），NAS 不走代理连不上，Emby 取图直接返回 500，
客户端只能显示灰色占位。这类也一起补。

改的是 **Emby 的演员图片**（存在 Emby 自己的元数据目录），不碰 NAS 上的视频和 NFO。

用户 2026-10-28 定「一个程序做完以前所有流程、不要单独的配置文件」，所以从要配 `.env` 的脚本搬进客户端：
用当前登录的 Emby 账号，Mac、Windows 都能用，代理和导入刮削共用一个设置。

## 一图流（客户端）

```
设置 → 演员头像（client/lib/ui/avatar_page.dart）
  进页面：查当前账号是不是管理员（不是就只能检查）；有没撤回的上一批就显示「撤回」
  「检查」 AvatarFill.survey（client/lib/library/avatar_fill.dart）
     演员来自已读好的片库（repo.actorStats()，按作品数从多到少），不再请求一遍作品
     → 有头像的逐位查图片存在哪（6 位同时）：本地文件 / 外部网址（再实际取一次，分能取到和取不到）
     → Gfriends 索引 Filetree.json（client/lib/library/gfriends.dart，程序数据目录缓存 7 天）→ 按名字匹配
  「补全 N 位」或「先补前 20 位试试」 AvatarFill.apply
     下载 → 先写清单 → 上传 → 记上传成没成功；完了重新读取片库，演员页就有新头像
  「撤回」 AvatarFill.undo：删掉最近一批上传的，清单改名为 batch-….undone-….json
```

清单在程序数据目录的 `avatar_backup/batch-<时间>.json`。可以补好几批，撤回只撤最近一批。

## 代理

全局的 `HttpOverrides` 一律直连（为了 Emby，见 `client/lib/main.dart`），访问 GitHub 的那个 HttpClient 单独配代理（`gfriends.dart` 的 `proxyRule`）：
设置里填了就走它（`http://` 可省略；Dart 只支持 HTTP 代理，`socks5://` 不行）；没填看环境变量；都没有就直连。
代理值存在导入设置里（`ImportSettings.proxy`），演员头像页改的就是这一个。

## 脚本（旧，留作对照）

```
py -3 tools\gfriends_avatars.py              只读：写 _survey\avatar_report.md
py -3 tools\gfriends_avatars.py --apply --limit 20 / --apply / --rollback
```

读 `.env` 登录、清单在 `_survey\avatar_backup\manifest.json`，和客户端的清单互不相干。改规则时两边一起改，以客户端为准。

## 判定与匹配

| 现状 | 处理 |
|---|---|
| 本地头像 | 不动 |
| 外部网址，能取到 | 不动（报告里列出来） |
| 外部网址，取不到 | 用 Gfriends 替换 |
| 没有头像 | 用 Gfriends 补 |

- 名字匹配：全角转半角、去空格后完全相等（脚本用 Unicode NFKC；Dart 没有，`normName` 只转全角字母数字符号和全角空格，名字里实际出现的就这些）。`名前（旧名）` 这样带括号的，括号外和括号里的名字都试。
  Gfriends 的文件名是日文名，和 JavSP 写进 NFO 的演员名一致；中文译名对不上。
- 同一个人在多个厂牌目录都有时：优先文件名带 `AI-Fix` 的（放大修复过），其次取 Filetree 里目录顺序的第一个。
  这个优先级是推断的，Gfriends 的官方工具可能不同，记在 `docs/QA_PENDING.md`。

## 备份与还原

- 清单每位记 Emby 演员 ID、名字、原状态、原外部网址、图片来源；客户端的还记 `uploaded`（true / false；没有这个字段 = 中断了，不知道传没传上）。
- **先写清单再上传**：上传到一半中断，还原也能找到它。
- 客户端撤回时跳过 `uploaded: false` 的：上传明确失败，删了反而会把原来能用的外链头像也删掉。
- 脚本：清单存在时拒绝再次 `--apply`，要重做先 `--rollback`。客户端：每批一个清单，撤回最近一批。
- 还原就是删掉上传的头像。原来是「外部网址取不到」的，删掉后变成没有头像；在 Emby 里刷新这位演员的资料会重新写回网址。

## Emby 接口

| 用途 | 请求 |
|---|---|
| 演员列表 | `GET /Users/{uid}/Items?ParentId={库}&Recursive=true&IncludeItemTypes=Movie,Series&Fields=People` |
| 头像存在哪 | `GET /Items/{personId}/Images` → `Primary` 那条的 `Path`（网址开头就是外部网址） |
| 上传 | `POST /Items/{personId}/Images/Primary`，**请求体是 base64 文本**，`Content-Type` 是图片类型 |
| 删除 | `DELETE /Items/{personId}/Images/Primary`，405 时退回 `POST …/Primary/Delete` |

上传和删除要管理员账号。客户端用 `GET /Users/{uid}` 的 `Policy.IsAdministrator` 判断，不是管理员就不显示「补全」。
客户端里这几个请求在 `client/lib/emby/emby_client.dart`：`isAdministrator`、`primaryImagePath`、`primaryImageWorks`、`uploadPrimaryImage`、`deletePrimaryImage`。

## 自测

客户端：`client/test/avatar_fill_test.dart`，一个本机服务同时假扮 Emby 和 Gfriends（六位演员覆盖四种状态、AI-Fix 优先、全角名、括号旧名、
一位上传失败、DELETE 返回 405 走退回接口），检查 → 补 → 撤回走一遍；`layout_test.dart` 里有演员头像页和检查结果。

脚本：`_scratch/mock_avatar_emby.py` 是只为这个脚本写的假 Emby（4 位演员：没头像有 Gfriends、外链坏、本地有图、没头像也没 Gfriends）。
自测用了真实的 Gfriends 索引和图片：预览 → `--apply`（上传 2 张）→ 再次 `--apply` 被拒绝 → `--rollback`（删除 2 张）都符合预期。
**没验证的**：真实 Emby 对 base64 上传的反应。第一次请用「先补前 20 位试试」，在演员页确认头像出来了再补全部。

## 约定与禁止事项

- ❌ 禁止去掉「先写清单再上传」。原因：中断后没有清单就不知道传了谁，还原不了。
- ❌ 禁止替换本地已有的头像。原因：本地头像是 JavSP 或用户自己放的，质量不一定比 Gfriends 差。
- ❌ 禁止让访问 GitHub 的 HttpClient 跟着全局直连，也禁止为了它去掉全局直连。两边各管各的。
- ✅ 新的头像来源（如别的头像库）加在 `GfriendsIndex` / `match`（脚本是 `build_index` / `match`），判定和备份逻辑不用动。
