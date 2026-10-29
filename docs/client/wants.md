# 想要清单与演员订阅（P5）

> 类别：client · 更新：2026-10-28 · 状态：代码完成，单测通过（假 Emby、假来源）；新片来源 r18.dev + jav321 在 Mac 上实测通过；存进真实 Emby 还没验证

方案里的订阅提醒流程（`docs/方案.md` 5.2「订阅提醒流程」）按用户 2026-10-28 的两个决定改了：
不要常驻的后台程序（检查新片是 Windows 版里的一个按钮）；一个程序做完所有事（数据不另放服务器）。

## 一图流

```
演员页「订阅新片」（各设备都能点）────┐
想要页「手动添加」番号（各设备）──────┤
演员页「库外作品」→「加入想要」（Windows）┤
                                      ▼
                Emby：当前用户的 DisplayPreferences「embyjav-wants」（Client=embyjav）
                CustomPrefs.data = {"v":1, "items":[…], "subs":[…]}   ← 手机、Mac、Windows 读写的是同一份
                                      ▲
想要页「检查新片」（只在 Windows 版）──┘
  client/lib/ui/wants_actions.dart checkNewReleases
   → 导入工具 releases --request releases_request.json（backend/importer/releases.py，按订阅逐位查来源网站）
   → WantsRules.mergeReleases 并进清单 → 侧栏 / 底栏「想要」亮红点（还没在想要页看过的条数）

导入成功、重新读取片库、打开想要页、启动时：WantsRules.reconcile —— 库里有了的标为「已入库」
```

## 为什么存在 Emby 里

- 想要清单要在手机上看（底栏有「想要」），但没有常驻的服务器；各设备都连着的只有 Emby。
- Emby 给每个用户存「显示偏好」（`/DisplayPreferences/{id}`），里面的 `CustomPrefs` 可以放任意字符串。用自己的 Id（`embyjav-wants`）和 Client 名（`embyjav`），不碰 Emby 网页端自己的设置。
- 天然按 Emby 用户分开（方案第 187 条）；Infuse 等其他客户端看不到，也不受影响。
- 每次改都是「读最新的 → 改 → 写回」（`WantsStore.update`），两台设备先后改不会丢东西；同一秒同时改的极端情况以后写的为准。
- 大小：一部约 200 字节，几百部也就几十 KB。已入库的 90 天后清掉；「不要了」的一直留着，免得检查新片时又加回来。

## 规则（`client/lib/library/wants.dart` 的 `WantsRules`，有单测）

| 规则 | 为什么 |
|---|---|
| 订阅时起点 = 订阅那天往前 60 天，只有发行日期在起点及以后的才自动进想要 | 不然第一次检查会把这位演员几百部旧片全塞进来。旧片在演员页「库外作品」里一部部手动加 |
| 不自动加：库里有的、清单里已有的（含「不要了」）、合集和活动券 | 按标题判断（`ベスト` `BEST` `総集編` `傑作選` `名作選` `コレクション` `N時間` `N人` `サイン会` `参加券`，`backend/importer/releases.py`）。合集里演员只是其中之一，活动券不是片 |
| 不知道发行日期的也加 | 宁可多提醒 |
| 番号按 `codeKey` 比（`SSIS-1` = `SSIS-001`） | 和片库同番号合并用的是同一个规则 |
| 「不要了」≠「删除记录」 | 不要了会一直记着，检查新片不再加回；删除记录后以后可能再被加回来 |
| 点封面、标题打开网页：有详情页（检查新片时来源网站给的 `url`）开详情页，手动加的开 JavDB 搜索；「…」菜单里还有 JavDB、JavBus 搜索 | 用户 2026-10-28 要的。JavDB、JavBus 的地址跟设置里「站点地址」改过的走（`wants_actions.dart` 的 `workWebLinks`）；打开用 `AppPlatform.openWeb`（不引 url_launcher：Windows 用 rundll32，Mac 用 NSWorkspace，安卓用 VIEW） |
| 红点 = 检查新片加进来、还没在想要页看过的；打开想要页就清掉 | 不接外部推送（方案 5.2）。Windows 版打开时，距上次检查超过 12 小时就自动查一次（`autoCheckNewReleases`），查到的亮红点；在想要页里手动点「检查新片」加进来的当场就算看过，不亮。自动检查出错不弹提示，问题记在订阅上 |

## 新片来源：r18.dev + jav321

用户 2026-10-28 在比较后选定（对比表见下）。`backend/importer/releases.py` 的 `R18Source`：

```
演员名 → 编号   jav321：拿这位演员在库里的一部片的番号（客户端给最近入库的 3 部）POST /search sn=番号，
               跳到片子页面，页面上有演员链接 /star/{编号}/1 和名字；名字对上（全角半角、括号里的旧名都认）就是她。
               编号就是 DMM 的演员编号，记进订阅（source_id），以后不再查。
编号 → 作品     r18.dev：GET /videos/vod/movies/list2/json?id={编号}&type=actress&page=N（公开 JSON，每页 100 部，新的在前，
               带发行日期（含预售）、日文标题、DMM 封面）。翻到早于订阅起点就停，一般 1 次请求。
r18.dev 打不开  退回 jav321 演员页 /star/{编号}/1（新的在前，没有日期），逐部打开详情页取日期，最多 30 部。
```

- 番号：r18.dev 约一半直接给 `dvd_id`，其余从 DMM 内部编号换算（`cid_to_code`：`1start00658` → START-658，`h_1234abcd00123` → ABCD-123，素人厂牌的数字前缀照 `codes.AMATEUR_PREFIX` 保留）。
- 通贩的蓝光、アウトレット版的 `dvd_id` 本身就带 DMM 的数字前缀（`88SSIS-063`、`9OFJE-588`，站点数据就是这样，2026-10-28 查过）。
  `_r18_code`：去掉前缀后和内部编号换算的一样时用换算的，这样同一部片的几个版本能合成一部；其他情况（如 `MKD-S123`，换算会错）照样信 `dvd_id`。
- 同一部片的几个版本（DVD、配信、【数量限定】版）合成一部：日期取最早的（配信版先出），标题取不带「【…】」前缀的。
- FANZA 混在作品列表里的活动券（「オンラインサイン会参加権付き」）和合集一样标出来，不自动加。
- 每次请求间隔 0.5 秒；代理和刮削共用（设置里的代理）。2026-10-28 实测：3 位演员约 6 秒。
- **覆盖范围**：只有 DMM 收录的片（S1、MOODYZ、SOD 等大厂都在）。一本道、加勒比、FC2 这类订阅不到，只能手动加番号。
- 磁力链接不抓：订阅只提醒番号，下载仍然手动（方案「全自动下载不做」）。

比较（2026-10-28 在 Mac 上经代理用普通请求实测，不带特殊 Cookie、不绕验证）：

| 来源 | 能直接打开 | 演员作品列表 | 日期 | 封面 | 范围 | 问题 |
|---|---|---|---|---|---|---|
| JavBus | ❌ 先跳年龄 / 驾驶员验证 | ✅ 每页 30 | ✅ | ❌ 防盗链 403 | 有码 + 无码 | 要一直绕验证（开发时被安全检查拦下） |
| jav321 | ✅ | ✅ 每页 48 | 列表没有 | ✅ DMM 图 | DMM 有码 | 没日期，要多开页 |
| JavLibrary / JavDB / avbase / javtrailers / javmenu | ❌ Cloudflare | — | — | — | — | 要过 Cloudflare |
| avsox | ✅ | 没细看 | — | — | 主要无码 | — |
| r18.dev | ✅ 公开 JSON | ✅ 每页 100 | ✅ 含预售 | ✅ DMM 图 | DMM 收录的 | 个人站点，可能哪天停 |
| DMM 官方 API | 要申请密钥 | ✅ | ✅ | ✅ | DMM | 申请密钥；国外能否用待测 |

r18.dev 停了以后的备选：jav321 演员页（已实现，慢）；或申请 DMM 官方 API（加一个来源类）。

## 文件

| 文件 | 职责 |
|---|---|
| `client/lib/emby/emby_client.dart` 的 `customPrefs` / `saveCustomPrefs` | 读写 Emby 的 DisplayPreferences（通用，不知道想要清单的存在） |
| `client/lib/library/wants.dart` | 数据结构（`WantsData` / `WantItem` / `Subscription` / `Release`）、规则 `WantsRules`、`WantsStore`（读写 Emby、红点数） |
| `client/lib/library/web_image.dart` | 库外作品的封面：走设置里的代理，落盘缓存（`web_images/`） |
| `client/lib/ui/wants_page.dart` | 想要页：检查新片（Windows）、手动添加、订阅管理、想要 / 已入库 / 不要了三个分组 |
| `client/lib/ui/wants_actions.dart` | `checkNewReleases`、`autoCheckNewReleases`（打开 Windows 版时，12 小时最多一次）、演员页「库外作品」对话框、共用的 `WantRow`（点番号复制，点封面、标题打开网页）、`workWebLinks` |
| `client/lib/ui/actors_page.dart` 的 `_SubscribeRow` | 演员页「订阅新片 / 已订阅」「库外作品」 |
| `client/lib/ui/import_page.dart` | 导入成功后按这批的番号标已入库（Emby 还在扫描，等不到片库里有） |
| `client/lib/backend/import_tool.dart` 的 `releases` | 写请求文件（演员名有日文，不放命令行）、读结果 |
| `backend/importer/releases.py` | 来源接口、`R18Source`（jav321 认人 + r18.dev 列表，退回 jav321）、`cid_to_code`、版本合并、合集 / 活动券判断、逐位检查（一位出错不影响别人） |
| `backend/cli.py releases --request 文件` | 命令行入口 |

## 测试

```bash
cd client && ~/flutter-sdks/flutter/bin/flutter test test/wants_test.dart        # 规则 + 假 Emby 读写
cd client && ~/flutter-sdks/flutter/bin/flutter test test/import_tool_test.dart  # 客户端 → cli.py → 假来源
cd backend && .venv/bin/python -m unittest -q tests.test_releases
```

**没验证的**：真实 Emby 4.9 上 DisplayPreferences 的读写（接口名、写回时要不要别的字段）。第一次用时订阅一位演员，换一台设备看「想要」页里订阅数对不对。

## 约定与禁止事项

- ❌ 禁止把想要清单另存到本机（`shared_preferences`、文件）。原因：别的设备看不到，两份数据还会不一致。
- ❌ 禁止在 `emby/` 里写想要清单的逻辑。`customPrefs` 只是通用的存取。
- ❌ 禁止在没得到用户同意前实现绕过网站验证、防盗链的来源（JavBus、JavDB 都是这种）。
- ❌ 禁止抓磁力链接。订阅只提醒番号。
- ✅ 改数据结构要兼容旧数据（`fromJson` 给缺省值），各设备的版本不一定一样新；真要改格式就升 `v`。
