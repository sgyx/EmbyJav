# Quest 4XVR 测试，附自做试验播放器（2026-10-29 晚）

> 写于 2026-10-29。用途：用户晚上在 **Windows 电脑 + Quest 3** 上让 AI 读取本文件，AI 能用命令做的自己做，头显里的部分由用户戴上看、AI 记录。
> 结果填进第 7 节，**经用户同意后**提交到 `dev` 分支。第二天在 Mac 上根据结果定 Quest 的播放方案。

---

## 0. 给 AI 的说明（请先读完这一节）

- **背景**：用户觉得 DeoVR 除了多段片单都不好用。调研（`docs/client/quest_players.md`）发现没有现成播放器能同时做到「被 EmbyJav 拉起、多段连播、把播放位置报回 Emby」。
  用户定：**先验证 4XVR，体验还不好再自己做 VR 播放**。今晚就是验证 4XVR。
  用户又要求同时出一个**自己做的最小可用播放器**一起测（仓库的 `quest_player/`，「EmbyJav VR（试验）」，第 5.6 节），三个放在一起比。
  它是 2026-10-29 下午在 Mac 上写的，**只编译通过过，没在 Quest 上跑过**，第一次运行出问题是正常的，按第 5.6 节排查。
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
| Q8 | Quest 上用 EmbyJav **自己的播放页**直接播普通片：手柄好不好用（第 5.7 节） | 新播放页 2026-10-29 改版后没在 Quest 上试过；普通片的续播靠它 |
| Q9 | 昨晚（10-28）测试发现的问题，修好的那批在 Windows 上对不对（第 5.8 节，本机编，不用头显） | 修完只过了单测，没在 Windows 上跑过；本机编不花 GitHub Actions 额度 |
| Q7 | 自己做的试验播放器能不能播、8K 流不流畅、**进度能不能报回 Emby**、和 4XVR / DeoVR 比怎么样（第 5.6 节） | 决定要不要投入几周自己做（`docs/client/quest_players.md` 估计完整版 4–6 周） |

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

### 3.2b 编试验播放器（`quest_player/`）

这是独立的安卓工程（Kotlin + Meta Spatial SDK 0.14），不用 Flutter。第一次编要下载 Gradle 9.4.1 和 Spatial SDK（约 250 MB），走代理。
在仓库根目录：

1. 找 JDK 和安卓 SDK 的位置：

   ```powershell
   flutter doctor -v
   ```

   记下「Android SDK at …」和「Java binary at …」（Java 那个路径去掉结尾的 `\bin\java` 就是 JDK 目录）。
2. 设好环境变量（只对这个 PowerShell 窗口有效），路径换成上一步看到的，代理端口换成实际的：

   ```powershell
   $env:ANDROID_HOME = "C:\Users\<用户名>\AppData\Local\Android\sdk"
   $env:JAVA_HOME = "C:\Program Files\Android\Android Studio\jbr"
   $env:JAVA_TOOL_OPTIONS = "-Dhttp.proxyHost=127.0.0.1 -Dhttp.proxyPort=7897 -Dhttps.proxyHost=127.0.0.1 -Dhttps.proxyPort=7897 -Dhttp.nonProxyHosts=localhost|127.*|192.168.*"
   ```

3. 编：

   ```powershell
   cd quest_player
   .\gradlew.bat assembleRelease
   cd ..
   ```

   编好的包在 `quest_player\app\build\outputs\apk\release\app-release.apk`（约 80 MB，大部分是 Meta 的 SDK）。
   在 Mac 上 2026-10-29 编过（第一次约 4 分钟）。Windows 上编不过时把报错最后几十行记进第 7 节；能看懂的小问题（路径、版本）可以修，修了什么记下来。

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

再装试验播放器（新的 App，叫「EmbyJav VR」）：

```powershell
adb install -r quest_player\app\build\outputs\apk\release\app-release.apk
```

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

### 5.6 自己做的试验播放器 EmbyJav VR（Q7）

它能做的：180° / 360°（左右、上下）、平面大屏；播放 / 暂停、±10 秒、拖进度条；多段片自动接下一段、「下一段」按钮；
「换投影」（投影按标签猜，猜错了在这里换）、「摆正」（画面和控制面板回到正前方）、「退出」（回到 EmbyJav）。
进度按客户端的规则报回 Emby（开始、每 10 秒、暂停 / 继续、拖动、结束）。还没有：字幕、音量、调屏幕距离和大小、手势。

代码在 `quest_player/app/src/main/java/com/localemby/vrplayer/`（`PlayerActivity.kt` 播放和摆放，`EmbyReporter.kt` 上报，`ControlsPanel.kt` 控制面板，`PlayRequest.kt` 读 EmbyJav 交过来的参数）。

1. 开一个窗口看日志（出问题时最有用）：

   ```powershell
   adb logcat -c
   adb logcat -s EmbyJavVr EmbyReporter AndroidRuntime
   ```

   `EmbyReporter` 每次上报打一行（`/Sessions/Playing → 204（位置 … 秒）` 这样），没有令牌和地址。
2. 记下 V1 现在在 Emby 里的进度：

   ```powershell
   py -3 tools\emby_progress.py --code <V1 的番号>
   ```

3. EmbyJav → V1 详情页 → 点「EmbyJav VR（试验）」（在「用 Skybox」后面）。请用户说：
   - 有没有进入沉浸模式、画面出没出来、投影对不对（不对就点「换投影」，记下换到哪种才对）；
   - 正前方是不是画面中间（不是就点「摆正」）；控制面板在不在前下方、手柄射线能不能点；
   - 清晰度、流畅度、拖动速度，**和 4XVR、DeoVR 同一部片比**。
4. 播一两分钟、拖一次进度，点「退出」，看能不能回到 EmbyJav。然后：

   ```powershell
   py -3 tools\emby_progress.py --code <V1 的番号>
   ```

   位置应该是退出时的位置。播放中也可以开着 `py -3 tools\emby_progress.py --sessions --watch 10`，应该看到一行客户端「EmbyJav VR」在播。
5. 再点一次「EmbyJav VR（试验）」：应该从刚才退出的位置接着播（续播）。
6. V2（多段）：拖到第 1 段最后十几秒，看会不会自动接第 2 段；控制面板上「第 1 / N 段」会变。
7. V3（上下 / 360°）、F1（普通片，应该是平面大屏）各看一下投影。
8. 有 Infuse 的话，看 V1 在 Infuse 里是不是从同一个位置继续。

**出问题时**：
- 点了按钮提示「没有装 EmbyJav VR 试验播放器」：第 3.3 节的第二个包没装上。
- 进入后马上闪退、黑屏、画面不出来：看第 1 步的日志，把 `AndroidRuntime` 的报错（`FATAL EXCEPTION` 往下二三十行）记进第 7 节。
  能看出原因的小问题可以在 `quest_player` 里改了重编（第 3.2b 节）、重装再试，改了什么记下来；改不动就记下现象，明天在 Mac 上修。
- 画面出来但方向不对、在背后：先点「摆正」；还不对记下来（是不是转了 180°、上下颠倒）。
- 上报失败（日志里是 `失败：…`）：记下异常名。

### 5.7 Quest 上用 EmbyJav 自己的播放页（Q8）

新播放页的说明在 `docs/client/playback.md`「播放页」。这里只看 Quest 上手柄操作的几件事，十分钟以内。

1. F1 详情页点「播放」（或「继续播放」），**不是**交给别的播放器的那几个按钮。
2. 用手柄射线**点一下画面中间**：是暂停 / 继续，还是显示 / 隐藏控制栏？记下来。
   （代码里鼠标是「点一下暂停」，触屏是「点一下显示控制栏」；Quest 手柄被当成哪种不知道，`docs/QA_PENDING.md` 2026-10-29。）
3. **快速点两下**画面左边、右边：会不会快退 / 快进 10 秒（触屏的手势）。按住扳机不放：会不会 2 倍速。
4. 控制栏：拖进度条（松手才跳）、±10 秒、倍速面板、字幕面板（有字幕的片）、全屏按钮，各点一下，看好不好点、有没有点不到的。
5. 控制栏会不会自己隐藏（2.5 秒）、隐藏后怎么叫出来。
6. 播一两分钟后返回详情页：按钮应该变成「继续播放 x:xx」。电脑上：

   ```powershell
   py -3 tools\emby_progress.py --code <F1 的番号>
   ```

   位置应该和返回时差不多。
7. F2（多段普通片）：拖到第 1 段最后十几秒，应该出现「5 秒后播放第 2 段」，倒数完接着播。

### 5.8 Windows 上验证昨晚修好的问题（Q9，不用头显，AI 主做）

昨晚的问题和处理结果在 `docs/Windows夜间测试.md` 第 8 节末尾「2026-10-29 在 Mac 上的处理结果」。这里用本机编的程序逐条验证。
**安全规则和昨晚一样**（`docs/Windows夜间测试.md` 第 0 节）：导入、体检的移动只在测试目录 `Z:\_embyjav_test` 里做，不动真实片库。
可以放在用户摘下头显休息的时候做；界面上要点的几步请用户点。

**① 编程序**（和昨晚一样是本机编，不用安装包）

```powershell
cd client
flutter build windows --release
cd ..
```

报 `No target "localemby"` 时删掉 `client\build\windows` 再编（`docs/Windows夜间测试.md` 第 8 节 3.4 那行）。导入工具：

```powershell
py -3 -m venv backend\.venv
```

（`backend\.venv` 已经有就跳过上一条。）下载依赖要走代理，端口换成实际的：

```powershell
$env:HTTPS_PROXY = "http://127.0.0.1:7897"
backend\.venv\Scripts\pip install -r backend\requirements.txt pyinstaller
backend\.venv\Scripts\pyinstaller backend\embyjav-tool.spec --distpath $env:TEMP\embyjav_tool --workpath $env:TEMP\embyjav_tool_work --noconfirm
New-Item -ItemType Directory -Force client\build\windows\x64\runner\Release\tools | Out-Null
Copy-Item -Recurse -Force $env:TEMP\embyjav_tool\embyjav-tool client\build\windows\x64\runner\Release\tools\
Remove-Item Env:HTTPS_PROXY
```

后面用 `$APP = "client\build\windows\x64\runner\Release\EmbyJav.exe"`、`$TOOL = "client\build\windows\x64\runner\Release\tools\embyjav-tool\embyjav-tool.exe"`。

**② 数据目录搬家**（其他发现 5）：这台电脑新目录里已经有登录信息，只能验证「新目录没有的搬过来、已有的不覆盖」。**先关掉所有 EmbyJav 窗口**：

```powershell
"probe" | Out-File "$env:APPDATA\com.localemby\localemby\migrate_probe.txt"
```

（旧目录 `com.localemby\localemby` 不存在的话，这一项记「跳过：没有旧目录」。）然后启动 `& $APP`，预期：不用重新登录；

```powershell
Test-Path "$env:APPDATA\com.localemby\EmbyJav\migrate_probe.txt"
Test-Path "$env:APPDATA\com.localemby\localemby\migrate_probe.txt"
```

第一条 True、第二条 False。最后删掉 `…\EmbyJav\migrate_probe.txt`。

**③ 准备测试目录**，并**先记下用户原来的「导入与刮削」设置**（下载文件夹、片库文件夹、代理），测完改回去：

```powershell
py -3 tools\make_test_sandbox.py Z:\_embyjav_test --reset
py -3 tools\make_test_sandbox.py Z:\_embyjav_test --proxy http://127.0.0.1:7897
```

**④ 界面上逐条看**（用户点，AI 记）：

| # | 对应昨晚 | 操作 | 预期 |
|---|---|---|---|
| W1 | 用户反馈 1 | 设置 →「导入与刮削」：下载文件夹 `Z:\_embyjav_test\临时`、片库 `Z:\_embyjav_test\视频`，代理**故意填 `https://127.0.0.1:7897`**，保存 | 输入框变成 `127.0.0.1:7897`；提示「已保存。下载文件夹里有 N 部可导入」 |
| W2 | 5.2 失败那条 | 侧栏「导入」，只勾一部（比如 ABF-017）导入 | 刮削成功、导入 1 部（昨晚这里是「10 个站点都没找到」） |
| W3 | 其他发现 7 | 代理改成 `127.0.0.1:1`（不存在的端口）保存，再导入一部 | 失败，提示「刮削网站大多连不上（…），请检查代理（现在是 http://127.0.0.1:1）」；文件还在 `临时\` |
| W4 | 用户反馈 2 | 同一页往下「站点地址」 | 列出 JavDB、JavBus 等 12 个站点，输入框里灰字是默认地址；关掉一个、改一个地址，保存，退出再进还在；点「恢复默认」能恢复 |
| W5 | 用户反馈 3a | 侧栏「想要」，点一部的封面；再点「…」→「在 JavDB 搜索」 | 默认浏览器打开 r18.dev 详情页 / JavDB 搜索页；**没有黑窗口一闪** |
| W6 | 用户反馈 3b | 打开葵つかさ（或别的大厂演员）的演员页 →「库外作品」 | 没有 `88SSIS-063` 和 `SSIS-063` 这种重复 |
| W7 | 其他发现 3 | 设置 →「片库体检」移到备份（会移走 `._ABP-100.mp4`）；再到「备份」删这一批 | 删除确认框里**没有**「里面有 1 个视频」的勾选框 |
| W8 | 用户反馈 1 | 设置 →「更换地址」进登录页（不用真的换，看完返回） | 地址框里没有 `http://`，提示「不用写 http://」 |

W2 之后把代理改回正确的再做 W3 以外的项。**测完把「导入与刮削」改回用户原来的设置**（代理现在填 `127.0.0.1:7897` 这种不带 `http://` 的就行），再：

```powershell
py -3 tools\make_test_sandbox.py Z:\_embyjav_test --reset
```

**⑤ 命令行的两条**（AI 自己做）：

带 BOM 的请求文件（其他发现 2）：

```powershell
'{"actors":[{"name":"紗倉まな","source_id":"","since":"2026-09-01","codes":["START-658"]}]}' | Out-File -Encoding utf8 $env:TEMP\rel.json
& $TOOL --settings "$env:APPDATA\com.localemby\EmbyJav\import_settings.json" releases --request $env:TEMP\rel.json | ForEach-Object { $_ }
```

预期：不再报 `Unexpected UTF-8 BOM`，最后一行有紗倉まな的 `releases`。

站点列表（设置页 W4 用的）：

```powershell
& $TOOL --settings "$env:APPDATA\com.localemby\EmbyJav\import_settings.json" sites | ForEach-Object { $_ }
```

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
3. 4XVR 里添加的 Emby 服务器：问用户要不要留着。试验播放器留在 Quest 上没关系。
4. `_quest_test\` 文件夹可以删（不会被提交，但里面有令牌）。
5. 填好第 7 节，**问用户同意后**提交：

   ```powershell
   git add docs/Quest4XVR测试.md
   git commit -m "Quest 4XVR 测试结果"
   git push origin dev
   ```

---

## 7. 测试结果（在这里填写）

测试日期：2026-10-29（Quest 暂时连不上，先做不用头显的部分：3.2、3.2b、5.5、5.8）
测试者：用户 + AI（Windows）
EmbyJav 版本：dev 的提交号（`git log -1 --format=%h`）：df2f65a（不用头显的部分）；头显部分 b34acfa（含播放页滑动手势、片库页顶部收起）
4XVR 版本（`adb shell dumpsys package cn.vr4p.oculus4xvrplayerov | Select-String versionName`）：2.0.30
测试片：V1 = SIVR-003　　V2 = DSVR-047　　V3 = SIVR-004　　F1 = ABF-009　　F2 = OFJE-176

（AI 按 Emby 里的分辨率挑的，用户同意。「视频」库的 215 部 VR 全是剧集（Series），连只有一段的也是，没有单段影片（Movie）；8K（8192×4096）的都是两段，所以 V1 用一段里最清楚的 SIVR-003（4320×2160），8K 看 V2。V3 的 SIVR-004 是 2160×2160 正方形，猜是上下格式，标签只有「VR」，App 按标签会当成左右 180°。F1 1920×1080、148 分钟、没看过；F2 两段、没看过。）

| 步骤 | 结果 | 说明 |
|---|---|---|
| 3.3 安装（覆盖安装 / 卸载重装） | 通过 | Quest 3（厂商 Oculus），序列号略。EmbyJav 发布包 b34acfa 本机重编（58.4 MB）`-r` 覆盖安装成功；试验播放器 `com.localemby.vrplayer` 安装成功。adb 不在 PATH，用 `D:\Android\Sdk\platform-tools\adb.exe` |
| 3.4 4XVR 包名和 App 里写的一致 | 通过 | `cn.vr4p.oculus4xvrplayerov` 一致；DeoVR `com.deovr.gearvr`、Skybox `xyz.skybox.player.ovr` 都装了。另外装着 Moon Player（`com.rockvr.moonplayer`）、Virtual Desktop |
| 4 4XVR 的打开方式（VIEW / video / http / 自定义协议） | 支持 | `V4FileLoadActivity` 接 VIEW（DEFAULT + BROWSABLE），Scheme 有 http / https / file / content / smb / ftp 等，Type 有 `video` 和一长串 application/*；也接 SEND。`query-activities` VIEW + `http://…mp4` + `video/mp4` 能匹配到 4XVR（还有 Moon Player、Skybox）。App 现在的做法（VIEW + video/mp4 + 包名）对得上。自定义协议只有 `oauth-4xvr` / `oauth-swift`（登录回调，不是播放用的），另有 vlc / rtsp / rtmp 等流协议 |
| 5.1-1 冷启动：V1 能直接播 | 通过 | 用户：「4XVR 可以直接打开」。冷启动前 AI 用 `am force-stop` 关掉了 4XVR |
| 5.1-2 热启动：V1 能直接播 | | |
| 5.1 V1 投影认得对、清晰、流畅、拖动 | **投影不对** | 用户：「进入的画面状态不对，是平面 3D 而不是环绕 180 3D」。即左右格式认出来了，但当成平面 3D 屏幕，不是 180° 半球。Emby 直传地址里没有 `_180_LR` 这类文件名标记，猜是 4XVR 靠文件名判断（没验证） |
| 5.1-4 V2 第 1 段；会不会接下一段 | | |
| 5.1-5 V3 投影；手动改了记不记得 | | |
| 5.1-6 F1 平面大屏 | | |
| 5.1 退出 4XVR 后怎么回到 EmbyJav | | |
| **5.1-7 4XVR 和 DeoVR 比（用户的原话）** | 4XVR 好得多 | 「体验比 DeoVR 好太多了，但是两个问题是，没有历史记录和进入的画面状态不对」。SIVR-003 在 Emby 里位置仍是 0:00:00、播放次数 0：交过去的片不回报进度（和预期一样） |
| 5.2-1 4XVR 里能添加 Emby（要不要付费） | | |
| 5.2-2 多段片在 4XVR 里怎么显示 | | |
| **5.2-3 播放时 Emby 会话里有没有 4XVR** | 会报进度 | 2026-10-30 用户口述：「4XVR 自己连 Emby 可以报进度」 |
| **5.2-4 退出后 Emby 里的播放位置** | | 测试前：　　测试后： |
| 5.2-5 Infuse / 网页能接着看 | | |
| 5.2-6 播完自动接第 2 段 | | |
| 5.2-7 Tailscale 地址能连 | | |
| 5.3-1 侧栏布局；窗口 `w…dp h…dp` | 通过 | 用户确认是左侧侧栏。窗口 `w1024dp h640dp`（`mBounds` 1280×800，密度 200），就是 `AndroidManifest.xml` 里写的默认窗口大小，说明 `<layout android:defaultWidth/defaultHeight>` 生效了 |
| 5.3-2 普通片交给 DeoVR 是平面 | 作废 | 2026-10-30 用户定不考虑 DeoVR 了，按钮和代码已删 |
| 5.3-3 普通片交给 Skybox 是平面 | 通过 | 2026-10-30 用户口述：「普通片交给 Skybox 也是正常播放的」 |
| 5.3-4 普通片交出去后没被标已看 | | |
| 5.4 DeoVR 23554 本机能连（可选） | | |
| 3.2b 试验播放器编译（用时、报错） | 通过 | Windows 上第一次编 10 分 24 秒，没报错（只有 Gradle 10 弃用提示）；包 80 MB（文档写的 30 多 MB 是 Mac 上的，不一样，原因没查）。JDK 在 `D:\Program Files\Android\Android Studio\jbr`（`flutter doctor -v` 没列出来），SDK `D:\Android\Sdk`。EmbyJav 安卓包同时编好（186 秒，58.3 MB）。都还没装到 Quest |
| 5.6-3 试验播放器 V1：进沉浸、画面、投影、正前方、控制面板 | | |
| **5.6-3 试验播放器和 4XVR、DeoVR 比（用户的原话）** | 效果不错 | 「感觉效果很不错啊，如果整体控制体验能对齐 Skybox 或者 4XVR 这之类，我觉得完全可以替代，最多用 4XVR 兜底」 |
| **5.6-4 退出后 Emby 里的位置；会话里有没有「EmbyJav VR」** | 通过 | 用户测的不是 V1，是 MDVR-439、KAVR-531。Emby 活动日志（时间是 UTC，+8 就是本地）：13:37:50 在「Quest」上开始播 MDVR-439 第 1 段，13:38:15 停第 1 段、开始第 2 段，13:38:37 停；13:38:50 开始 KAVR-531 第 1 段，13:39:04 停。和 logcat 里 21:37:51、21:38:51 两次 `embyjavvr://play` 拉起对得上。之后 Emby 里的续播位置：MDVR-439 第 1 段 5.4 分、第 2 段 7.7 分，KAVR-531 第 1 段 3.1 分。Playing → Stopped 都报到了，位置也存进去了 |
| 5.6-5 再次打开能续播 | | |
| 5.6-6 V2 自动接下一段 | 接上了（方式没确认） | MDVR-439 同一次拉起里从第 1 段切到第 2 段（Emby 里先停第 1 段再开第 2 段，顺序对）。是播完自动接、还是点了「下一段」，没问用户 |
| 5.6-7 V3、F1 投影 | | |
| 5.6-8 Infuse 接着看 | | |
| 5.6 日志里的报错（有的话） | | |
| 5.7-2 手柄点画面：暂停还是显示控制栏 | | |
| 5.7-3 双击快进 / 长按 2 倍速 | | |
| 5.7-4 控制栏各按钮好不好点 | 通过 | 2026-10-30 用户口述：「EmbyJav 自己的播放页在 Quest 上用手柄的体验可以」（5.7 其他几条没逐条记） |
| 5.7-6 返回后续播位置（详情页 / Emby） | | |
| 5.7-7 多段普通片自动接下一段 | | |
| 5.8-① Windows 本机编译（客户端 / 导入工具） | 通过 | `flutter build windows --release` 一次过（85 秒，没遇到 `No target`）；pyinstaller 打包导入工具通过，已拷进 `Release\tools\embyjav-tool\` |
| 5.8-② 数据目录搬家（probe 搬过来、没重新登录） | 通过 | 启动后新目录有 probe、旧目录没有，直接进首页没要求重新登录；probe 已删 |
| 5.8 W1 代理写 `https://` 自动改对 | 通过 | 保存后输入框变成 `127.0.0.1:7897`，提示「已保存。下载文件夹里有 2 部可导入」（ABF-017 先用命令行导过了，所以是 2） |
| 5.8 W2 改对后界面导入成功 | 通过 | 界面上：OFJE-252 点「这部先不导入」，只导 SSIS-001（替换），「这一批：导入 1 部」。之前远程时界面白屏（见「其他发现」），先用测试目录的 `settings_cli.json` 跑 `import --ids` 只导 ABF-017：7 秒 done，`ABF-017-C\` 下视频、NFO、封面齐。JavDB 403、airav 过不了 CloudFlare、javbus 空页面、mgstage / prestige 要日本 IP，资料靠其余站点 |
| 5.8 W3 代理连不上的提示 | 通过 | 界面上：「这一批：导入 0 部，失败 1 部」+ 下面的原话，OFJE-252 回到「可导入」。命令行也试过：代理 `127.0.0.1:1` 导 OFJE-252：failed，「刮削网站大多连不上（7/10 个，代理连不上：…），请检查代理（现在是 http://127.0.0.1:1），文件留在待导入」；两段文件还在 `临时\` |
| 5.8 W4 站点地址 | 通过 | 12 个站点。输入框标签是站名，灰字默认地址要点进框里才显示（Material 的 hint 规矩，不算问题）。JavBus 改成别的地址、关掉 MGStage，保存后退出再进还在；每行右边的 ↻ 是「恢复默认」，点了再保存，设置文件里 `sites` 回到 `{}` |
| 5.8 W5 想要里打开网页、没闪黑窗 | 通过 | 点封面 → Chrome 打开 r18.dev 的 KWBD-427 详情页；「…」→「在 JavDB 搜索」→ JavDB。同时记录新进程：EmbyJav 只启动了 `rundll32`（无控制台），没有 `cmd` / `conhost` |
| 5.8 W6 库外作品没有 88 前缀的重复 | **部分通过** | 葵つかさ 的库外作品：`88SSIS-063` / `9OFJE-588` 这类没了。**新问题**：40 个 `4` 开头、不带横杠的番号（`4SONE141`、`4OFJE562`…，DMM 的 4K 版 ID，r18.dev 地址是 `id=4sone141`）。其中 12 部片库里已有、还被列成库外，21 部和列表里带横杠的同一部重复，只有 7 部是真的库外。`backend/importer/releases.py` 第 107 行附近处理了 88 / 9 前缀，`4` 前缀没处理 |
| 5.8 W7 删体检备份不再要勾「有视频」 | 通过 | 体检移走 4 项（含 `._ABP-100.mp4`）到测试目录的 `_localemby_backup\cleanup\`；备份页删这一批，确认框只有「会真的删除，不进回收站」，没有「里面有 1 个视频」的勾选框；删完提示「已删除，腾出 2 KB」 |
| 5.8 W8 登录页地址不带 http:// | 通过 | 地址框 `192.168.0.151:8096`，下面「不用写 http://。在家用内网地址，在外面用 Tailscale 地址」。另：「更换地址」进来后没有返回按钮、Esc 也不返回，不换地址只能直接点「登录」（密码空着，能回到首页） |
| 5.8-⑤ BOM 请求文件、`sites` 命令 | 通过 | 请求文件开头确实是 BOM（EF BB BF），`releases` 不再报错，返回紗倉まな的 START-658、START-639 等；`sites` 列出 12 个站点 |
| 5.8 设置已改回原来的、测试目录已删 | 完成 | 测前备份的 `import_settings.json` 原样拷回（下载 `Z:\临时`、片库 `Z:\视频`、代理 `127.0.0.1:7897`）；`make_test_sandbox.py --reset` 删了 `Z:\_embyjav_test` |
| 5.5 Emby 网页端搜 `PRED-792` / 电影库片名 | 视频库搜不到、电影库搜得到 | 用户在电脑浏览器里搜：`PRED-792` 没结果，「朗读者」有结果。和接口排查一致：只有「视频」库的片搜不到，不是整个 Emby 的搜索坏了 |
| 5.5 初步判断（只写看到的） | 找到可疑设置 | 「视频」库的库选项 **`ExcludeFromSearch=True`**，电影 / 剧集 / 合集三个库都是 False。和搜索结果对得上：不限定库的搜法全是 0，限定在视频库里（`ParentId`）能搜到；电影库的「朗读者」不限定库也能搜到。没改设置验证，「就是它」还不确定。另外两件 Emby 4.9.5 的事：`Search/Hints` 对所有片（包括电影库）都返回空数组，网页端可能不用这个接口；`Items?SearchTerm=` 的 `TotalRecordCount` 恒为 0，要数 `Items`。脚本已按这两点改 |

**Emby 搜索排查输出**（`emby_search_check.py` 的整段输出）：

```
Emby 4.9.5.0

== 1. 媒体库（库类型、条目数）
  电影：类型 movies，Movie 182
  剧集：类型 混合，Series 7，Episode 151
  视频：类型 混合，Movie 1765，Series 220，Episode 730
  合集：类型 boxsets，Movie 125，Series 125，Episode 125，Video 125

== 1b. 「视频」库和其他库不同的库选项
  对比「电影」：
    ContentType：视频=None  电影='movies'
    ExcludeFromSearch：视频=True  电影=False
    MetadataCountryCode：视频=''  电影='CN'
    MetadataSavers：视频=[]  电影=['Nfo']
    PreferredMetadataLanguage：视频=''  电影='zh-CN'
    SaveLocalMetadata：视频=False  电影=True
    CacheImages：视频=False  电影=True
    DisabledSubtitleFetchers：视频=['Open Subtitles']  电影=[]
    DownloadImagesInAdvance：视频=False  电影=True
    EnableAdultMetadata：视频=False  电影=True
    ForceCollapseSingleItemFolders：视频=True  电影=False
    ForcedSubtitlesOnly：视频=False  电影=True
    MergeTopLevelFolders：视频=True  电影=False
    PreferredImageLanguage：视频=''  电影='zh-CN'
    RequirePerfectSubtitleMatch：视频=False  电影=True
    SaveSubtitlesWithMedia：视频=False  电影=True
    SkipSubtitlesIfAudioTrackMatches：视频=False  电影=True
    SkipSubtitlesIfEmbeddedSubtitlesPresent：视频=False  电影=True
    SubtitleDownloadLanguages：视频=[]  电影=['zh-CN', 'zh-TW', 'zh-HK']
  对比「剧集」：
    ExcludeFromSearch：视频=True  剧集=False
    MetadataCountryCode：视频=''  剧集='CN'
    MetadataSavers：视频=[]  剧集=['Nfo']
    PreferredMetadataLanguage：视频=''  剧集='zh-CN'
    SaveLocalMetadata：视频=False  剧集=True
    CacheImages：视频=False  剧集=True
    DisabledSubtitleFetchers：视频=['Open Subtitles']  剧集=[]
    EnableAdultMetadata：视频=False  剧集=True
    ForceCollapseSingleItemFolders：视频=True  剧集=False
    ForcedSubtitlesOnly：视频=False  剧集=True
    MergeTopLevelFolders：视频=True  剧集=False
    PreferredImageLanguage：视频=''  剧集='zh-CN'
    RequirePerfectSubtitleMatch：视频=False  剧集=True
    SaveSubtitlesWithMedia：视频=False  剧集=True
    SubtitleDownloadLanguages：视频=[]  剧集=['zh-CN']
  对比「合集」：
    ContentType：视频=None  合集='boxsets'
    EnableRealtimeMonitor：视频=True  合集=False
    ExcludeFromSearch：视频=True  合集=False
    MetadataCountryCode：视频=''  合集=None
    PreferredMetadataLanguage：视频=''  合集=None
    SaveLocalMetadata：视频=False  合集=True
    DisabledSubtitleFetchers：视频=['Open Subtitles']  合集=[]
    ForceCollapseSingleItemFolders：视频=True  合集=False
    MergeTopLevelFolders：视频=True  合集=False
    MinResumePct：视频=3  合集=2
    PreferredImageLanguage：视频=''  合集=None
    RequirePerfectSubtitleMatch：视频=False  合集=True
    SaveSubtitlesWithMedia：视频=False  合集=True
    ThumbnailImagesIntervalSeconds：视频=10  合集=-1

== 2/3. 具体条目和各种搜法（数字是搜到几条，✓ 表示结果里有这部）
  PRED-792：类型 Movie，Name='PRED-792'，SortName='PRED-792'，OriginalTitle='1日1組限定。子種を欲しがる女将の無制限中出し秘境ソープで2'，锁定字段=[]
    Items SearchTerm=名称：0
    Items SearchTerm=名称（限 Movie,Series,Video）：0
    Items SearchTerm=名称（限在视频库）：1 ✓
    Items SearchTerm=pred：0
    Search/Hints=名称（网页端搜索框）：0
    Search/Hints=pred：0
    Items NameStartsWith=pred（对照，不走搜索）：71
    Search/Hints=演员 楪カレン：0
  DSVR-047：类型 Series，Name='DSVR-047'，SortName='DSVR-047'，OriginalTitle='【VR】市川まさみとラブラブ同棲日記 最初から最後までキスし'，锁定字段=[]
    Items SearchTerm=名称：0
    Items SearchTerm=名称（限 Movie,Series,Video）：0
    Items SearchTerm=名称（限在视频库）：3 ✓
    Items SearchTerm=dsvr：0
    Search/Hints=名称（网页端搜索框）：0
    Search/Hints=dsvr：0
    Items NameStartsWith=dsvr（对照，不走搜索）：53
    Search/Hints=演员 市川まさみ：0

== 对照：「电影」库的 '朗读者'：Search/Hints 搜到 0 条，没有这部；Items SearchTerm 搜到 1 条，有这部
```

（另外拿 ABF-017、MIDA-278 试过，结果和 PRED-792 一样：只有限定在视频库里能搜到。）

**其他发现**：

1. **用 ToDesk / GameViewer 远程时，EmbyJav 在截图里是一片白**：标题栏正常，内容区全白，`PrintWindow` 也截不到，UI Automation 只看得到一个 `FLUTTERVIEW`。当时 Intel 核显是 1024×768，ToDesk 虚拟显示器是 1920×1080。用户回到电脑前后（不远程）截图正常。和以前记的「远程桌面白屏、本机正常」是同一类。
2. **AI 在 Windows 上自己点界面的办法**（这次 W1–W8 都是这样做的）：PowerShell 调 user32，`CopyFromScreen` 截窗口，`SetCursorPos` + `mouse_event` 点，`SendInput`（`KEYEVENTF_UNICODE`）逐字输入（中文路径也行）。`SendKeys` 的 `^a` / `^v` 在 Flutter 输入框里不起作用；用户切到别的窗口后要先按一下 Alt 才能 `SetForegroundWindow`，点之前必须确认 EmbyJav 在最前面，不然会点到别的窗口。脚本没放进仓库。
3. **`emby_search_check.py` 适配 4.9.5**：`/Search/Hints` 直接返回数组、`Items?SearchTerm=` 的 `TotalRecordCount` 恒为 0，原来的脚本一个报错、一个数字全是 0，已改。
4. **`releases` 命令要给片库里的番号**：`codes` 为空时报「库里没有这位演员的片，没法确认是哪一位」，`since` 为空时返回 0 部。命令行单独测时要从 Emby 取这位演员的番号塞进去（客户端本来就这样传）。
5. **单测在 Windows 上没跑完**：`flutter test` 十几分钟没输出、没有 `flutter_tester` 进程。机器上有几个 10-27、10-28 起就在跑的 `dart` 进程（可能是编辑器的），怀疑占着 Flutter 的锁，没去关。导入工具单测排在它后面，也没跑。
6. **试验播放器 Windows 上编出来 80 MB**，文档写 Mac 上 30 多 MB，没查原因。
   （2026-10-30 Mac 端补：是文档写错了。Mac 上编出来也是 80 MB，`libMetaSpatialSDK.so` 一个就 47 MB，两边一样。）

**2026-10-30 Mac 端处理**：
- 5.8 W6 的 `4SONE141` 重复：4K 版 `dvd_id` 不带横杠，`releases._r18_code` 原来要求带横杠才认。改成横杠、前导零都不计较，加了单测。
- 5.8 W8「更换地址」回不去：改成压在设置页上打开，左上角有返回按钮；登录成功时才清掉底下的页面。
- 5.5 Emby 搜索：`ExcludeFromSearch=True` 记进 `docs/QA_PENDING.md`，等用户决定要不要在 Emby 里关掉。
- 其他发现 6（80 MB）：文档写错了，已更正。

**用户的结论**（4XVR 要不要用、用在哪）：

> 4XVR 可以直接打开，而且体验比 DeoVR 好太多了，但是两个问题是，没有历史记录和进入的画面状态不对，是平面 3D 而不是环绕 180 3D。也测试了自己开发的，感觉效果很不错啊，如果整体控制体验能对齐 Skybox 或者 4XVR 这之类，我觉得完全可以替代，最多用 4XVR 兜底。（2026-10-29 晚，原话）

**同一晚的后续**（测完以后改的）：

1. 4XVR 投影：AI 在电脑上试了几种直传地址写法，Emby 对 `/Videos/{id}/<任意名字>.mp4` 都返回 206，路径多一级（`/x_180_LR/stream.mp4`）是 404。用 adb 把 `SIVR-003_180_LR.mp4` 这种地址交给 4XVR，用户确认**变成 180° 了**。App 已改成这样交（`VrHandoff.hintedUrl`）。
2. 试验播放器补了控制体验（手柄、面板自动隐藏、字幕、倍速、平面屏幕距离大小、躺着看、记住投影，见 `docs/client/quest_players.md`「控制」），装到 Quest 上用户试过：「测试基本没问题，但是还是有很多细节问题」。日志里 69 次上报都是 204，没有闪退。细节问题下一轮专门改。

没测的：5.1-2 热启动、V2 / V3 / F1 交给 4XVR、5.2 4XVR 自己连 Emby、5.3-2～4、5.4、5.6-5 续播、5.6-7、5.6-8、5.7 EmbyJav 播放页。

---

## 8. 根据结果怎么定（供 Mac 端第二天参考）

| 结果 | 方向 |
|---|---|
| 5.2 能回报进度、多段能接着播，体验比 DeoVR 好 | Quest 上看片用 4XVR 自己连 Emby，EmbyJav 负责找片；研究能不能从 EmbyJav 直接跳到 4XVR 里的那一部 |
| 5.1 能直接播、体验好，但 5.2 不回报进度 | 单段片默认交给 4XVR；多段和续播还是缺，再看要不要给 DeoVR 接 Remote Control API，或自己做 |
| 5.1 冷启动不能播 | 看能不能先拉起 4XVR 再交地址（两步）；不行就只当备选 |
| 4XVR 体验也不好 | 自己做 VR 播放，从 `docs/client/quest_players.md`「推荐路线 ① 怎么接」的阶段 0 开始 |
| 试验播放器能播、8K 流畅、进度报回 Emby 了 | 「阶段 0」通过：自己做这条路走得通，接下来补字幕、屏幕调节、界面，再决定要不要合进 EmbyJav 的安装包 |
| 试验播放器能播但卡、或画质明显不如 4XVR / DeoVR | 先查是不是网络（DeoVR 同一部片也卡吗），再看是不是 ExoPlayer 缓冲或解码设置 |
| 试验播放器跑不起来 | 带着日志明天在 Mac 上修；不影响 4XVR 的结论 |

第 5.8 节都通过：昨晚的问题就算收尾了，可以把 `dev` 合并到 `main` 出正式的 Windows 安装包（会用掉约 150 分钟 Actions 额度，用户决定）。
第 5.7 节手柄点画面的结果决定 Quest 上播放页的交互要不要单独处理。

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
| `flutter build windows` 报 `No target "localemby"` | 删掉 `client\build\windows` 再编（程序改名后的旧 CMake 缓存） |
| 本机编的 EmbyJav 导入页说「找不到导入工具」 | 第 5.8-① 最后的 `Copy-Item` 没做，或复制到的不是 `Release\tools\embyjav-tool\` |
| 编 `quest_player` 卡在下载 | 没设 `JAVA_TOOL_OPTIONS`（第 3.2b 节）；或 `GRADLE_USER_HOME` 那个盘满了 |
| 编 `quest_player` 报找不到 SDK | `ANDROID_HOME` 没设对，看 `flutter doctor -v` 的「Android SDK at」 |
| 装试验播放器报 `INSTALL_FAILED_MISSING_SHARED_LIBRARY` | 它要 Quest 系统的 `libossdk.oculus.so`，只能装在 Quest 上，不能装在手机上 |
| `emby_search_check.py` 报「找不到名为『视频』的媒体库」 | 媒体库名字不一样，输出里列出了实际的库名，记下来 |
| 4XVR 播 Emby 地址报错 | 记下报错原文；在电脑浏览器里打开同一个地址（`commands.txt` 里的）看能不能下载，区分是地址还是 4XVR 的问题 |
