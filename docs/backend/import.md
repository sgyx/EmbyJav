# 导入、刮削与 Windows 安装包

> 类别：backend · 更新：2026-10-28 · 状态：代码完成；导入工具在 Mac 上打包后真实刮削、导入通过；安卓（发布签名）和 Mac DMG 在 Mac 上本地打过；三平台打包还没在 GitHub Actions 上实际跑过

设计和用户的决定见 `docs/P2导入设计.md`（文首两次调整），这里写「现在是什么、怎么改」。

**一个程序做完所有事**（用户 2026-10-28 定）：Windows 上装一个 EmbyJav 就能浏览、播放、导入、刮削；
不用装 Python、不用另装 JavSP、没有 `.env` 和 `config.yml`，配置都在程序的「设置 → 导入与刮削」里。
导入**不常驻**：点「导入」时客户端在本机运行一次导入工具，用完就退。只在 Windows 版里有（要用那里的代理和 `Z:` 盘）。

## 一图流

```
迅雷 → Z:\临时（设置里的「下载文件夹」，和片库同一个共享）
                │
Windows 版客户端「导入」页（client/lib/ui/import_page.dart）
  │  ImportLink：把设置写成 import_settings.json（程序数据目录）
  │  ImportTool：运行 tools\embyjav-tool\embyjav-tool.exe --settings 那个文件 <命令>，按行读 JSON
  ▼
embyjav-tool.exe（= backend/cli.py，PyInstaller 打包，Python 和依赖都在里面）
  status / plan / override / import / undo → importer/service.py
     plan ──▶ importer/plan.py      扫描、归组、命名、查冲突（只读）
     import ─▶ importer/execute.py  逐部：
                 ① javsp/scrape.py 刮削（各站抓取 → 汇总 → 翻译 → 封面 → NFO → 字幕），资料先放工作目录
                 ② 替换的旧版本移到备份 → 建文件夹 → 视频和字幕改名移入 → 写 NFO、海报、背景图、字幕
     undo ───▶ execute.undo         按清单倒着复原最近一批
  ▼
客户端用自己的 Emby 登录调 POST /Library/Refresh（导入、撤回后）
  → 每 3 秒查 GET /ScheduledTasks 里「扫描媒体库」（Key RefreshLibrary），不在跑、上次结束时间变了 = 扫完
  → 自动重新读取片库（refreshLibraryAndWait；最多等 5 分钟，超时提示手动点「重新读取片库」）
```

命令行输出约定：stdout 每行一个 JSON；`import` 执行中打印 `{"progress": "…"}`，最后一行是结果；出错打印 `{"error": "原因"}`、退出码 1。日志打到 stderr（UTF-8），客户端出错时取最后一行显示。
每次执行 `import` 还会在设置文件旁的 `logs/` 写一个 UTF-8 的 `scrape-日期-时间-随机后缀.log`，便于按批次复查。Windows 上可在资源管理器地址栏粘贴 `%APPDATA%\com.localemby\EmbyJav\logs`，按修改日期找最新日志。它记录番号、所选站点、每次请求的方法与地址、HTTP 状态及跳转、重试和各站点的抓取结果。请求头、Cookie 和请求体不写入日志，URL 会省略查询参数、片段和登录信息。预览和查看站点列表不创建日志。
设置文件、请求文件按 `utf-8-sig` 读：手写的带 BOM（Windows PowerShell 5.1 的 `Out-File -Encoding utf8`）也能用。
`sites` 子命令列出刮削站点和默认地址（设置页「站点地址」用），设置文件没填文件夹也能跑。

在 PowerShell 里可直接运行 `& $TOOL --settings $S status`，工具会把 JSON 输出到当前终端。客户端用管道启动同一个工具，Windows 上不会弹出控制台。

## 文件

| 文件 | 职责 |
|------|------|
| `backend/cli.py` | 命令行入口，`--settings 设置.json` + 子命令。用 UTF-8 输出，客户端按行接收进度和结果 |
| `backend/importer/service.py` | `ImportService`；`settings_from_json`（客户端的设置 → `Settings`）；`scraper_overrides`（设置页的几个开关 → 刮削设置）；`normalize_proxy`；`sites`（站点列表） |
| `backend/importer/codes.py` | 番号、版本（`4K` / `UC` / `C`）、分段（字母、partN、`_1`、S01E0n）、VR 标记识别。合并用户 `重命名.py` 和 peach 的规则 |
| `backend/importer/plan.py` | 导入预览 `build_plan` |
| `backend/importer/execute.py` | 执行 `run_batch`（`javsp_scraper` 调刮削）、清单 `Manifest`、撤回 `undo` |
| `backend/importer/nfo.py` | `as_movie`、`as_tvshow`、`split_joined`（和 tools/series_nfo.py 同规则，单独一份免得打包依赖 tools/） |
| `backend/javsp/` | **刮削**：用户 fork 的 JavSP 拷进来改的（sgyx/JavSP @ f127b05，GPL-3.0，保留 `LICENSE`）。入口 `scrape.py`；设置 `config.py` 的 `configure()`；抓取器在 `web/` |
| `backend/embyjav-tool.spec` | PyInstaller 打包配置（文件夹模式、控制台子系统以保留标准流、带 `javsp/data` 和 cloudscraper 数据、抓取器按文件名列成隐式导入） |
| `backend/requirements.txt` | 打包用的固定版本依赖 |
| `backend/check_codes.py` | 开发用：番号规则对 Emby 现有文件的回归检查（读 `.env`，不进安装包） |
| `backend/tests/fake_scraper.py` | 假刮削（不联网）；单测直接用，命令行和客户端测试用 `EMBYJAV_TEST_SCRAPER` 指向它 |
| `packaging/EmbyJav.iss` | Inno Setup 安装程序：装到当前用户目录，不要管理员权限 |
| `.github/workflows/release.yml` | GitHub Actions（原 `windows.yml`）：Windows（后端单测 → 打包导入工具 → 构建客户端 → 合进 `tools\` → 编安装程序）、macOS（通用版 → DMG）、安卓（按 CPU 分三个 APK，发布签名）三个平台并行，最后生成发布说明一起发布。见下文「发布」 |
| `packaging/release_notes.py`、`CHANGELOG.md` | 发布页说明：CHANGELOG 里这一版的内容 + 下载按钮表格（只给真打出来的文件画按钮） |

程序名 2026-10-28 统一成 **EmbyJav**：Windows `EmbyJav.exe`（安装程序覆盖安装时删掉旧的 `localemby.exe`；设置目录变成 `%APPDATA%\com.localemby\EmbyJav`）、Mac `EmbyJav.app`（包名 `com.localemby.localemby` 没变，设置和缓存都还在）、安卓桌面名、Emby 后台「设备」里的应用名。Dart 包名、仓库目录、NAS 上的 `_localemby_backup` 没改（改了要动大量代码或挪真实备份）。
| `client/lib/backend/import_settings.dart` | 设置的数据结构，和 `settings_from_json` 字段一一对应 |
| `client/lib/backend/import_tool.dart` | 找导入工具（安装版的 exe；开发时仓库的 `backend/cli.py`，优先 `backend/.venv`）、运行、读 JSON |
| `client/lib/ui/import_link.dart` | 设置读写、写设置文件、状态（侧栏红点）；不轮询 |
| `client/lib/ui/import_page.dart`、`import_settings_page.dart` | 导入页；设置 → 导入与刮削 |

## 设置（客户端传给导入工具的 JSON）

```json
{
  "incoming": "Z:\\临时",
  "library": "Z:\\视频",
  "work": "程序数据目录\\import_work",
  "scraper": {
    "proxy": "127.0.0.1:7897",
    "subtitles": true,
    "highres_cover": true,
    "translate": {"engine": "baidu", "app_id": "…", "api_key": "…"},
    "sites": {"javdb": {"url": "https://javdb999.com"}, "mgstage": {"enabled": false}}
  }
}
```

| 设置页 | 对应刮削设置（`javsp.config`） | 没填时 |
|---|---|---|
| 代理 | `network.proxy_server`（`normalize_proxy`：没写协议补 `http://`，`https://` 改成 `http://`） | 直接连网站 |
| 站点地址（每个站点的地址、开关；只存改过的） | `network.site_urls`（抓取器用 `config.site_url()` / `custom_site_url()` 取）；关掉的从 `crawler.selection` 里去掉 | 默认地址在 `backend/javsp/config.py` 的 `SITE_URLS` |
| 下载中文字幕 | `summarizer.subtitle.enabled` | 开；已带中文字幕（-C / -UC）和多段片不下 |
| 优先下载高清封面 | `summarizer.cover.highres` | 开 |
| 翻译（百度 / Google / 必应 / Claude / OpenAI 兼容 + 密钥） | `translator.engine` | 不翻译 |
| （不在设置页）数据源顺序、必需字段、统一女优艺名等 | `backend/javsp/config.py` 的 `DEFAULTS` | 按用户原来的 config.yml |

设置（含代理、翻译密钥）存在本机 `shared_preferences`，每次运行导入工具前写到程序数据目录的 `import_settings.json`。不进仓库。

## JavSP 改了什么

| 改动 | 原因 |
|---|---|
| 删 `__main__.py`、`file.py`、`prompt.py`、`print.py`、`log.py`、`chromium.py`、slimeface 裁剪、7 个不用的抓取器 | 扫描、认番号、移动由导入工具做；交互、检查更新、命令行进度条用不上；slimeface 和读 Chrome Cookies 依赖最重、最容易装不上 |
| 新增 `scrape.py`：`scrape(番号, 目标文件夹, …)` | 只做抓取 → 汇总 → 翻译 → 封面 → NFO → 字幕；汇总规则照搬原 `__main__.py` |
| `config.py`：只从 `configure()` 传入的设置读，没给的用 `DEFAULTS` | 不要 config.yml、命令行参数、环境变量 |
| `custom_tags_fields` 默认空 | 原来把整个类型列表拼成一条标签，是脏标签的来源 |
| `backend/javsp/web/javdb.py`：要登录的影片直接跳过 JavDB | 不再从浏览器读登录 Cookies |
| `backend/javsp/web/base.py`：下载不带进度条；删掉调试用的「用 Chrome 打开」 | 进度由导入页显示 |
| `lib.py`：数据文件跟着包目录走 | 打包后也能找到 `data/` |
| `config.py` 加 `network.site_urls`、`SITE_URLS`；12 个抓取器的地址改成 `site_url()` 取 | 站点换域名后在设置页改，不用等发新版（用户 2026-10-28 要的）。fanza、carib、d2pass 一个抓取器对应几个官方站点，没放进来 |
| `scrape.py`：重试完还连不上的站点单独记下 | 代理写错时每个站点都连不上，原来报「10 个站点都没找到」，用户会以为番号不对。现在过半连不上就报「刮削网站大多连不上…请检查代理」。不要求「全部」：一本道、加勒比这类无码站点看到有码番号直接跳过、不联网 |

FC2 番号在导入工具里写成 `FC2-PPV-1234567`，传给刮削时转成 JavSP 的 `FC2-1234567`（`scrape.to_javsp_code`）。

## 关键规则

| 规则 | 为什么 |
|------|--------|
| 命名 `{番号}{-4K}{-UC}{-C}/{同名}{ S01E0n}.ext` | 和现有片库一致；多段保持 S01E0n |
| 日期番号保留原分隔符（`092415_001` ≠ `092415-001`） | 一本道 `_`、加勒比 `-`，同一天同一序号是两部片 |
| 紧凑写法的数字前缀只对登记过的素人厂牌保留（`300MIUM`） | DMM 下载名的前缀是内部编号；名单来自 peach 的实证 |
| 刮削先写到本地工作目录，成功了才动视频 | 刮不到时视频原封不动留在待导入 |
| 文件夹里有迅雷临时文件整个跳过；小于 100 MB 的视频不导入 | 还没下完；预告片、广告 |
| 移动用 `os.rename`，跨共享直接报错 | 同一共享内瞬间完成；跨共享会变成几十 GB 的网络复制 |
| 每一步先做再立刻记清单 | 中途断电也能撤回 |
| 冲突默认「替换」，旧版本移到备份不删 | 用户 2026-10-28 定；不删是为了能撤回 |

## 测试

```bash
cd backend && python3 -m venv .venv && .venv/bin/pip install -r requirements.txt   # 第一次
cd backend && .venv/bin/python -m unittest -q        # 番号、预览、执行与撤回、体检、备份、检查新片、命令行、设置转换
cd client && ~/flutter-sdks/flutter/bin/flutter test test/import_tool_test.dart   # 客户端 → 真的 cli.py → 假刮削
```

Windows CI 打包后用 `EMBYJAV_TEST_TOOL` 指向实际的 exe，再跑 `tests.test_cli`。测试用无控制台窗口和重定向管道启动它，核对检查新片的中文进度、导入结果、刮削日志和错误响应。

真实刮削和打包（2026-10-28 在 Mac 上做过）：`.venv/bin/pip install pyinstaller` 后
`.venv/bin/pyinstaller embyjav-tool.spec --distpath /tmp/x`，用打包出的程序对一个真实番号跑 `import`，资料、封面、字幕都对。

## 怎么改 / 怎么新增

- **加一种番号形态**：改 `codes.py`，`backend/tests/test_codes.py` 加用例；在 Windows 上跑 `backend\check_codes.py` 看现有片库没变差。
- **设置页加一个选项**：`import_settings.dart`（字段、`toJson`）→ `service.scraper_overrides`（转成 `javsp.config` 的结构）→ `test_scrape_settings.py` 和 `import_tool_test.dart` 加用例。
- **改刮削**：在 `backend/javsp/` 里直接改，它已经是本仓库的代码。加抓取器要同时加进 `config.py` 的 `CrawlerID` 和 `DEFAULTS` 的数据源列表；地址要能在设置里改的，再加进 `SITE_URLS` 和 `service.SITE_NAMES`。
- **发新版**：见下面「发布」。

## 发布（三个平台）

照 FlClash 的发布页做（用户 2026-10-28 定）：发布页上方是「更新内容」，下方是按平台分行的下载按钮表格。

```
合并到 main（或推 v1.2.3 标签）→ .github/workflows/release.yml
  meta      算版本号：最新构建 0.{yyMMdd}.{运行序号}；正式版取标签。三个平台用同一个，构建号用运行序号（安卓靠它判断新旧）
  windows   dist/EmbyJav-Setup-{版本}.exe
  macos     dist/EmbyJav-{版本}-macos.dmg（Apple 芯片 + Intel 通用版，本机临时签名）
  android   dist/EmbyJav-{版本}-android-{arm64-v8a|armeabi-v7a|x86_64}.apk（发布签名）
  release   packaging/release_notes.py 生成说明 → 「最新构建」删旧建新 / 正式版新建
```

Windows 覆盖升级：退出旧版 EmbyJav，运行新的 `EmbyJav-Setup-*.exe` 并安装到原目录。默认程序目录是 `%LOCALAPPDATA%\Programs\EmbyJav`，登录和导入设置存在用户数据目录，直接覆盖即可保留。

| 事项 | 怎么做 / 为什么 |
|---|---|
| 更新内容 | 合并到 main 前把这一批写进 `CHANGELOG.md` 的「未发布」（按「新功能 / 修复」分组，每条前面粗体写模块）。最新构建取「未发布」；发正式版先把「未发布」改成 `## v1.2.3（日期）` 再打标签 |
| 某个平台失败 | 其他平台照样发布；说明里只给真打出来的文件画按钮，不会有点了 404 的链接 |
| 安卓签名 | `client/android/app/build.gradle.kts` 读 `android/key.properties`（Actions 从 Secrets 写出）；没有就用调试签名。**签名必须每次一样**，不然装好的旧版升级不了，只能卸载重装（设置、登录都丢）。密钥 2026-10-28 在 Mac 上生成，放在仓库根目录的 `_secrets/`（不提交），四个 Secrets 的值在 `_secrets/github_secrets.txt` |
| 第一次换成发布签名 | 手机 / Quest 上原来装的是 Mac 上 `flutter run` 装的（调试签名），装发布版前要先卸载一次 |
| Mac 没有签名 | 没有苹果开发者证书，只做了本机临时签名。第一次打开会被拦下：「系统设置 → 隐私与安全性」点「仍要打开」 |
| Actions 额度 | 私有仓库按分钟算，macOS 1 分钟算 10 分钟、Windows 算 2 分钟，跑一次约 150 分钟额度（每月免费 2000）。所以只在要出安装包时合并到 main |
| 下载次数图 | 私有仓库 shields.io 读不到，不放 |
| 都标为「最新」 | 最新构建和正式版都用 `--latest` 发正式发布，不发预发布：仓库首页右侧的 Releases 只显示标了最新的那个，预发布版看不到 |

## 约定与禁止事项

- ❌ 禁止改动片库里已有的文件，除了「替换」时整个文件夹移到备份（硬约束 4）。
- ❌ 禁止把用户的代理、翻译密钥写进仓库或安装包；它们只在用户本机的设置里。
- ❌ 禁止让客户端依赖导入工具才能浏览和播放（方案 5.2）。
- ❌ 禁止把 `_secrets/`、`key.properties`、`*.jks` 提交进仓库；禁止换安卓签名密钥（换了以后所有设备都要卸载重装）。
- ❌ 禁止去掉 `backend/javsp/LICENSE`。JavSP 是 GPL-3.0，安装包只自用；要分发给别人得同时提供源码。
- ✅ 第一次在 Windows 上用：先放一部片试，确认片库、Emby、撤回都对，再成批导入。
