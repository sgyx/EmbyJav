# Quest 4XVR 测试（2026-10-29 晚）

> 写于 2026-10-29。用途：用户晚上在 **Windows 电脑 + Quest 3** 上让 AI 读取本文件，AI 能用命令做的自己做，头显里的部分由用户戴上看、AI 记录。
> 结果填进第 7 节，**经用户同意后**提交到 `dev` 分支。第二天在 Mac 上根据结果定 Quest 的播放方案。

---

## 0. 给 AI 的说明（请先读完这一节）

- **背景**：用户觉得 DeoVR 除了多段片单都不好用。调研（`docs/client/quest_players.md`）发现没有现成播放器能同时做到「被 EmbyJav 拉起、多段连播、把播放位置报回 Emby」。
  用户定：**先验证 4XVR，体验还不好再自己做 VR 播放**。今晚就是验证 4XVR。
- **分工**：adb、Python 脚本、编译安装都由你做；画面、操作手感只有用户戴上头显才知道，你给用户一条一条地说要点什么、看什么，把用户说的结果记下来。
  用户戴着头显时看不到电脑屏幕，**每次只给一两步**，说清楚在头显里点哪里。
- 用户偏好**中文**，说话直接、少用术语。给用户的命令一条一个代码块。
- 每做完一步，**马上把结果记进第 7 节**（通过 / 失败 / 跳过 + 一句说明）。不要等到最后凭记忆写。
- **安全规则（必须遵守）**：
  1. 不改 Emby 的服务器设置，不删 Emby 里的条目。4XVR 播放时会改观看进度和「已看」，这是测试本身要看的，可以。
  2. **不要把带 `api_key` 的地址、令牌、密码写进本文件或提交**。`_quest_test\commands.txt` 里的地址带令牌，只在本机用；记录结果时写「第 1 段地址」这样的说法。
  3. 不要卸载 Quest 上的任何 App，除非用户同意（卸载 EmbyJav 要重新登录；卸载 4XVR 会丢它的设置）。
  4. 不要在 4XVR 里买东西；遇到要付费才能用的功能，记下来、问用户。
- 背景资料：项目总览 [CLAUDE.md](../CLAUDE.md)；Quest 播放现状 [docs/client/playback.md](client/playback.md)「Quest3 / VR」；以前的 Quest 测试 [Quest测试流程.md](Quest测试流程.md)（adb 怎么装、Quest 怎么连，第 4 节）。

---

## 1. 这次要回答的问题

| # | 问题 | 为什么重要 |
|---|---|---|
| Q1 | 在 EmbyJav 里点「用 4XVR」，4XVR 能不能**直接开始播**（4XVR 没开着、开着两种情况） | 4XVR 官方教程要求「先打开 4XVR」，冷启动可能只打开不播 |
| Q2 | 带 `api_key` 的 Emby 地址能不能播；VR 投影**自动认得对不对** | Emby 地址里没有 `_180_LR` 这类标记 |
| Q3 | 8K 片流不流畅、拖动跟不跟手；**和 DeoVR 比体验怎么样** | 这是换播放器的根本原因 |
| Q4 | 4XVR **自己连 Emby** 时，看一半退出，**Emby 里有没有播放位置**；多段片能不能自动接下一段 | 能回报进度就满足「Emby 是唯一数据源」，可能不用自己做播放器 |
| Q5 | 顺带：Quest 上的宽屏布局、普通片交给 DeoVR / Skybox（`docs/QA_PENDING.md` 2026-10-29 的条目） | 昨天改的，还没在 Quest 上看过 |
| Q6 | 顺带：Emby 网页端为什么搜不到「视频」库的片（**只查不改**，第 5.5 节，不用头显） | 昨晚测试的「用户反馈 4」，要连 Emby 才能查 |

---

## 2. 环境

| 项目 | 情况 |
|---|---|
| 电脑 | 用户的 Windows 电脑，仓库是以前做 Windows / Quest 测试用的那个文件夹；昨晚在这台电脑上编过安卓包、用 adb 装到了 Quest |
| Quest | Quest 3，开着开发者模式，USB 连电脑。上面有 EmbyJav（昨晚装的）、DeoVR；Skybox、4XVR 装没装看第 3.4 节 |
| Emby | 地址、账号在仓库根目录的 `.env`（或 `.env.txt`），**不要打印出来** |
| 代理 | Windows 上开着代理软件（端口一般是 7897，看法见 `docs/Windows夜间测试.md` 第 2 节）。**Emby 不走代理**；编安卓包时 Gradle 要走代理 |

---

## 3. 准备

### 3.1 拉最新代码

```powershell
git fetch
git checkout dev
git pull
```

确认有这几个文件：`docs\Quest4XVR测试.md`（本文件）、`tools\emby_progress.py`、`tools\quest_test.py`、`client\lib\player\vr_handoff.dart`（里面有 `QuestPlayer.fourXvr`）。

### 3.2 编安卓包

在 `client` 文件夹里。Gradle 不读系统代理，要临时加 Java 代理参数（`docs/conventions/pitfalls.md`「Windows 上第一次编安卓包，卡在下载 Gradle」），端口换成实际的：

```powershell
$env:JAVA_TOOL_OPTIONS = "-Dhttp.proxyHost=127.0.0.1 -Dhttp.proxyPort=7897 -Dhttps.proxyHost=127.0.0.1 -Dhttps.proxyPort=7897 -Dhttp.nonProxyHosts=localhost|127.*|192.168.*"
```

```powershell
flutter build apk --release --target-platform android-arm64
```

`flutter` 用这台电脑以前编安卓包时用的那个（3.47.8）。编好的包在 `client\build\app\outputs\flutter-apk\app-release.apk`。

### 3.3 装到 Quest

```powershell
adb devices
```

要看到一台 `device`（不是 `unauthorized`；是的话请用户在头显里点「允许 USB 调试」）。

```powershell
adb install -r client\build\app\outputs\flutter-apk\app-release.apk
```

- 昨晚装的也是这台电脑编的（调试签名相同），`-r` 覆盖安装，登录信息还在。
- 报 `INSTALL_FAILED_UPDATE_INCOMPATIBLE`（签名不同）：**先问用户**，同意后 `adb uninstall com.localemby.localemby` 再装，装完要重新登录。

### 3.4 看播放器装没装

```powershell
adb shell pm list packages -3
```

在输出里找：`cn.vr4p.oculus4xvrplayerov`（4XVR）、`com.deovr.gearvr`（DeoVR）、`xyz.skybox.player.ovr`（Skybox）。
4XVR 没有：请用户在头显里打开 Meta 商店，搜「4XVR」安装（免费，有内购；不要买）。装好后再看一次，**包名和上面不一样就记下来**（App 里写死了这个包名，不一样的话「用 4XVR」会报没装）。

### 3.5 准备测试片

```powershell
py -3 tools\quest_test.py --code DSVR-047 --no-serve
```

DSVR-047 是多段 VR 片（180° 左右），以前的 Quest 测试也用它。会生成 `_quest_test\commands.txt`，里面「1b. 4XVR」是每一段交给 4XVR 的 adb 命令。

另外请用户在 EmbyJav 里挑这几部，记下番号（第 7 节要填）：

| 代号 | 要什么片 | 在哪找 |
|---|---|---|
| V1 | 单段 VR 片，越清晰越好（8K） | VR 专区 |
| V2 | DSVR-047（多段 VR） | 搜索 |
| V3 | 上下格式或 360° 的 VR 片（有的话） | VR 专区，标签带 `VR360` 或 `-TB` |
| F1 | 单段普通片 | 片库 |
| F2 | 多段普通片 | 片库筛选「多段」 |

---

## 4. 4XVR 的打开方式（AI 自己做）

看 4XVR 注册了哪些「打开方式」，判断 App 里「用 4XVR」的做法（VIEW + `video/mp4` + 包名）对不对：

```powershell
adb shell dumpsys package cn.vr4p.oculus4xvrplayerov > $env:TEMP\4xvr_pkg.txt
Select-String -Path $env:TEMP\4xvr_pkg.txt -Pattern "Action:|Scheme:|Type:|Category:" -Context 0,0 | Select-Object -First 60
```

```powershell
adb shell cmd package query-activities -a android.intent.action.VIEW -d "http://x/a.mp4" -t video/mp4
```

记下：有没有 `android.intent.action.VIEW`；`Type` 里有没有 `video/*` 或 `video/mp4`；`Scheme` 里有没有 `http`；第二条命令的结果里有没有 4XVR。
有自定义协议（`Scheme` 不是 http / https / file / content 的）也记下来，可能是更好的打开方式。

---

## 5. 头显里的测试（用户操作，AI 记录）

### 5.1 从 EmbyJav 交给 4XVR（Q1、Q2、Q3）

每部片测完都问用户这几点：开始播了没有、投影对不对（画面是不是正常的 3D 半球 / 平面）、清不清楚、卡不卡、拖动进度快不快、怎么回到 EmbyJav。

1. **冷启动**：先请用户把 4XVR 完全关掉（头显里在 4XVR 窗口上点关闭；或者你执行 `adb shell am force-stop cn.vr4p.oculus4xvrplayerov`）。
   EmbyJav → V1 详情页 → 点「用 4XVR」。
2. **热启动**：4XVR 开着、退回 EmbyJav，再点一次 V1 的「用 4XVR」。
3. 冷启动不能播、热启动能播：说明要先开着 4XVR，记下来。
4. V2（多段 VR）：点「用 4XVR」，App 只交第 1 段。看第 1 段播完会不会自己接下一段（大概率不会，记下就行）。
5. V3（上下 / 360°）：看投影认没认对；认错了，请用户在 4XVR 里找手动切换投影的地方，改了之后退出再开，看它记不记得。
6. F1（普通片）：点「用 4XVR」，看是不是平面大屏。
7. **和 DeoVR 比**：V1 在详情页点「在 DeoVR 播放」再看一遍，请用户说哪个好、好在哪（画质、操作、调节屏幕、菜单），这是最重要的一条主观结论。

App 里点了没反应或报错时，用 adb 直接交给 4XVR，排除是不是 App 的问题（命令在 `_quest_test\commands.txt` 的「1b」，第 1 段那条）：

```powershell
Get-Content _quest_test\commands.txt
```

复制「1b」下面第一条执行（**不要把这条命令贴进本文件**，里面有令牌）。

### 5.2 4XVR 自己连 Emby（Q4）

1. 请用户在 4XVR 里找添加媒体服务器的地方（可能叫「网络」「媒体服务器」「Emby」），添加 Emby：地址用 `.env` 里 `EMBY_URL` 的**内网地址**（请用户自己输，你只告诉他地址，不要说密码），账号密码请用户自己输。
   - 4XVR 官方教程写着 Emby「Vision Pro Only」，Quest 上找不到 Emby 选项就记「没有」，跳到 5.3。
   - 要付费才能用：记下来，问用户要不要买，不要替用户决定。
2. 在 4XVR 里找到「视频」库，看多段片（比如 DSVR-047）显示成什么样：一部剧集下面几集，还是一堆单独的文件，还是找不到。
3. **进度测试**：在 4XVR 里播 DSVR-047 第 1 段，播到 5 分钟左右，同时你在电脑上看 Emby 有没有收到：

   ```powershell
   py -3 tools\emby_progress.py --sessions --watch 10
   ```

   正在播放时应该出现一行客户端是 4XVR（名字可能不同）、`▶ DSVR-047 …`、位置在走。没有这一行，说明它**不向 Emby 报告播放**。看几轮后按 Ctrl+C。
4. 请用户在 5 分钟左右退出播放（不是暂停），然后：

   ```powershell
   py -3 tools\emby_progress.py --code DSVR-047
   ```

   第 1 段的「位置」应该是 0:05 左右。还是 0:00:00 或没变，说明**不回报进度**。
   （测试前先跑一次这条命令，把原来的位置记下来对比。）
5. 能回报进度的话，再请用户打开 Infuse（或 Emby 网页）看 DSVR-047 第 1 段是不是「从 5 分钟继续」。
6. 让第 1 段播到结尾（拖到最后 10 秒），看会不会自动接第 2 段。
7. 有时间的话：把 4XVR 里的服务器地址换成 Tailscale 地址（`100.` 开头）试一下能不能连。

### 5.3 顺带验证（Q5，昨天改的）

1. 宽屏布局：EmbyJav 打开后是不是**左侧导航栏**（不是手机那样的底部标签）。你记下窗口宽度：

   ```powershell
   adb shell dumpsys activity top | Select-String "mBounds|w[0-9]+dp"
   ```

   找 `com.localemby.localemby` 那一段里的 `w…dp h…dp`。
2. F1 详情页点「在 DeoVR 播放」：是不是平面大屏（不是半球 / 不是左右两个画面）。
3. F1 详情页点「用 Skybox」（装了的话）：是不是平面。
4. 2、3 之后在电脑上：

   ```powershell
   py -3 tools\emby_progress.py --code <F1 的番号>
   ```

   F1 **不应该**被标成已看（普通片交出去不标）。

### 5.4 可选：DeoVR 能不能被 App 跟踪进度

只是探个路，为「继续用 DeoVR、加上进度回报」这条备选做准备（`docs/client/quest_players.md`「DeoVR Remote Control API」）。
请用户在 DeoVR 设置里打开「Enable remote control」，播放任意一部，然后：

```powershell
adb shell "nc -z 127.0.0.1 23554 && echo 能连 || echo 连不上"
```

记下结果就行，不用深入。

### 5.5 Emby 网页端搜不到「视频」库的片（Q6，只查不改，AI 自己做）

不用头显，可以在用户戴头显测 4XVR 的间隙做。背景见 `docs/Windows夜间测试.md` 第 8 节「用户反馈」4、`docs/QA_PENDING.md`。

**只能读，不能改**（用户 2026-10-29 定）：不刷新元数据、不扫描媒体库、不改库设置、不开 NFO 写回。
打开 NFO 写回会改 NAS 上的 `.nfo`，P1 ① 关掉它就是为了这个（`docs/方案.md`）。

1. 跑排查脚本（只发 GET）：

   ```powershell
   py -3 tools\emby_search_check.py
   ```

   默认拿 PRED-792、DSVR-047 试。想多试几部：`--code ABF-017 --code MIDA-278`（各一个 `--code`）。
2. 输出没有令牌和 NAS 路径，**整段贴进第 7 节的「Emby 搜索排查输出」**。
3. 请用户在电脑浏览器里打开 Emby 网页端，搜索框里输 `PRED-792`，看有没有结果；再搜电影库里的一部片名对照。记下来。
4. 按输出初步判断（只写看到的，拿不准的写「不确定」，不要猜）：

   | 输出里看到 | 说明 |
   |---|---|
   | 所有搜法都是 0，只有「NameStartsWith（对照）」有数 | 条目在，但不在搜索索引里 |
   | 限定类型后能搜到、不限定搜不到（或反过来） | 和条目类型（Movie / Video）、库类型有关 |
   | `Search/Hints` 和 `Items SearchTerm` 结果不一样 | 网页端用的是哪个接口有关系 |
   | 1b 里除了 `MetadataSavers`、`SaveLocalMetadata` 还有别的不同 | 记下来，可能才是真正原因 |
   | 对照的电影库也搜不到 | 不是「视频」库的问题，是整个 Emby 的搜索 |

---

## 6. 收尾

1. 停掉还在跑的 `emby_progress.py --watch`（Ctrl+C）。
2. `quest_test.py` 登录后没退出（地址里的令牌要一直有效），请用户到 Emby 后台「设备」里删掉设备名 `survey`、应用名 `localemby-survey` 的那几台，令牌就失效了（`emby_progress.py` 用完自己退出，不留）。
3. 4XVR 里添加的 Emby 服务器：问用户要不要留着。
4. `_quest_test\` 文件夹可以删（不会被提交，但里面有令牌）。
5. 填好第 7 节，**问用户同意后**提交：

   ```powershell
   git add docs/Quest4XVR测试.md
   git commit -m "Quest 4XVR 测试结果"
   git push origin dev
   ```

---

## 7. 测试结果（在这里填写）

测试日期：
测试者：
EmbyJav 版本：dev 的提交号（`git log -1 --format=%h`）：
4XVR 版本（`adb shell dumpsys package cn.vr4p.oculus4xvrplayerov | Select-String versionName`）：
测试片：V1 =　　V2 = DSVR-047　　V3 =　　F1 =　　F2 =

| 步骤 | 结果 | 说明 |
|---|---|---|
| 3.3 安装（覆盖安装 / 卸载重装） | | |
| 3.4 4XVR 包名和 App 里写的一致 | | |
| 4 4XVR 的打开方式（VIEW / video / http / 自定义协议） | | |
| 5.1-1 冷启动：V1 能直接播 | | |
| 5.1-2 热启动：V1 能直接播 | | |
| 5.1 V1 投影认得对、清晰、流畅、拖动 | | |
| 5.1-4 V2 第 1 段；会不会接下一段 | | |
| 5.1-5 V3 投影；手动改了记不记得 | | |
| 5.1-6 F1 平面大屏 | | |
| 5.1 退出 4XVR 后怎么回到 EmbyJav | | |
| **5.1-7 4XVR 和 DeoVR 比（用户的原话）** | | |
| 5.2-1 4XVR 里能添加 Emby（要不要付费） | | |
| 5.2-2 多段片在 4XVR 里怎么显示 | | |
| **5.2-3 播放时 Emby 会话里有没有 4XVR** | | |
| **5.2-4 退出后 Emby 里的播放位置** | | 测试前：　　测试后： |
| 5.2-5 Infuse / 网页能接着看 | | |
| 5.2-6 播完自动接第 2 段 | | |
| 5.2-7 Tailscale 地址能连 | | |
| 5.3-1 侧栏布局；窗口 `w…dp h…dp` | | |
| 5.3-2 普通片交给 DeoVR 是平面 | | |
| 5.3-3 普通片交给 Skybox 是平面 | | |
| 5.3-4 普通片交出去后没被标已看 | | |
| 5.4 DeoVR 23554 本机能连（可选） | | |
| 5.5 Emby 网页端搜 `PRED-792` / 电影库片名 | | |
| 5.5 初步判断（只写看到的） | | |

**Emby 搜索排查输出**（`emby_search_check.py` 的整段输出）：

```
（贴在这里）
```

**其他发现**：

**用户的结论**（4XVR 要不要用、用在哪）：

---

## 8. 根据结果怎么定（供 Mac 端第二天参考）

| 结果 | 方向 |
|---|---|
| 5.2 能回报进度、多段能接着播，体验比 DeoVR 好 | Quest 上看片用 4XVR 自己连 Emby，EmbyJav 负责找片；研究能不能从 EmbyJav 直接跳到 4XVR 里的那一部 |
| 5.1 能直接播、体验好，但 5.2 不回报进度 | 单段片默认交给 4XVR；多段和续播还是缺，再看要不要给 DeoVR 接 Remote Control API，或自己做 |
| 5.1 冷启动不能播 | 看能不能先拉起 4XVR 再交地址（两步）；不行就只当备选 |
| 4XVR 体验也不好 | 自己做 VR 播放，从 `docs/client/quest_players.md`「推荐路线 ① 怎么接」的阶段 0 开始 |

Emby 搜索（第 5.5 节）：看排查结果再定要不要做会改东西的试验（对一部片刷新元数据后再搜、重建搜索索引等），这些要用户同意，今晚不做。

---

## 9. 常见问题

| 现象 | 可能的原因 / 去哪查 |
|---|---|
| `adb devices` 是 `unauthorized` | 头显里没点「允许 USB 调试」；拔插一次 USB 再看 |
| 编安卓包卡在 `Running Gradle task` | Gradle 没走代理，见第 3.2 节和 `docs/conventions/pitfalls.md` |
| 点「用 4XVR」提示「没有装 4XVR」 | 包名和 App 里写的不一样（第 3.4 节），记下实际包名 |
| 点了没反应 / 4XVR 打开了但不播 | 先试热启动（第 5.1-2 步）；再用 adb 命令直接交（第 5.1 末尾），区分是 App 还是 4XVR 的问题 |
| `emby_progress.py` 报「缺少配置」或登录失败 | `.env` 不在仓库根目录，或账号密码不对 |
| `emby_progress.py` 报「Emby 里找不到番号」 | 番号写错，或这部片 Emby 里没有 `num`（脚本也按名称找） |
| `emby_search_check.py` 报「找不到名为『视频』的媒体库」 | 媒体库名字不一样，输出里列出了实际的库名，记下来 |
| 4XVR 播 Emby 地址报错 | 记下报错原文；在电脑浏览器里打开同一个地址（`commands.txt` 里的）看能不能下载，区分是地址还是 4XVR 的问题 |
