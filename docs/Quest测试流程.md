# Quest 播放跳转测试流程

> 写于 2026-10-27。用途：用户回家后在 **Windows 电脑**上，让 AI 读取本文件，按步骤指导完成 Quest 测试。
> 测完把结果填进第 10 节，提交到仓库，在 Mac 上继续后面的工作。

---

## 0. 给 AI 的说明（请先读这一节）

- 你在指导用户做一次**手动测试**：用户戴着 Quest 头显，在 Windows 电脑上执行命令。请**一步一步**带着做，每一步确认结果后再继续，不要一次性抛出所有步骤。
- 用户偏好**中文**，说话直接、少用术语；命令放在单独的代码块里，一条命令一个代码块。
- **不要改动 NAS 上的任何文件，也不要改 Emby 的设置。**本测试只读取 Emby，并在本机临时开一个文件服务。
- 仓库背景见 [方案.md](方案.md)。和本测试相关的部分摘要在第 1 节，一般不需要再通读方案。
- 测试过程中把观察到的结果**随时记进第 10 节的表格**。最后帮用户提交并推送（用户同意的话）。
- 遇到问题先看第 11 节「常见问题」。

---

## 1. 背景：为什么要测

整体方案是：**Emby 负责管理和观看记录，自研客户端（Flutter）负责按 JAV 的方式展示和播放。**

- 在 Mac 和 Android 手机上，客户端自己播放视频，已经验证通过。
- **VR 片只在 Quest 上看**，用现成的 VR 播放器播放，不自己做 VR 播放器。用户现在用 Skybox 播 VR 很流畅。
- 在 Quest 上，客户端只负责**选片**，选好后把播放交给 VR 播放器。这次测的就是「**交给 VR 播放器**」这一步。

有两个候选播放器：

| 播放器 | 被外部程序唤起的方式 | 已知情况 |
|---|---|---|
| **Skybox** | Android 标准的「打开方式」（Intent），**官方没有公开文档** | 用户正在用，播放流畅 |
| **DeoVR** | **公开的跳转方式** `deovr://` 加一份 JSON；JSON 里可以写明投影方式，也可以放一个分段列表 | 成人 VR 自托管（Stash、XBVR）的通用对接方式；Quest 上的播放流畅度还没实测 |

倾向：如果 DeoVR 播放也流畅，**Quest 端以 DeoVR 为主，Skybox 为备选**。最终以本次实测为准。

---

## 2. 环境

| 项目 | 情况 |
|---|---|
| NAS | 群晖 DS920+，Emby 4.9.5 |
| Emby 地址 | 以 Windows 上 `.env` / `.env.txt` 里的 `EMBY_URL` 为准（内网地址，推测是 `http://192.168.0.151:8096`） |
| Emby 用户 | `sgyx`（唯一的用户） |
| Windows | 常开，有代理，`Z:` 是 NAS 共享 `sgyx` 的 SMB 映射盘 |
| Quest 3 | **只在家里内网用**，不装 Tailscale；和 Windows 在同一个局域网 |
| VR 片的结构 | 多段片在 Emby 里是「剧集」：一部作品是一个剧集，每段是一集（`番号 S01E01.mp4`）。投影绝大多数是 **180° 左右分屏** |
| 测试用的片 | 默认 `DSVR-047`（2 段，演员 市川まさみ），也可以换别的 VR 片 |

---

## 3. 测试目标和判定标准

| # | 要回答的问题 | 怎么判断 |
|---|---|---|
| T1 | Skybox 能不能被外部传入的地址直接唤起并播放 | 执行命令后 Skybox 打开并开始播放 |
| T2 | Skybox 的投影是否自动正确 | 直接就是 180° 立体画面，而不是左右两个平面画面 |
| T3 | DeoVR 能不能通过 `deovr://` 单段跳转直接播放 | DeoVR 打开并开始播放 |
| T4 | DeoVR 的投影是否正确（JSON 里写明了 180° 左右分屏） | 直接就是正确的立体画面 |
| T5 | DeoVR 片单跳转能否列出所有分段，并在里面切换 | 看到第 1 段和第 2 段，能切过去播 |
| T6 | 8K VR 在 DeoVR 里是否和 Skybox 一样流畅 | 主观对比，加上拖动进度的响应 |
| T7 | 从播放器退出后，之前的平面窗口能否回来、状态还在不在 | 用 Quest 浏览器窗口代替客户端观察 |
| T8 | 播放器会不会记住同一个地址的播放位置 | 中途退出，再用同一条命令打开，看是否接着播 |

---

## 4. 准备工作

### 4.1 拉取最新代码

在仓库目录（用户 Windows 上 EmbyJav 仓库所在的文件夹）打开 PowerShell：

```powershell
git pull
```

确认 `tools\quest_test.py` 存在。

### 4.2 准备 `.env`

脚本从**仓库根目录**读取 `.env` 或 `.env.txt`。用户之前在 `localemby-survey` 文件夹里填过一份 `.env.txt`（Emby 内网地址、账号、密码），把它**复制到仓库根目录**即可。不要提交这个文件，`.gitignore` 已经排除了它。

### 4.3 确认 Python

```powershell
py -3 --version
```

3.9 以上即可。

### 4.4 安装 adb（Android 调试工具）

先看是否已经有了：

```powershell
adb version
```

如果提示找不到命令，二选一：

- 已装 Android Studio：adb 在 `%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe`。
- 没装：下载 Google 官方的 platform-tools：`https://dl.google.com/android/repository/platform-tools-latest-windows.zip`，解压到 `C:\platform-tools`。

之后把**完整路径**写进命令里使用（例如 `C:\platform-tools\adb.exe devices`），或者把这个目录加进 PATH。下文命令统一写成 `adb`，请按实际情况替换。

Windows 连 Quest 可能还需要 **Oculus ADB 驱动**：`https://developer.oculus.com/downloads/package/oculus-adb-drivers/`。如果 4.6 步里 `adb devices` 看不到设备，再装这个驱动。

### 4.5 Quest 开启开发者模式（只需一次）

1. 手机打开 **Meta Horizon** App →「设备」→ 选中这台 Quest →「头显设置」→「开发者模式」，打开开关。
2. 如果提示需要开发者账号：在 `developer.meta.com` 用同一个 Meta 账号创建一个「组织」（免费），再回来打开开关。
3. Quest 重启一次。

### 4.6 连接 Quest

1. 用 USB-C 数据线把 Quest 连到 Windows 电脑。
2. 戴上头显，弹出「允许 USB 调试吗？」时，勾选「始终允许」，点允许。
3. 在 PowerShell 里确认：

```powershell
adb devices -l
```

应看到一台设备，状态是 `device`。如果是 `unauthorized`，回头显里点允许。

### 4.7 在 Quest 上安装 DeoVR

在 Quest 的 Meta Horizon 商店搜索 **DeoVR Video Player**（免费），安装。Skybox 已经装好了。

---

## 5. 步骤 A：生成测试文件，开启文件服务

在仓库根目录运行（换别的片就加 `--code 番号`）：

```powershell
py -3 tools\quest_test.py
```

它会：
1. 登录 Emby，找到 `DSVR-047` 的所有分段（**只读**）。
2. 在 `_quest_test\` 下生成：每段一个 DeoVR JSON（`DSVR-047_part1.json` …）、片单 `DSVR-047_all.json`、填好地址的命令 `commands.txt`。
3. 在本机 **8765 端口**开文件服务，让 Quest 能读到这些 JSON。

注意：
- 如果 Windows 防火墙弹窗，选「**允许**」，网络类型选「专用网络」。
- **这个 PowerShell 窗口在测试期间不要关**，后面的 adb 命令另开一个 PowerShell 窗口执行。
- 屏幕上打印的命令和 `_quest_test\commands.txt` 内容一样，后面直接从这里复制。
- 生成的地址里带着这次登录的令牌，**不要发到网上**。

---

## 6. 步骤 B：确认 Quest 能连到本机（同时为 T7 做准备）

1. 在 Quest 里打开**浏览器**（Meta Quest Browser）。
2. 输入 `commands.txt` 第 0 步里的地址（形如 `http://192.168.x.x:8765/DSVR-047_part1.json`）。
3. 应该显示一段 JSON 文字。
4. **让这个浏览器窗口保持打开**，后面 T7 要用它来观察「退出播放器后能不能回来」。

打不开就看第 11 节的「Quest 打不开文件服务」。

---

## 7. 步骤 C：测试 Skybox（T1、T2、T7、T8）

### 7.1 找 Skybox 的包名

另开一个 PowerShell：

```powershell
adb shell "pm list packages | grep -i skybox"
```

记下 `package:` 后面的部分，例如 `com.xxx.skybox`。

### 7.2 看 Skybox 能接收哪些「打开方式」（记录用）

把 `<包名>` 换成上一步的结果：

```powershell
adb shell "dumpsys package <包名> | grep -A8 android.intent.action.VIEW"
```

把输出完整记进第 10 节。

### 7.3 把播放地址交给 Skybox

复制 `commands.txt` 里第 1 条命令，把 `<SKYBOX包名>` 换成实际包名后执行，然后戴上头显观察：

- **T1**：Skybox 有没有打开，有没有开始播放？
- **T2**：投影对不对？如果显示成左右两个平面画面，在 Skybox 里手动切到「180° 左右分屏（SBS）」，看能不能正常观看。
- 拖动进度条，感受流畅度。

### 7.4 退出和返回（T7）

在 Skybox 里看 1～2 分钟后，按右手柄的 Meta 键退出 Skybox，观察：
- 之前的浏览器窗口有没有自动回来？
- 回来后是不是还停在那个 JSON 页面上？

### 7.5 播放位置记忆（T8）

1. 再执行一次 7.3 的同一条命令，在第 5 分钟左右退出。
2. 再执行一次，看是从头播，还是从第 5 分钟接着播。
3. 如果 7.3 里手动切过投影，同时看 Skybox 还记不记得这个投影设置。

---

## 8. 步骤 D：测试 DeoVR（T3～T8）

### 8.1 单段跳转（T3、T4、T6）

执行 `commands.txt` 里第 2 条命令（`deovr://…_part1.json`），观察：
- **T3**：DeoVR 有没有打开并直接开始播放？
- **T4**：是不是直接就是正确的 180° 立体画面？
- **T6**：和 Skybox 比，流畅度如何？拖动进度的响应如何？

### 8.2 片单跳转（T5）

执行第 3 条命令（`deovr://…_all.json`），观察：
- **T5**：能不能看到「第 1 段」「第 2 段」两项？点第 2 段能不能播？播完第 1 段会不会自动接第 2 段？

### 8.3 退出和返回、播放位置记忆（T7、T8）

和 7.4、7.5 一样，对 DeoVR 再观察一遍。

---

## 9. 收尾

1. 在运行 `quest_test.py` 的窗口按 **Ctrl+C**，关闭文件服务。
2. Emby 管理后台 →「设备」：找到名为 `survey`、应用为 `localemby-survey` 的设备，**删除**它，测试令牌随之失效。
3. `_quest_test\` 文件夹可以删除，它不会被提交。
4. 开发者模式可以保留，以后装客户端到 Quest 上还要用。

---

## 10. 测试结果（在这里填写）

测试日期：2026-10-27
测试的片：DSVR-047（2 段，8192×4096 HEVC 60fps；开头一段是平面画面，T2 因此要换片复测）

**结论（按第 12 节）**：DeoVR 的 T3、T4、T6 都通过 → **Quest 端以 DeoVR 为主**，客户端生成写明投影、带全部分段的 JSON，通过 `deovr://` 跳转。Skybox 能唤起，但投影要手动切，作为备选。
**遗留**：① Skybox 的 T2 换一部开头就是 VR 画面的片复测；② DeoVR 运行中不响应新跳转，Quest 上的客户端怎么处理待研究；③ 两个播放器都不记位置，也不上报进度，续播和观看记录怎么接回 Emby 待研究。
Quest 型号和系统版本：Quest 3（eureka），系统 UP1A.231005.007.A1 / 52433670048800520；Skybox 2.0.2，DeoVR 15.10.3947

| # | 项目 | Skybox | DeoVR | 备注 |
|---|---|---|---|---|
| T1 / T3 | 能否被唤起并直接播放 | ✅ 能，直接开始播放 | ✅ 能，直接开始播放 | Skybox 用 `am start -a VIEW -t video/mp4 -d <Emby 直传地址> xyz.skybox.player.ovr`；DeoVR 用 `deovr://http://<本机IP>:8765/…json`，唤起后几秒才去读 JSON |
| T2 / T4 | 投影是否自动正确 | ⚠️ 待复测：打开时显示成左右两个平面画面 | ✅ 直接就是 180° 立体（JSON 写了 `screenType: dome`、`stereoMode: sbs`） | DSVR-047 开头本身是平面画面，无法判断 Skybox 是否自动识别；下次换一部开头就是 VR 画面的片复测（文件名不带投影标记，Emby 的 `Video3DFormat` 为空，视频 8192×4096 HEVC 60fps） |
| — | 投影不对时，手动切换后能否正常看 | ✅ 能：需同时选「3D 左右」和「180°」，只选 3D 会像贴在大屏幕上 | — | |
| T5 | 片单能否列出分段并切换；是否自动连播 | — | ✅ 列出第 1、2 段，点第 2 段能直接播，第 1 段播完自动接第 2 段 | DeoVR 先读 `_all.json`，再逐个读各段 JSON |
| T6 | 8K 播放流畅度、拖动响应 | ✅ 不卡（8192×4096 HEVC 60fps，Emby 直传） | ✅ 和 Skybox 一样流畅，拖动响应正常 | |
| T7 | 退出后浏览器窗口能否回来、状态是否保留 | ⚠️ 不会自动回来，但状态保留 | ⚠️ 和 Skybox 一样：回到桌面，浏览器不会自动回来，从任务栏点开仍在 JSON 页 | Skybox 里按返回键先回 Skybox 菜单，再按一次 Skybox 退出、回到桌面；浏览器任务一直在后台，从任务栏点开后仍停在 JSON 页 |
| T8 | 能否记住播放位置（和投影设置） | ❌ 都不记：同一地址再打开从头播，投影又变回默认 | ❌ 同一地址（`_part1.json`）再唤起从头播，没有续播提示 | Skybox 第一次只看了 1～2 分钟就退出，第 5 分钟那轮没测（用户决定跳过）；DeoVR 上一次是从片单进入的，退出前播的是不是第 1 段没有确认。两者都不记，续播位置只能由客户端从 Emby 取，再想办法传给播放器 |

Skybox 包名：`xyz.skybox.player.ovr`（DeoVR 包名：`com.deovr.gearvr`）

Skybox 的打开方式（7.2 的输出，去重后）：

```
xyz.skybox.player.ovr/xyz.skybox.player.skyboxplugin.ExternalMediaActivity
  Action: "android.intent.action.VIEW"
  Category: "android.intent.category.DEFAULT"
  Category: "android.intent.category.BROWSABLE"
  Scheme: "content" / "file" / "http" / "https"
  StaticType: "video"
（另有一个 filter：Scheme http/https，StaticType "image"；还接收 SEND_MULTIPLE）

DeoVR：com.deovr.gearvr/com.unity3d.player.UnityPlayerActivity 注册了 Scheme "deovr"（VIEW + DEFAULT + BROWSABLE）
```

其他观察：

- **DeoVR 正在运行时，不响应新的 `deovr://` 跳转**：已经在播第 1 段时再发片单命令，画面没变化，文件服务也没收到请求；先 `am force-stop com.deovr.gearvr` 再发同一条命令就正常。客户端跳转前要考虑这一点（Quest 上的客户端没有 adb，强制停止 DeoVR 的办法待研究）。
- DeoVR 从关闭状态被唤起时，大约十几秒后才去读 JSON（Unity 启动时间）。

---

## 11. 常见问题

**`adb devices` 看不到设备**
- 换一根能传数据的 USB-C 线（有些线只能充电）。
- 安装 Oculus ADB 驱动（见 4.4）。
- 头显里没点「允许 USB 调试」：拔插一次数据线，戴上头显看弹窗。

**状态显示 `unauthorized`**
- 头显里允许 USB 调试；如果没有弹窗，拔插数据线。

**`quest_test.py` 报「缺少配置」或登录失败**
- `.env` / `.env.txt` 要放在**仓库根目录**；检查地址、用户名和密码。
- 报 502：多半是系统代理拦截了内网地址。把代理软件设置成内网地址直连，或者临时关掉系统代理再试。

**Quest 打不开文件服务（步骤 B 失败）**
- Quest 和 Windows 必须在同一个局域网，检查 Quest 连的 Wi-Fi。
- Windows 防火墙：网络类型要设成「专用网络」；或者在防火墙里允许 Python 访问网络。
- 在 Windows 自己的浏览器里先打开同一个地址，确认服务在运行。
- 屏幕上打印的「本机 IP」不对（比如是虚拟网卡或代理网卡的地址）：用 `ipconfig` 找到真实的局域网 IP，手动替换命令里的地址。

**Skybox 唤起了，但提示无法播放或一直转圈**
- 先在 Windows 浏览器里打开 `commands.txt` 最后那个「原始播放地址」，确认能下载或播放。
- 如果浏览器里能播、Skybox 不能播，记录下来：说明 Skybox 不接受这种地址。

**DeoVR 的 `deovr://` 命令没反应**
- 确认 DeoVR 已安装并且至少手动打开过一次。
- 换成先打开 DeoVR，再执行命令。
- 仍然不行就记录下来。备选做法是让 DeoVR 直接读取片单地址（DeoVR 里有「添加网址 / Web 片库」入口，填 `http://<本机IP>:8765/DSVR-047_all.json`）。

---

## 12. 根据结果怎么定（供 Mac 端后续参考）

| 结果 | 结论 |
|---|---|
| DeoVR 的 T3、T4、T6 都通过 | **Quest 端以 DeoVR 为主**：客户端生成 JSON（写明投影，带全部分段），通过 `deovr://` 跳转 |
| DeoVR 流畅度明显不如 Skybox，但 Skybox 的 T1 通过 | 以 Skybox 为主；再看 T2：投影能自动识别最好，否则要研究能否在地址上带投影信息 |
| 两者的 T1、T3 都不通过 | 退回到 Skybox 用 SMB 浏览的现状；或者评估 HereSphere（付费，支持回传播放事件），或者自己做沉浸式播放器 |
| T7 返回体验差 | 优先考虑「在 DeoVR 里直接浏览片单」：由后台程序生成按演员、厂牌分类的 DeoVR 片单，Quest 上不装客户端 |

---

## 13. 客户端实测（P3-3，2026-10-28 加）

客户端已经能在 Quest 上直接选片并跳转 DeoVR，下面验证 `docs/QA_PENDING.md`「Quest 上的 DeoVR 跳转待实测」里的几点。
准备同第 4 节（开发者模式、adb、DeoVR）。Quest 只在内网用，登录时服务器地址填 Emby 的**内网地址**。

1. 装客户端：在仓库 `client\` 目录执行 `flutter build apk --debug`（用 3.47.8 的 Flutter），再执行
   `adb install -r build\app\outputs\flutter-apk\app-debug.apk`。也可以用 Mac 上编好的 `app-debug.apk` 拷过来装。
2. 在 Quest 的「应用 → 未知来源」里打开 localemby，登录。
   - 看：默认页是不是 VR 专区，字是不是比手机上大。
3. 选一部**单段** VR 片 → 详情页「在 DeoVR 播放」。
   - 看：DeoVR 有没有打开并直接播放、投影对不对、Emby 里这部片有没有变成「已看」。
4. 选一部**多段** VR 片（如 DSVR-047）→「在 DeoVR 播放」。
   - 看：DeoVR 里是不是列出了所有分段；**播完第 1 段或手动切到第 2 段时能不能播**（这一步 DeoVR 要再读一次客户端提供的 JSON，客户端此时在后台）。
5. **DeoVR 开着的时候**，回到客户端选另一部片再点「在 DeoVR 播放」。
   - 看：DeoVR 有没有重新打开并播新选的片。
6. 「用 Skybox」：看 Skybox 能否打开第一段（投影要手动切）。

结果记在下面，有失败的把现象写清楚（比如 DeoVR 打开后一直转圈、报错文字）。

| # | 项目 | 结果 | 备注 |
|---|---|---|---|
| 1 | 默认页 VR 专区、字放大 | | |
| 2 | 单段片跳转播放、投影 | | |
| 3 | 跳转后 Emby 标成已看 | | |
| 4 | 多段片列出分段、切到第 2 段 | | |
| 5 | DeoVR 开着时再跳转 | | |
| 6 | Skybox 备选 | | |
