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
& $TOOL --settings $S import
```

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
& $TOOL --settings $S status
```

预期：`undoable` 是刚才的批次号；`pending` 为 0（MIDV-001 还在下载，不算）。

**⑤ 撤回**

```powershell
& $TOOL --settings $S undo
```

预期：`problems` 是空数组。片库里 `ABF-017-C`、`OFJE-252`、`ABP-123` 消失，`SSIS-001` 恢复成原来那份（里面只有 `SSIS-001.mp4`、`movie.nfo`、`poster.jpg`）；`临时\` 里的文件回到原来的名字和位置。
再撤回一次应该报错 `没有可以撤回的批次`，退出码 1。

**⑥ 再导入一次留着**（第 5 节界面测试和 4.5 备份要用）

```powershell
& $TOOL --settings $S import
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

测试日期：
测试者：AI（模型名）＋ 用户
安装包：nightly 发布时间 / 提交号：
代理端口：

| 步骤 | 结果 | 说明（失败时贴关键报错） |
|---|---|---|
| 3.4 安装包是今天的代码、能安装 | | |
| 4.1 自检：登录 / 管理员 | | |
| 4.1 自检：想要清单存进 Emby | | |
| 4.1 自检：演员头像接口 | | |
| 4.2 搭测试目录 | | |
| 4.3① 预览 5 项、状态对 | | |
| 4.3② 手动填番号 | | |
| 4.3③ 导入：4 部 done，文件、NFO、字幕对 | | |
| 4.3④ 状态 undoable | | |
| 4.3⑤ 撤回、再撤回报错 | | |
| 4.4 体检分类对 | | |
| 4.4 移走 junk / orphan | | |
| 4.4 传全部 id 时视频不动 | | |
| 4.4 撤回清理 | | |
| 4.5 备份列表 | | |
| 4.5 删除备份、拒绝不认识的名字 | | |
| 4.6 检查新片：认出编号、版本合并、活动券标出、认错人报错 | | |
| 4.7 真实片库体检（只读）：用时、各类数量 | | |
| 5.1 登录、侧栏展开有文字 | | |
| 5.2 导入页：红点、分组、冲突、填番号 | | |
| 5.2 导入时**没有闪黑窗口** | | |
| 5.2 导入、撤回 | | |
| 5.3 片库体检页 | | |
| 5.4 备份页：有视频要多勾一下 | | |
| 5.5 头像检查的数字 | | |
| 5.5 试补 20 位后演员页头像出来了 | | |
| 5.6 订阅、手动添加、片库已有的拒绝 | | |
| 5.6 检查新片（界面）、库外作品加入想要 | | |
| 5.6 存进 Emby（自检脚本读到） | | |
| 5.6 清理测试数据 | | |
| 5.7 换窗口大小头像不重下、重开秒出 | | |
| 5.8 回归：浏览、播放、进度 | | |

**真实片库体检摘要**（4.7）：

```
（各类数量 + 每类前几条路径）
```

**其他发现**：

-

---

## 9. 常见问题

| 现象 | 可能的原因 / 去哪查 |
|---|---|
| 导入工具报「还没设置下载文件夹」 | 设置文件里缺 `incoming` / `library`。命令行用的 `settings_cli.json` 是 4.2 生成的 |
| 刮削全都 `failed` | 代理没填或端口不对；`settings_cli.json` 里 `scraper.proxy` 改对后重试。规则见 `docs/backend/import.md` |
| 报 `目标已存在` / 跨共享移动出错 | 下载文件夹和片库不在同一个共享。测试目录都在 `Z:\_embyjav_test` 下，不应出现 |
| 程序里「导入」页说找不到导入工具 | 安装目录里缺 `tools\embyjav-tool\`，安装包有问题，记下来 |
| 补头像时报 401 / 403 | 登录的不是管理员；4.1 自检会先发现 |
| 想要页报「读不到想要清单」 | 4.1 的 DisplayPreferences 那项应该也失败了；记下报错。规则见 `docs/client/wants.md` |
| 检查新片某位演员「没认出」 | 这位演员在库里的片在 jav321 上查不到，或者名字写法差太多（报错里会列出 jav321 上的演员名）；无码女优本来就查不到 |
| 检查新片全部「检查失败」 | 代理不通，或者 r18.dev 和 jav321 都打不开；用浏览器开 https://r18.dev 看看 |
| 黑色窗口一闪 | 导入工具打包成了带控制台的程序，记下在哪一步出现。相关代码 `backend/embyjav-tool.spec`（`console=False`）、`backend/cli.py` 开头 |
| 片库体检很慢 | 记下用时就行；扫描方式见 `docs/backend/health.md` |
