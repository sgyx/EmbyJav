# 摸底脚本与 Windows 运行方式

> 类别：tools · 更新：2026-10-26 · 状态：已用于三次摸底

所有脚本都在 **Windows 常开主机**上运行（那里能直接访问 NAS 的 `Z:` 和 Emby），只用 Python 标准库。
Mac 上写代码、打包，Windows 上运行，结果再拿回 Mac 分析。

## 一图流

```
Mac：改 tools/ → 打包 localemby-survey.zip（tools/ + run_survey.bat + .env.example）
        ↓ 用户拷到 Windows（Z:\项目\localemby-survey）
Windows：复制 .env.example → .env 填写 → 双击 run_survey.bat 或 py -3 tools\xxx.py
        ↓ 结果在 _survey\
Mac：用户把 _survey 打包发回 → 解压到 _survey_in*/ 分析 → 结论写进 docs/方案.md
```

## 脚本一览

| 脚本 | 做什么 | 会不会改东西 |
|------|--------|-------------|
| `tools/survey_emby.py` | 登录 Emby，统计媒体库设置、命名形态、元数据覆盖率、多段与多版本、观看记录分布。输出 `_survey/emby_report.md` + `_survey/emby_raw/*.json` | 只读（只发 GET，登录除外） |
| `tools/survey_nas.py` | 遍历 `NAS_ROOTS`，统计目录层级、扩展名、刮削附属文件、NFO 字段、下载临时文件、路径长度。输出 `_survey/nas_report.md` + 抽样 NFO | 只读 |
| `tools/emby_find.py` | 按路径或名称找 Emby 条目，打印类型、外部 ID、演员、厂牌、标签 | 只读 |
| `tools/series_nfo.py` | 多段片补 `tvshow.nfo`，见 `docs/tools/series_nfo.md` | **默认预览，`--apply` 才写** |
| `tools/gfriends_avatars.py` | 演员头像覆盖率统计，缺的和外链坏的用 Gfriends 补，见 `docs/tools/gfriends_avatars.md`。需要能访问 GitHub | **默认只读，`--apply` 才上传到 Emby** |
| `tools/check_emby_features.py` | 对真实 Emby 自检新功能要用的接口：管理员、想要清单的存储（DisplayPreferences 读写）、演员头像接口。见 `docs/Windows夜间测试.md` 4.1 | 只读，唯一写的是测试用的显示偏好 `embyjav-selftest` |
| `tools/make_test_sandbox.py` | 在 NAS 上搭测试用的下载文件夹 + 片库（假视频、真番号）和给导入工具用的设置，`--reset` 整个删掉（只认自己建的）。见 `docs/Windows夜间测试.md` 4.2 | 只在指定的测试目录里建文件 |
| `tools/quest_test.py` | 为一部片生成 Quest 测试用的播放地址、DeoVR JSON / 片单和 adb 命令（DeoVR、Skybox、4XVR），可开临时文件服务。见 `docs/Quest测试流程.md`、`docs/Quest4XVR测试.md` | 只读 Emby；生成的 `_quest_test/` 里有令牌，不提交 |
| `tools/emby_progress.py` | 查一部作品每段的已看 / 播放位置，或现在的播放会话（`--watch` 定时刷新）：判断别的播放器有没有把进度报回 Emby。见 `docs/Quest4XVR测试.md` | 只读，用完自己退出登录 |
| `tools/emby_search_check.py` | 排查 Emby 网页端搜不到「视频」库的片：各库类型和库选项对比、具体条目的名称和锁定字段、几种搜法的结果。见 `docs/Quest4XVR测试.md` 5.5 | 只读（只发 GET），用完自己退出登录；输出不含令牌和 NAS 路径 |
| `tools/common.py` | 读 `.env`、宽松的番号正则 `CODE_RE`、文件夹 / 文件命名形态分类 | — |
| `run_survey.bat` | 找 Python（先 `py -3` 再 `python`），依次跑两个摸底脚本 | — |
| `tools/check_docs.py` | 知识库自检，在 Mac 上跑，**不打进**给 Windows 的 zip | 只读 |

`emby_find.py` 存在的原因：Emby 搜索只看显示名称，名称被 NFO 改掉或索引没更新时搜不到，按路径比对一定能找到。

## 配置（`.env`）

| 键 | 含义 |
|----|------|
| `EMBY_URL` | Emby 地址，如 `http://192.168.1.10:8096`（带不带 `/emby` 都行） |
| `EMBY_USER` / `EMBY_PASSWORD` | 管理员账号（要读用户和媒体库设置） |
| `NAS_ROOTS` | 媒体库共享文件夹路径，多个用英文分号分隔 |

`common.load_env()` 兼容 Windows 记事本的各种存法：文件名 `.env` 或 `.env.txt`、带 BOM、GBK 编码；同名环境变量优先。

## 自测

`_scratch/mock_emby.py` 是本地假 Emby（不提交），用来在 Mac 上跑通 `survey_emby.py` 的代码路径。
真实数据只在 Windows 上有，Mac 上**无法**对真实片库验证。

## 怎么改 / 怎么新增

**加一个新脚本：**

1. 放在 `tools/`，开头 docstring 写清：做什么、会不会改文件、输出在哪、Windows 上的用法（`py -3 tools\\xxx.py`）。
2. 需要 Emby 就复用 `survey_emby.Emby`，需要配置就用 `common.load_env()`。
3. 会改文件的，必须遵守「默认预览 / `--apply` / 先备份 / `--rollback`」（`docs/conventions/code_style.md`）。
4. 重新打包 `localemby-survey.zip`，告诉用户在 Windows 上的完整操作步骤（用户在 Windows 上双击 `JavSP.exe`、用 PowerShell 运行脚本）。

**改番号正则：** `common.CODE_RE` 只用于摸底统计，**不是**正式的导入识别规则。正式规则在 P2 合并用户的重命名脚本和 peach 的规则后另写，并配测试用例。

## 约定与禁止事项

- ❌ 禁止让摸底脚本写 NAS 或改 Emby 设置。原因：摸底的前提是「跑了不会出事」，用户才敢直接在生产片库上跑。
- ❌ 禁止把 `_survey_in*/` 里的内容提交或贴进文档原样引用。原因：含真实片库路径和片名，属于个人数据；文档里只写统计结论。
- ✅ 输出给人看的报告用 Markdown 表格，原始数据另存 JSON，方便之后细化字段约定。

## 已知风险 / 待确认

见 `docs/QA_PENDING.md`。
