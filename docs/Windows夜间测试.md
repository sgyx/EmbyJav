# Windows 夜间测试（2026-10-28 的新功能）

> 写于 2026-10-28。用途：用户晚上在 **Windows 电脑**上让 AI 读取本文件，**由 AI 自己按步骤测试**，结果填进第 8 节，提交到 `dev` 分支。
> 第二天在 Mac 上根据结果继续。

---

## 0. 给 AI 的说明（请先读完这一节）

- 你要**自己动手**测试，不是指导用户。能用命令行完成的（第 4 节）全部自己做；界面部分（第 5 节）如果你能操作桌面（截图、点击），就自己做，不能的话整理成清单请用户点，并把用户看到的结果记下来。
- 用户偏好**中文**，说话直接、少用术语。给用户看的命令一条一个代码块。
- 每做完一步，**马上把结果记进第 8 节的表格**（通过 / 失败 / 跳过 + 一句说明，失败时贴出关键报错）。不要等到最后凭记忆写。
- **安全规则（必须遵守）**：
  1. **不要动真实片库里的任何文件。** 真实片库是 `Z:\视频`（以用户的设置为准）。导入、片库体检的「移到备份」、删除备份，**只在测试目录 `Z:\_embyjav_test` 里做**（第 4.3 节建）。对真实片库只允许「片库体检」的**检查**（只读）。
  2. 不要改 Emby 的服务器设置；不要删除 Emby 里的条目。唯一允许改 Emby 数据的是：第 5.5 节补演员头像（能撤回）、第 5.6 节想要清单 / 订阅（测完要清理）。
  3. 不要提交 `.env`、测试目录、截图里的个人信息。仓库已经用 `.gitignore` 排除了 `.env`。
  4. 不要删除 `Z:\_localemby_backup`（真实的备份）里的任何东西。备份页的删除只对测试目录里的备份做。
- 背景：项目总览见 [CLAUDE.md](../CLAUDE.md)；一般不需要通读其他文档，遇到具体问题再按第 9 节的指引去查。
- 测试结束后：按第 6 节收尾，把第 8 节填好，**经用户同意后**提交并推送到 `dev` 分支（不要推 `main`）。

---

## 1. 这次要测什么

都是 2026-10-28 在 Mac 上写的，单测都通过了，但**没在 Windows 和真实 Emby / NAS 上跑过**：

| # | 功能 | 在哪 | 主要不确定的地方 |
|---|---|---|---|
| F1 | Windows 安装包 | GitHub Releases「最新构建」 | GitHub Actions 打的包能不能装、能不能打开 |
| F2 | 一键导入 + 刮削（JavSP 已并入） | 侧栏「导入」、设置 →「导入与刮削」 | 打包后的导入工具在 Windows 上能不能刮削、移动 NAS 文件；**导入时会不会闪黑色命令行窗口** |
| F3 | 片库体检 | 设置 →「片库体检」 | 真实片库扫描的速度和结果是否合理 |
| F4 | 备份管理 | 设置 →「备份」 | 列表、删除 |
| F5 | 补演员头像（Gfriends） | 设置 →「演员头像」 | **真实 Emby 接不接受 base64 上传** |
| F6 | 想要清单 + 演员订阅 + 检查新片 | 侧栏「想要」、演员页「订阅新片」「库外作品」 | **存进真实 Emby（DisplayPreferences）能不能成功**；检查新片（r18.dev + jav321）在 Windows 的代理下能不能用、认人准不准 |
| F7 | 图片缓存修复 | 演员页、厂牌 / 系列页 | 换窗口大小后头像不再重新下载；坏头像不再反复请求 |
| F8 | 侧栏样式修复 | 左侧导航 | 展开时有文字和「EMBYJAV」标题 |

---

## 2. 环境

| 项目 | 情况 |
|---|---|
| NAS | 群晖 DS920+，Emby 4.9.5，用户 `sgyx`（管理员） |
| Emby 地址 | 以仓库根目录 `.env`（或 `.env.txt`）里的 `EMBY_URL` 为准 |
| `Z:` | NAS 共享 `sgyx` 的 SMB 映射盘；`Z:\视频` 是片库，`Z:\临时` 是下载文件夹 |
| 代理 | Windows 上开着代理软件。端口用下面的命令看（`ProxyServer` 那一项，比如 `127.0.0.1:7897`），后面填设置时用 `http://` + 它 |
| 仓库 | 用户 Windows 上的 EmbyJav 仓库（以前做 Quest 测试时用过的那个文件夹） |
| 程序装在哪 | `%LOCALAPPDATA%\Programs\EmbyJav\EmbyJav.exe`（2026-10-28 前的版本叫 `localemby.exe`）；导入工具在同目录 `tools\embyjav-tool\embyjav-tool.exe` |

看代理端口：

```powershell
Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' | Select-Object ProxyEnable, ProxyServer
```

后面的命令里用 `$PROXY` 代表 `http://127.0.0.1:端口`，先设好：

```powershell
$PROXY = "http://127.0.0.1:7897"   # 换成上面看到的端口
```

---

## 3. 准备

### 3.1 拉最新代码（dev 分支）

在仓库目录打开 PowerShell：

```powershell
git fetch
git checkout dev
git pull
```

确认这几个文件存在：`tools\check_emby_features.py`、`tools\make_test_sandbox.py`、`docs\Windows夜间测试.md`（就是本文件）。

### 3.2 `.env`

仓库根目录要有 `.env` 或 `.env.txt`（`EMBY_URL`、`EMBY_USER`、`EMBY_PASSWORD`）。以前做 Quest 测试时复制过一份；没有的话请用户提供，**不要把内容打印出来或提交**。

### 3.3 Python

```powershell
py -3 --version
```

3.9 以上即可（第 4 节的脚本只用标准库）。

### 3.4 安装包

1. 先确认安装包是**今天的新代码**打的：打开 https://github.com/sgyx/EmbyJav/releases ，看「最新构建」（tag `nightly`）的发布时间和说明里的提交号，要晚于 / 等于 `dev` 合并到 `main` 的那次提交（`git log origin/main -1` 看）。
   仓库是私有的：有 `gh` 命令就用下面的命令下载，没有就请用户在浏览器里登录后下载 `EmbyJav-Setup-*.exe`。

   ```powershell
   gh release download nightly --repo sgyx/EmbyJav --pattern "EmbyJav-Setup-*.exe" --dir $env:TEMP
   ```

2. 如果最新构建**比今天的代码旧**或者打包失败（Actions 页面 https://github.com/sgyx/EmbyJav/actions 里是红叉）：**停下来告诉用户**，把失败的步骤和日志最后几十行记进第 8 节。第 4 节里不依赖安装包的步骤（4.1）可以先做。
3. 运行安装程序（装到当前用户目录，不需要管理员）。装完确认：

   ```powershell
   Test-Path "$env:LOCALAPPDATA\Programs\EmbyJav\EmbyJav.exe"
   Test-Path "$env:LOCALAPPDATA\Programs\EmbyJav\tools\embyjav-tool\embyjav-tool.exe"
   ```

后面用 `$TOOL` 代表导入工具：

```powershell
$TOOL = "$env:LOCALAPPDATA\Programs\EmbyJav\tools\embyjav-tool\embyjav-tool.exe"
```

---

## 4. 第一部分：命令行测试（AI 全部自己做）

导入工具每条命令在标准输出打印 JSON（一行一个），出错时打印 `{"error": "原因"}` 并且退出码是 1。下面「预期」里写的是要检查的关键点。
看 JSON 不方便时可以接 `| ConvertFrom-Json`，或者把输出存到文件再看。

### 4.1 Emby 接口自检（F5、F6 的关键）

```powershell
py -3 tools\check_emby_features.py
```

预期：
- `[通过] 登录`、`[通过] 当前账号是管理员`。
- `[通过] 想要清单能存进 Emby（DisplayPreferences 读写）` —— **这一项最重要**。失败的话 F6 整个用不了，把打印出的返回内容完整记下来。
- `[通过] 演员头像接口（查头像存在哪）`。
- 「Emby 里的想要清单」只是提示，记下现在是几部、订阅几位（应该是空的或很少）。

这个脚本只会写一份测试用的数据（Id `embyjav-selftest`），不碰想要清单本身。

### 4.2 搭测试目录

```powershell
py -3 tools\make_test_sandbox.py Z:\_embyjav_test --proxy $PROXY
```

预期：打印「测试目录建好了」。`Z:\_embyjav_test\` 下有 `临时\`、`视频\`、`settings_cli.json`。
视频是假的空文件（每个 120 MB 左右，内容全是 0），番号是真的。

导入工具每条命令都接 `| ForEach-Object { $_ }`（或其他管道）：它是无窗口程序，不接管道时 PowerShell 不等它结束、也拿不到输出。
手写 JSON 文件时 Windows PowerShell 5.1 的 `Out-File -Encoding utf8` 会带 BOM，2026-10-29 起导入工具能读；更早的版本会报 `Unexpected UTF-8 BOM`。

后面用 `$S` 代表测试设置：

```powershell
$S = "Z:\_embyjav_test\settings_cli.json"
```

### 4.3 导入（F2）

**① 预览**

```powershell
& $TOOL --settings $S plan
```

预期 5 项：

| 番号 | status | action | 说明 |
|---|---|---|---|
| ABF-017 | ready | import | 根目录单文件，目标名 `ABF-017-C.mp4` |
| SSIS-001 | ready | **replace** | 下载名带 `hhd800.com@`；测试片库里已有 SSIS-001，所以是冲突、默认替换 |
| OFJE-252 | ready | import | 两段，目标名 `OFJE-252 S01E01.mp4`、`OFJE-252 S01E02.mp4` |
| （无） | downloading | skip | MIDV-001 文件夹里有 `.xltd` 临时文件 |
| （无） | unrecognized | skip | `random_video.mp4`，备注「认不出番号，请手动填写」 |

`预告\SSIS-002.mp4` 小于 100 MB，不应出现在预览里。

**② 手动填番号**（取上一步 unrecognized 那项的 `id`）

```powershell
& $TOOL --settings $S override <那一项的id> --code ABP-123
```

预期：返回的预览里那一项变成 `ABP-123`、`ready`。

**③ 执行导入**（会真的联网刮削，4 部大约 1～2 分钟）

```powershell
& $TOOL --settings $S import | ForEach-Object { $_ }
```

（导入工具是无窗口程序，**一定要接管道**，不然 PowerShell 不等它结束，见 `docs/conventions/pitfalls.md`。）

预期：
- 过程中打印 `{"progress": "…"}`，最后一行 `results` 里 ABF-017、SSIS-001、OFJE-252、ABP-123 都是 `done`；MIDV-001 和另一项是 `skipped`。
- 某部是 `failed` 时记下 `message`（多半是刮不到资料或代理不通），文件应该还留在 `临时\` 里。
- 检查片库：

  ```powershell
  Get-ChildItem Z:\_embyjav_test\视频\ABF-017-C, Z:\_embyjav_test\视频\OFJE-252, Z:\_embyjav_test\视频\SSIS-001 | Select-Object Directory, Name
  ```

  - `ABF-017-C\`：`ABF-017-C.mp4`、`movie.nfo`、`poster.jpg`、`fanart.jpg`（中文字幕版，**没有** `.srt`）
  - `OFJE-252\`：两段 `S01E01` / `S01E02`、`tvshow.nfo`（不是 movie.nfo）、海报、背景图
  - `SSIS-001\`：新的 `SSIS-001.mp4`、`movie.nfo`、图片，一般还有下载到的 `SSIS-001.srt`
  - 打开 `ABF-017-C\movie.nfo` 看一眼：有标题、演员、`<num>` 或 `uniqueid`。
- 旧的 SSIS-001 被移到了 `Z:\_embyjav_test\_localemby_backup\import\<批次>\replaced\SSIS-001\`。

**④ 状态**

```powershell
& $TOOL --settings $S status | ForEach-Object { $_ }
```

预期：`undoable` 是刚才的批次号；`pending` 为 0（MIDV-001 还在下载，不算）。

**⑤ 撤回**

```powershell
& $TOOL --settings $S undo | ForEach-Object { $_ }
```

预期：`problems` 是空数组。片库里 `ABF-017-C`、`OFJE-252`、`ABP-123` 消失，`SSIS-001` 恢复成原来那份（里面只有 `SSIS-001.mp4`、`movie.nfo`、`poster.jpg`）；`临时\` 里的文件回到原来的名字和位置。
再撤回一次应该报错 `没有可以撤回的批次`，退出码 1。

**⑥ 再导入一次留着**（第 5 节界面测试和 4.5 备份要用）

```powershell
& $TOOL --settings $S import | ForEach-Object { $_ }
```

### 4.4 片库体检（F3，测试目录）

```powershell
& $TOOL --settings $S health
```

预期 `findings` 按 `category`：

| 类 | 应该有的 |
|---|---|
| junk | `ABP-100/Thumbs.db`、`ABP-100/ABP-100.torrent`、`ABP-100/._ABP-100.mp4` |
| orphan | `OLD-001`（整个文件夹） |
| conflict | `dsvr-1795/dsvr-1795 S01E01_ADMIN_…_Conflict.nfo` |
| promo | `PRED-792/hhd800.com@PRED-792.mp4`（备注「应为 PRED-792.mp4」） |
| small_video | `ABC-123/ABC-123.mp4` |
| unknown | `ABC-123/readme`（没有扩展名） |

`categories` 里 junk、orphan 的 `default` 是 true，conflict 是 false，后面几类 `movable` 是 false。

移走 junk 和 orphan（把对应的 `id` 用逗号连起来）：

```powershell
$r = (& $TOOL --settings $S health | Select-Object -Last 1 | ConvertFrom-Json)
$ids = ($r.findings | Where-Object { $_.category -in 'junk','orphan' } | ForEach-Object { $_.id }) -join ','
& $TOOL --settings $S clean --ids $ids
```

预期：`moved` 4 项、`problems` 为空；`Z:\_embyjav_test\视频\OLD-001` 不见了，出现在 `Z:\_embyjav_test\_localemby_backup\cleanup\<批次>\files\OLD-001\`；**所有视频都还在原处**。
再 `health` 一次：junk、orphan 没了，`undoable` 是这次的批次号。

再试把**所有** id 都传进去（包括视频）：

```powershell
$r = (& $TOOL --settings $S health | Select-Object -Last 1 | ConvertFrom-Json)
& $TOOL --settings $S clean --ids (($r.findings | ForEach-Object { $_.id }) -join ',')
```

预期：只移走 conflict 那个 `.nfo`；`PRED-792`、`ABC-123` 的视频**一个都不动**（这是硬性要求，视频动了就是严重问题）。

撤回最近一次清理：

```powershell
& $TOOL --settings $S clean-undo
```

预期：`problems` 为空，冲突 `.nfo` 回来了（上一批移走的 junk / orphan 不会回来，撤回只撤最近一次）。

### 4.5 备份（F4，测试目录）

```powershell
& $TOOL --settings $S backups
```

预期：`root` 是 `Z:\_embyjav_test\_localemby_backup`；`batches` 里有 `import` 的批次（撤回过的那批 `undone: true`，第二次导入的那批 `undoable: true`、`videos: 1`，是被替换下来的旧 SSIS-001）和 `cleanup` 的两批。

删一批**已撤回**的导入备份（`kind` 和 `name` 从上面的输出里取）：

```powershell
& $TOOL --settings $S backup-delete import <撤回过的那批的name>
```

预期：返回的列表里那批没了，对应文件夹被删掉。
不认识的名字要拒绝：

```powershell
& $TOOL --settings $S backup-delete import ..
```

预期：`{"error": "批次名不对：.."}`，退出码 1，什么都没删。

### 4.6 检查新片（F6）

来源是 r18.dev（作品列表）+ jav321（用库里的一部片的番号认出演员编号），走设置里的代理。

```powershell
'{"actors":[{"name":"紗倉まな","source_id":"","since":"2026-09-01","codes":["START-658"]},{"name":"葵つかさ","source_id":"","since":"2026-06-01","codes":["SSIS-001"]},{"name":"不存在的人","source_id":"","since":"","codes":["SSIS-001"]}]}' | Out-File -Encoding utf8 $env:TEMP\rel.json
& $TOOL --settings $S releases --request $env:TEMP\rel.json
```

预期（2026-10-28 在 Mac 上实测的结果，晚上可能多出新片）：
- 每位演员打印一行进度，最后一行 `source` 是 `r18.dev + jav321`。
- 紗倉まな：`source_id` 是 `1012844`；`releases` 里有 `START-658`（日期 `2026-10-27`，标题**不带**「【数量限定】」）、`START-639`、`START-623`；`SODS-089` 和几个 `SODLV-00x`（活动券）的 `compilation` 是 `true`。
- 葵つかさ：`source_id` 是 `1006229`，有 `SSIS-145`。
- 不存在的人：`error` 是「在 jav321 上没认出这位演员…（jav321 上那几部片的演员：葵つかさ、乙白さやか）」，不影响前两位。
- 用时十秒左右。全部报「检查失败」多半是代理不通，检查 `settings_cli.json` 里的代理。

### 4.7 真实片库体检（F3，只读）

用客户端的设置文件（程序数据目录里的 `import_settings.json`，第 5.2 节在界面里保存设置后才会有）；或者临时写一份只填真实路径的：

```powershell
'{"incoming":"Z:\\临时","library":"Z:\\视频"}' | Out-File -Encoding utf8 $env:TEMP\real.json
Measure-Command { & $TOOL --settings $env:TEMP\real.json health | Select-Object -Last 1 | Out-File -Encoding utf8 $env:TEMP\real_health.json }
```

**只运行 `health`，不要运行 `clean`。**
预期：几秒到一两分钟出结果。记下用时、`folders` / `files` 数（摸底时是 1985 个文件夹）、每一类的数量（摸底时有 3 个 `.torrent`、48 个 `.db`、若干 `_Conflict.nfo`、3 个带转载站前缀的文件），以及每类前几条路径，写进第 8 节，留给用户决定要不要清理。

---

## 5. 第二部分：界面测试

能操作桌面就自己做；不能的话请用户照着点，问清楚看到了什么再记录。每一步的「预期」就是判定标准。
**测试前先记下用户原来的「导入与刮削」设置**（下载文件夹、片库文件夹、代理等），5.2 要临时改成测试目录，测完要改回去。

### 5.1 启动、侧栏（F1、F8）

- 打开 EmbyJav（开始菜单或桌面图标）。第一次要登录：地址用 `.env` 里的 `EMBY_URL`，账号密码**请用户自己输入**（不要由你代填密码）。
- 预期：能读完片库进入首页；窗口宽时左侧导航**展开显示**「EMBYJAV」、媒体库名「视频」和每一项的文字（首页、片库、演员…）；点左上角箭头能收起成只有图标，再点能展开。
- 不是在远程桌面里运行（远程桌面下会白屏，那是已知的远程桌面问题）。

### 5.2 导入页（F2）—— 用测试目录

1. 设置 →「导入与刮削」：下载文件夹改成 `Z:\_embyjav_test\临时`，片库文件夹改成 `Z:\_embyjav_test\视频`，代理填 `$PROXY` 的值，保存。预期：提示「已保存。下载文件夹里有 N 部可导入」。
2. 先在测试目录里放回一些待导入的文件（4.3 ⑥ 已经都导入了）：

   ```powershell
   py -3 tools\make_test_sandbox.py Z:\_embyjav_test --reset
   py -3 tools\make_test_sandbox.py Z:\_embyjav_test --proxy $PROXY
   ```

   （这会清掉第 4 节留下的东西，所以 4.5 要在这之前做完。）
3. 侧栏「导入」：预期侧栏的「导入」有红点；页面分组显示「需要填番号」「可导入」「下载中」；SSIS-001 那项显示冲突、默认「替换」，可以切换成保留 / 跳过。
4. 给「需要填番号」那项填 `ABP-123`，预期移到「可导入」。
5. 点「导入 N 部」。**重点观察：整个过程中有没有黑色命令行窗口一闪而过**（有就是 F2 的问题，记下来）。预期：进度显示「正在导入：…」；完成后显示「这一批：导入 4 部」。
6. 点「撤回上一批」并确认。预期：恢复原样，无报错。
7. 再导入一次，留给 5.3、5.4。

### 5.3 片库体检页（F3）—— 片库还是测试目录

- 设置 →「片库体检」。预期：自动检查，按类显示；「下载残留和系统缓存」「没有视频的文件夹」默认勾上，「同步冲突文件」没勾，其余类只有提示图标（只列出）。条目不多的类直接展开。
- 点「移到备份（N 项，…）」并确认。预期：显示「移走 N 项」，重新检查后这几类消失，底部出现「撤回上次清理」。
- 点「撤回上次清理」。预期：「已撤回，东西都放回原处了」。

### 5.4 备份页（F4）

- 设置 →「备份」。预期：顶部显示位置 `Z:\_embyjav_test\_localemby_backup` 和总大小；分组「导入时替换下来的旧版本」「片库体检移走的杂项」。
- 对有视频的那批点「删除」：预期确认框里有「里面有 1 个视频…我知道删了就找不回来」的勾选框，**不勾时「删除」按钮是灰的**。点「取消」，不要删。
- 对一批没有视频的点「删除」并确认：预期提示「已删除，腾出 …」，列表里消失。

**测完把「导入与刮削」设置改回用户原来的文件夹**（一般是 `Z:\临时`、`Z:\视频`），保存。

### 5.5 演员头像（F5）—— 真实 Emby

- 设置 →「演员头像」。代理已经和导入共用，应该自动填好。
- 点「检查」。预期：进度「检查头像 x / y」走完，接着下载 Gfriends 索引（约 6 MB），然后显示「演员 N 位：需要补 X 位，Gfriends 能找到 Y 位」和四种状态的人数，下面列出要补的演员。记下这些数字。
- 点「先补前 20 位试试」并确认。预期：完成后显示「补上 N 位」；程序自动重新读取片库。
- 去「演员」页找刚才列表最前面的几位（作品最多的），**头像应该出来了**。这一步验证真实 Emby 接受 base64 上传。
  - 头像正常：保留，不撤回（这正是用户要的效果）。记「通过」。
  - 头像没出来或是坏图：回到演员头像页点「撤回」，记下现象。
- **不要点「补全全部」**，留给用户看过效果后自己决定。

### 5.6 想要清单、订阅（F6）—— 真实 Emby

1. 打开任意一位演员页（比如作品最多的那位）。预期：名字下面有「订阅新片」和「库外作品」两个按钮。点「订阅新片」。预期：变成「已订阅」，提示「已订阅…」。
2. 侧栏「想要」。预期：「订阅 1 位演员」；点开能看到这位演员和「2026-08-29 以后的新片」（订阅日往前 60 天）。
3. 点「手动添加」，输入 `TEST-001`，确认。预期：「想要」分组里出现 `TEST-001`，标「手动」。点番号能复制（提示「已复制 TEST-001」）。
4. 再手动添加一个**片库里已有**的番号（任选首页上一部的番号）。预期：提示「…片库里已经有了」，不加进去。
5. 点「检查新片」。预期：进度显示「正在检查：<演员名>（1/1）」，完成后显示「查了 1 位演员，新加 N 部」。新加的片出现在「想要」分组里（有封面、番号、标题、日期，标「订阅」）；离开想要页再回来之前，侧栏「想要」**不亮**红点（刚检查完就算看过了）。
   - 订阅的演员如果是一本道、加勒比这类无码女优，会报「没认出」或查不到，这是已知限制（只覆盖 DMM 收录的片）。选一位 S1、MOODYZ、SOD 这类大厂的演员测。
   - 「订阅 1 位演员」里能看到上次检查的问题（如果有）。
6. 演员页点「库外作品」。预期：弹出对话框，列出这位演员库里没有的作品（封面、番号、日期，合集和活动券标「合集 / 特典」）；点某一部的「加入想要」，变成「已在想要」，想要页里出现它（标「手动」）。
7. 自动检查和红点：Windows 版打开时，如果距上次检查超过 12 小时，会自动查一次，查到新片侧栏「想要」亮红点（打开想要页就清掉）。今晚刚手动查过，重开软件不会触发，所以不用专门测；明天再打开时看一眼有没有红点就行。
8. **验证存进了 Emby**（别的设备能看到）：

   ```powershell
   py -3 tools\check_emby_features.py
   ```

   预期「Emby 里的想要清单」显示 `N 部，订阅 1 位：<演员名>`（N = 手动加的 + 检查新片加的 + 库外作品加的）。有条件的话请用户在手机或 Mac 的客户端打开「想要」，应该看到同样的内容。
9. 清理：问用户想不想留着这次订阅和检查出来的新片（这本来就是用户要的功能）。不留的话：每部点「…」→「删除记录」，「订阅 1 位演员」→「取消订阅」；`TEST-001` 无论如何都删掉。再跑一次 `check_emby_features.py` 确认。

### 5.7 图片缓存（F7）

- 打开「演员」页，等头像都加载出来。然后**拖动窗口改变宽度**几次。预期：头像不再一个个重新变灰再加载（以前换窗口大小会重新下载）。
- 关掉程序重新打开，进「演员」页。预期：有头像的演员立即显示（从磁盘缓存读）；没头像或坏头像的显示名字首字，不会长时间卡着。
- 可选的客观检查：缓存目录里同一位演员的头像只有一个宽度。

  ```powershell
  $c = Get-ChildItem -Recurse -Directory "$env:LOCALAPPDATA","$env:APPDATA" -Filter emby_images -ErrorAction SilentlyContinue | Select-Object -First 1
  Get-ChildItem $c.FullName | Group-Object { ($_.Name -split '_')[-1] } | Select-Object Count, Name
  ```

  预期：演员头像都是 `w240`，海报 `w360`；不应再出现 `w239`、`w132` 这类按窗口算出来的宽度（新装的程序缓存是空的，所以应该一个都没有）。

### 5.8 回归（原有功能没坏）

- 首页、片库筛选、搜索一个番号、打开详情页。
- 播放一部普通片几十秒，退出。预期：能播放，回到详情页显示进度；在 Emby 网页或 Infuse 里能看到这次的进度。

---

## 6. 收尾

1. 确认「导入与刮削」设置已经改回用户原来的文件夹（5.4 末尾）。
2. 删掉测试目录：

   ```powershell
   py -3 tools\make_test_sandbox.py Z:\_embyjav_test --reset
   ```

3. 确认想要清单里的测试数据已清理（5.6 第 9 步）。
4. 本机临时文件可删：`$env:TEMP\rel.json`、`$env:TEMP\real.json`、`$env:TEMP\real_health.json`（真实片库体检的结果先摘要进第 8 节）、`$env:TEMP\embyjav_test_work`。
5. 填好第 8 节，**问用户同意后**：

   ```powershell
   git add docs/Windows夜间测试.md
   git commit -m "Windows 夜间测试结果"
   git push origin dev
   ```

---

## 7. 已知未完成（不算失败）

- **检查新片只覆盖 DMM 收录的片**：来源是 r18.dev + jav321，一本道、加勒比、FC2 这类订阅不到（`docs/client/wants.md`「新片来源」）。
- 不抓磁力链接：订阅只提醒番号，下载还是用户自己来。
- Quest 上的测试另见 [Quest测试流程.md](Quest测试流程.md) 第 13 节，不在今晚范围内。

---

## 8. 测试结果（在这里填写）

测试日期：2026-10-28 晚
测试者：AI（Claude Opus 5.5）＋ 用户
安装包：**没用安装包**（本机没装 `gh`、Chrome 扩展连不上，下不了私有仓库的 Release；用户定为本机从源码编译）。
客户端：`dev` 的 `422629f` 用本机 Flutter 3.47.8 `flutter build windows --release`；导入工具：同一提交用 PyInstaller 按 `backend/embyjav-tool.spec` 本机打包（Python 3.13，CI 是 3.12），放到 `Release\tools\embyjav-tool\`，和安装版的目录结构一样。
代理端口：`127.0.0.1:7897`

| 步骤 | 结果 | 说明（失败时贴关键报错） |
|---|---|---|
| 3.4 安装包是今天的代码、能安装 | 跳过 | 见上；改为本机编译。编译时先报 `No target "localemby"`：改名后 `client\build\windows` 里旧的 CMake 缓存，删掉该目录后编过 |
| 4.1 自检：登录 / 管理员 | 通过 | |
| 4.1 自检：想要清单存进 Emby | 通过 | 想要清单原来是空的 |
| 4.1 自检：演员头像接口 | 通过 | |
| 4.2 搭测试目录 | 通过 | |
| 4.3① 预览 5 项、状态对 | 通过 | 5 项和目标名都和表里一致，`预告\SSIS-002.mp4` 没出现 |
| 4.3② 手动填番号 | 通过 | |
| 4.3③ 导入：4 部 done，文件、NFO、字幕对 | 通过 | 20 秒。文件、`tvshow.nfo`、SSIS-001 字幕、旧 SSIS-001 进备份都对。NFO 标题就是番号（`title_pattern` 默认 `{num}`，是设计如此）。JavDB / javbus / airav 403、mgstage / prestige 要日本 IP，资料靠其他站点仍齐全。**注意**：见「其他发现」1，PowerShell 里直接 `$x = & $TOOL import` 时工具在后台跑且什么都没做 |
| 4.3④ 状态 undoable | 通过 | |
| 4.3⑤ 撤回、再撤回报错 | 通过 | `problems` 空，片库、`临时\` 都恢复原样；再撤回 `没有可以撤回的批次`、退出码 1 |
| 4.4 体检分类对 | 通过 | 6 类和表里完全一致；`categories` 的 default / movable 也对 |
| 4.4 移走 junk / orphan | 通过 | `moved` 4 项（含隐藏的 `._ABP-100.mp4`），OLD-001 进了备份 |
| 4.4 传全部 id 时视频不动 | 通过 | 只移走冲突 `.nfo`；移动前后 8 个视频路径和大小完全一致 |
| 4.4 撤回清理 | 通过 | |
| 4.5 备份列表 | 通过 | 数量和标记都对。小问题：体检那批 `videos: 1`，是把 0 字节的 `._ABP-100.mp4` 算成了视频（见「其他发现」3） |
| 4.5 删除备份、拒绝不认识的名字 | 通过 | |
| 4.6 检查新片：认出编号、版本合并、活动券标出、认错人报错 | 通过 | 7 秒。紗倉まな `1012844`（START-658 2026-10-27 标题不带【数量限定】、START-639、START-623；SODS-089、SODLV-001～004 为合集），葵つかさ `1006229`（SSIS-145），不存在的人报错文字和预期一致。**文档里的命令在 Windows PowerShell 5.1 下失败**：`Out-File -Encoding utf8` 带 BOM，工具报 `Unexpected UTF-8 BOM`，改成不带 BOM 写入后通过（见「其他发现」2） |
| 4.7 真实片库体检（只读）：用时、各类数量 | 通过 | 16 秒，1985 个文件夹、11901 个文件。只跑了 `health`，没跑 `clean`。摘要见下 |
界面部分由用户操作，结果按用户口述记录（用户：「其他功能都正常，导入有点问题」）；具体数字没记下来。

| 步骤 | 结果 | 说明（失败时贴关键报错） |
|---|---|---|
| 5.1 登录、侧栏展开有文字 | 通过 | 因为「其他发现」5（数据目录变了），需要重新登录 |
| 5.2 导入页：红点、分组、冲突、填番号 | 通过 | 用户反馈正常 |
| 5.2 导入时**没有闪黑窗口** | 通过 | 用户没反馈闪窗 |
| 5.2 导入、撤回 | **失败** | 刮削报所有站点都找不到。原因：界面里存的代理是 `https://127.0.0.1:7897`（代理软件是 HTTP 代理，应为 `http://`）。用同样的设置在测试目录复现：`10 个站点都没找到这部片，文件留在待导入`，5 秒，stderr 一行日志都没有。命令行用 `http://` 时 4 部都成功。见「用户反馈」1 和「其他发现」7 |
| 5.3 片库体检页 | 通过 | 用户反馈正常 |
| 5.4 备份页：有视频要多勾一下 | 通过 | 用户反馈正常 |
| 5.5 头像检查的数字 | 通过 | 数字没记下。补头像能用 `https://` 代理（Gfriends 索引 19:57 下载成功），说明客户端的 `proxyRule` 只取主机和端口，而 Python 的 requests 会按 `https://` 去连代理 |
| 5.5 试补 20 位后演员页头像出来了 | 通过 | 19:58 补过一批（`avatar_backup\batch-1793188658966.json`），用户反馈正常，没撤回 |
| 5.6 订阅、手动添加、片库已有的拒绝 | 通过 | |
| 5.6 检查新片（界面）、库外作品加入想要 | 通过（有问题） | 能用；库外作品里有 `88SSIS-063` 和 `SSIS-063` 这类重复，见「用户反馈」3。用户还要求能点开网页 |
| 5.6 存进 Emby（自检脚本读到） | 通过 | `7 部，订阅 2 位：楪カレン、葵つかさ` |
| 5.6 清理测试数据 | 通过 | `TEST-001` 已不在清单里；订阅和检查出来的 7 部是用户要留的 |
| 5.7 换窗口大小头像不重下、重开秒出 | 通过 | 用户反馈正常 |
| 5.8 回归：浏览、播放、进度 | 通过 | 用户反馈正常 |

**真实片库体检摘要**（4.7）：

```
junk 57：Thumbs.db 48、.DS_Store 6（含片库根目录一个）、.torrent 3
    IPX-580-4K/E91D…6903.torrent、MIAB-146-C/39E4…E9C5.torrent、SDHS-062/9277…282B.torrent
    abf-246/Thumbs.db、ABW-305-C/Thumbs.db、CAWD-582-C/.DS_Store …
orphan 0
conflict 2：dsvr-1795/dsvr-1795 S01E01_ADMIN_Oct-19-235354-2025_Conflict.nfo、…S01E02…（同一时间）
promo 6（3 部，视频 + 字幕各一）：MIDA-278、PRED-792、PRED-795 的 hhd800.com@ 前缀
unrecognized 1：CAWD-415C-C/CAWD-415C-C.mp4
small_video 0、unknown 0、conflict_video 0
```

**其他发现**：

1. **导入工具是无控制台程序，在 PowerShell 里直接 `$x = & $TOOL ...` 时不会等它结束**：立即返回、没有任何输出；那次 `import` 在后台跑完后文件一个没动、也没留下批次（输出句柄无效，猜测是写 stdout 出错后退出，未确认）。客户端用管道启动不受影响；命令行测试要接管道（`& $TOOL ... | Select-Object …`）或用 `Start-Process -Wait -RedirectStandardOutput`。第 4 节的命令大多带管道，但 4.3③ 的 `& $TOOL --settings $S import` 不带，建议文档里统一加 `| ForEach-Object { $_ }`。
2. **工具读 JSON 不认 BOM**：Windows PowerShell 5.1 的 `Out-File -Encoding utf8` 会写 BOM，4.6 的 `rel.json`、4.7 的 `real.json` 都会读失败。建议工具读设置和请求文件时用 `utf-8-sig`（客户端自己写的文件不带 BOM，不受影响）。
3. **0 字节的 `._xxx.mp4`（Mac 附属文件）在备份统计里算成了视频**：体检移走它的那批显示 `videos: 1`，界面删除这批时会要求多勾「里面有 1 个视频」。体检分类本身是对的（归在 junk）。
4. **工具的 stderr 是系统编码（GBK）**：`cli.py` 只把 stdout 改成了 UTF-8。客户端出错时取 stderr 最后一行显示，如果按 UTF-8 解码中文会乱码（客户端怎么解码未确认）。
5. **改名后程序数据目录变了**：dev 上 `Runner.rc` 的 `ProductName` 从 `localemby` 改成 `EmbyJav`，Windows 上 path_provider 的目录随之从 `%APPDATA%\com.localemby\localemby\` 变成 `…\com.localemby\EmbyJav\`。已装旧版的设备升级后，登录信息、导入设置读不到（本机旧目录里有今天 19:35 存的设置）。**已确认**：新编译的 `EmbyJav.exe` 启动后新建了空的 `com.localemby\EmbyJav\`，要重新登录。建议发布前要么把 `ProductName` 留成 `localemby`，要么启动时把旧目录的文件搬过来。
6. 撤回导入后，手动填的番号不保留（random_video 又变回「认不出」），第二次导入是 3 部。合理，记一笔。
7. **代理连不上时刮削报错不对**：代理写错（如 `https://`）时，每个站点都是连接失败，但结果写成「10 个站点都没找到这部片」，日志里也没有连接错误。用户会以为番号不对。建议区分「连不上」和「没找到」：所有站点都连不上时报「代理连不上：…」。

**用户反馈（2026-10-28 晚，明天修改）**：

1. **所有填地址的地方都不要求用户输入 `http://`**：服务器地址（登录页的 IP）、代理地址等。
   - 现状：代理要填完整的 `http://127.0.0.1:7897`，填成 `https://` 就会导致刮削全部失败（上面 5.2）。
   - 建议：输入框里只填 `127.0.0.1:7897` 或 `192.168.x.x:8096`。保存时没写协议就补上：代理补 `http://`，服务器默认补 `http://`。
   - 代理写了 `https://` 的，统一改成 `http://`：常见的本地代理软件（Clash 等）都是 HTTP 代理。
   - 不只是界面：Python 端 `settings_from_json` 读代理时也照这个规则改一次，旧的设置文件也能用。
2. **刮削站点的地址要能在设置里改**：站点换域名后不用等发新版。
   - 建议：设置 →「导入与刮削」加「站点地址」，列出每个站点的默认地址，可以改、可以恢复默认。存进 `import_settings.json`，传给 `backend/javsp/config.py` 的 `configure()`。
   - JavSP 原本的设置里每个站点有地址项（如 javdb），注意 `configure()` 必须在第一次 `Cfg()` 之前调（高风险区域表）。
   - 顺带：本机测试时 JavDB、javbus、airav 返回 403 或空页面，mgstage、prestige 要日本 IP，这几个站点是否换地址、是否默认关掉，可以一起看。
3. **想要清单**：
   - (a) **点一部片能打开网页**：每部片都有 `url`（r18.dev 的详情页），可以加「打开网页」，或者点卡片直接打开。也可以考虑同时给 JavDB / JavBus 的搜索链接。
   - (b) **库外作品里 `88SSIS-063` 和 `SSIS-063` 这类重复**：已查明**是站点数据本来就这样，不是爬虫解析错了**。
     - r18.dev 对 DMM 通贩的蓝光、アウトレット版本，`dvd_id` 本身就是 `88SSIS-063`、`9OFJE-588`、`88SSNI-879`、`88PFES-005`（`content_id` 是 `88ssis063`、`9ofje588`）。葵つかさ的 500 部里就有这几条。
     - `backend/importer/releases.py` 的 `_r18` 先用 `dvd_id`，没有才用 `cid_to_code(content_id)`。而 `cid_to_code` 本来就能处理这种前缀：`88ssis063` → `SSIS-063`、`9ofje588` → `OFJE-588`，`300mium00800` 仍是 `300MIUM-800`。
     - 4.6 里葵つかさ的 `SSIS-145` 正是走的这条路（那条没有 `dvd_id`），所以没出问题。
     - **建议的改法**：不用刮削再判断，改成**优先用 `cid_to_code(content_id)`，推不出来才用 `dvd_id`**。这样同一部片的几个版本自然合成一个，`_merge_edition` 会取最早的日期和不带【】前缀的标题。
     - 加单测：`88ssis063` 和 `ssis00063` 合成一条 `SSIS-063`，`300mium00800` 不受影响。
     - jav321 那条退回路线已经用的是 `cid_to_code`，不用改。
4. **Emby 网页端搜索搜不到「视频」库的片**。（**2026-10-30 已解决**：原因是「视频」库开着「从全局搜索中排除」，用户在 Emby 里关掉了。）
   - 用户的判断：之前在 Emby 后台关掉了元数据存储方式（P1 ①「视频」库关闭 NFO 写回）以后，网页端搜索就失效了。
   - 2026-10-28 晚用接口只读查了一下（`/Users/{id}/Items?SearchTerm=`，Emby 4.9.5.0）：

     | 搜索词 | 结果 |
     |---|---|
     | 电影库 `1917` / `Strong` | 能搜到（`Strong` 能匹配原标题 `12 Strong`） |
     | `勇士` | 搜不到「12勇士」：中文部分匹配不行 |
     | `PRED-792`、`pred`、`MIDA`、`葵つかさ` | **都是 0 条** |
     | 同样用 `NameStartsWith=pred` | 71 条，`PRED-792` 也能查到：条目在，只是搜索查不到 |

   - 「视频」库的设置：`MetadataSavers: []`、`SaveLocalMetadata: false`（电影、剧集库是 `['Nfo']`、`true`）。
   - 还不确定：是不是关掉存储方式导致的、会不会是搜索索引没把这个库收进去、中文 / 带 `-` 的番号是否本来就搜不到，都还没验证。已记入 `docs/QA_PENDING.md`。
   - 可以试（会动 Emby 设置，要用户同意后做）：
     - 对「视频」库里一部片「刷新元数据」，再搜它。
     - 或者临时把存储方式打开，再搜。**打开 NFO 写回会改 NAS 上的 `.nfo`**，P1 ① 关掉它就是为了这个，要先想清楚。
     - 另外：客户端自己的搜索不受影响（本地筛选）。

**用户反馈（2026-10-29 凌晨 Quest 3 实测，明天修改）**：

Release 版（`flutter build apk --release --target-platform android-arm64`，本机调试签名）用 adb 装到 Quest 3 上，能打开到登录页。

5. **Quest 上显示成了手机样式（窄屏），应该是宽屏**。
   - 现状：Quest 上出现的是窄屏布局（底部标签栏），不是左侧侧栏。窄屏 / 宽屏按逻辑宽度 `navBreakpoint = 600` 分（`client/lib/ui/widgets.dart`）。
   - 原因未查：Quest 屏幕密度 200dpi（`adb shell wm density`），平面窗口的逻辑宽度可能不到 600。Quest 上整体字号还放大了 1.15 倍。
     明天先连上 Quest 用 `adb shell dumpsys activity top` 看 App 窗口的 `w…dp`，确认原因再改。
   - 可能的改法（待确认原因后选）：`AppPlatform.isQuest` 时固定用宽屏布局；或者调大 Quest 平面窗口的默认尺寸（`AndroidManifest.xml` 里 Quest 的窗口尺寸声明）。
     不能只改 `navBreakpoint`，那样手机横屏也会变。
   - 改完要过 `layout_test.dart`（`docs/client/structure.md`「多端」），Quest 窗口尺寸加进测试。
6. **普通（非 VR）片也要能交给 DeoVR、Skybox 播放，同时保留直接播放**。
   - 现状：只有 VR 片在 Quest 上出现「在 DeoVR 播放」「用 Skybox」（`client/lib/ui/work_detail_page.dart` 的 `_vrPlayButtons`），普通片只能在 App 里直接播。
   - 要的：Quest 上普通片的详情页三个都有：直接播放（继续 / 从头，保留续播和进度上报）、在 DeoVR 播放、用 Skybox 播放。
   - 怎么交给 DeoVR：沿用 `client/lib/player/vr_handoff.dart`（本机 JSON + `deovr://`），投影换成平面（DeoVR JSON 的 `screenType` 用平面、`stereoMode` 为 `off`），具体写法按 DeoVR 文档核对。
     Skybox 现在就是把直传地址用 `VIEW` 交出去，普通片应该能直接用，要实测它会不会按 VR 片去显示。
   - **待用户确认**：
     - 普通片交给 DeoVR / Skybox 后，要不要像 VR 片一样「跳转成功就标记已看」？那边播放没有进度回报，标了已看会让 Infuse 那边续播位置清零；不标的话在 App 里看不出看过。
     - 多段片交给 DeoVR：是像 VR 片一样传整个片单，还是只传当前那一段？
     - 只在 Quest 上出现，还是安卓手机上装了 DeoVR / Skybox 时也出现？
   - 改完要同步 `docs/client/playback.md`「Quest3 / VR」一节。

**2026-10-29 在 Mac 上的处理结果**（都过了单测，没在 Windows / Quest 上重测）：

| 条目 | 处理 |
|---|---|
| 其他发现 1（PowerShell 不等导入工具） | 文档的命令都接了管道；原因记进 `conventions/pitfalls.md`。没改程序（客户端用管道启动不受影响） |
| 其他发现 2（BOM） | 已改：`cli.py` 用 `utf-8-sig` 读设置和请求文件 |
| 其他发现 3（`._xxx.mp4` 算成视频） | 已改：`backups.py` 统计视频时跳过 `._` 开头的 |
| 其他发现 4（stderr 是 GBK） | 已改：`cli.py` 把 stderr 也设成 UTF-8；客户端解码改成容错的（客户端启动时本来就设了 `PYTHONIOENCODING=utf-8`，所以界面上没出过乱码） |
| 其他发现 5（改名后数据目录变了） | 已改：启动时把 `com.localemby\localemby` 里新目录没有的东西搬到 `…\EmbyJav`（`client/lib/data_dir_migration.dart`）。新目录里已有的不覆盖：这台电脑昨晚已经在新版里重新登录、重新设置过，以新的为准，旧目录里的登录信息和设置不会搬过来 |
| 其他发现 6 | 不用改 |
| 其他发现 7（代理连不上报成「都没找到」） | 已改：过半站点连不上时报「刮削网站大多连不上（7/10 个，代理连不上：…），请检查代理（现在是 …）」，stderr 里每个连不上的站点一行警告。用连不上的代理在 Mac 上实测过 |
| 用户反馈 1（不要求输入 `http://`） | 已改：登录页、导入与刮削、演员头像的输入框都不显示 / 不要求 `http://`；代理写成 `https://` 的自动改成 `http://`（客户端和 Python 两边都改，旧设置文件也能用） |
| 用户反馈 2（站点地址可改） | 已改：设置 → 导入与刮削 → 站点地址，12 个站点能改地址、能关掉、能恢复默认；jav321 的地址检查新片也用。JavDB、javbus、airav 403 和 mgstage、prestige 要日本 IP 的问题没改默认值（换个代理也许就好了），想关掉的在这里关 |
| 用户反馈 3a（打开网页） | 已改：想要清单、库外作品里点封面或标题打开详情页（r18.dev），「…」菜单里还有 JavDB、JavBus 搜索 |
| 用户反馈 3b（`88SSIS-063` 重复） | 已改：`dvd_id` 去掉数字前缀后和内部编号换算的一样，就用换算的（`88SSIS-063` → `SSIS-063`），`MKD-S123` 这类换算会错的照样信 `dvd_id` |
| 用户反馈 4（Emby 网页端搜索） | **没处理**：要连 Emby 试「刷新元数据」或改设置，等用户同意后在能连 Emby 的电脑上做。仍在 `QA_PENDING.md` |
| 用户反馈 5（Quest 手机样式） | 已改：Quest 上固定用侧栏布局，并在安卓清单里声明默认窗口 1024×640dp；窗口实际宽度没量到（Quest 没连着），待实测 |
| 用户反馈 6（普通片交给 DeoVR / Skybox） | 已改，用户定：只在 Quest 上、不标已看、多段片交给 DeoVR 传整个片单。待 Quest 实测。另外调研了 4XVR、Moon VR、Pigasus、NEX 3D、HereSphere，见 `docs/client/playback.md` |

---

## 9. 常见问题

| 现象 | 可能的原因 / 去哪查 |
|---|---|
| 导入工具报「还没设置下载文件夹」 | 设置文件里缺 `incoming` / `library`。命令行用的 `settings_cli.json` 是 4.2 生成的 |
| 刮削全都 `failed` | 代理没填或端口不对（报「刮削网站大多连不上…请检查代理」）；`settings_cli.json` 里 `scraper.proxy` 改对后重试。规则见 `docs/backend/import.md` |
| 命令行跑导入工具马上返回、没有输出 | 没接管道，见第 4.2 节末尾 |
| 报 `目标已存在` / 跨共享移动出错 | 下载文件夹和片库不在同一个共享。测试目录都在 `Z:\_embyjav_test` 下，不应出现 |
| 程序里「导入」页说找不到导入工具 | 安装目录里缺 `tools\embyjav-tool\`，安装包有问题，记下来 |
| 补头像时报 401 / 403 | 登录的不是管理员；4.1 自检会先发现 |
| 想要页报「读不到想要清单」 | 4.1 的 DisplayPreferences 那项应该也失败了；记下报错。规则见 `docs/client/wants.md` |
| 检查新片某位演员「没认出」 | 这位演员在库里的片在 jav321 上查不到，或者名字写法差太多（报错里会列出 jav321 上的演员名）；无码女优本来就查不到 |
| 检查新片全部「检查失败」 | 代理不通，或者 r18.dev 和 jav321 都打不开；用浏览器开 https://r18.dev 看看 |
| 黑色窗口一闪 | 导入工具打包成了带控制台的程序，记下在哪一步出现。相关代码 `backend/embyjav-tool.spec`（`console=False`）、`backend/cli.py` 开头 |
| 片库体检很慢 | 记下用时就行；扫描方式见 `docs/backend/health.md` |
