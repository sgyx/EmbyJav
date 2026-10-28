#!/usr/bin/env python3
"""对真实 Emby 自检客户端新功能要用的接口（2026-10-28 加的功能，在假 Emby 上测过，真实 Emby 没试过）。

只读，唯一会写的是一份测试用的显示偏好（Id = embyjav-selftest），不碰想要清单、演员头像、片库。
读项目根目录的 .env（EMBY_URL / EMBY_USER / EMBY_PASSWORD），和其他摸底脚本一样。

用法（Windows）：py -3 tools\\check_emby_features.py
每项打印「通过 / 失败 / 提示」，有失败时退出码 1。夜间测试文档 docs/Windows夜间测试.md 第 3 步用它。
"""
from __future__ import annotations

import json
import sys
import time
import urllib.error

from common import load_env
from survey_emby import Emby

PREFS_CLIENT = "embyjav"
SELFTEST_ID = "embyjav-selftest"
WANTS_ID = "embyjav-wants"

results: list[tuple[str, str, str]] = []


def record(status: str, name: str, detail: str = "") -> None:
    results.append((status, name, detail))
    print(f"[{status}] {name}{'：' + detail if detail else ''}", flush=True)


def prefs(emby: Emby, pid: str) -> dict:
    return emby._request("GET", f"/DisplayPreferences/{pid}",
                         params={"UserId": emby.user_id, "Client": PREFS_CLIENT}) or {}


def main() -> int:
    env = load_env()
    emby = Emby(env["EMBY_URL"], env["EMBY_USER"], env["EMBY_PASSWORD"])
    try:
        record("通过", "登录", f"用户 {env['EMBY_USER']}")

        # 1. 管理员：补头像、让 Emby 扫描片库都要
        user = emby.get(f"/Users/{emby.user_id}")
        admin = bool((user.get("Policy") or {}).get("IsAdministrator"))
        record("通过" if admin else "失败", "当前账号是管理员",
               "" if admin else "补演员头像、导入后让 Emby 扫描都会失败")

        # 2. 想要清单的存储：DisplayPreferences 读 → 写 → 再读
        try:
            before = prefs(emby, SELFTEST_ID)
            token = f"selftest-{int(time.time())}"
            body = {**before, "Id": SELFTEST_ID, "Client": PREFS_CLIENT,
                    "CustomPrefs": {"data": json.dumps({"token": token}, ensure_ascii=False)}}
            emby._request("POST", f"/DisplayPreferences/{SELFTEST_ID}", body,
                          params={"UserId": emby.user_id, "Client": PREFS_CLIENT})
            after = prefs(emby, SELFTEST_ID)
            got = json.loads((after.get("CustomPrefs") or {}).get("data") or "{}").get("token")
            record("通过" if got == token else "失败", "想要清单能存进 Emby（DisplayPreferences 读写）",
                   "" if got == token else f"写进去的是 {token}，读回来的是 {got!r}；返回 {json.dumps(after, ensure_ascii=False)[:300]}")
        except urllib.error.HTTPError as e:
            record("失败", "想要清单能存进 Emby（DisplayPreferences 读写）", f"Emby 返回 {e.code}")

        # 3. 现有的想要清单（只读，给测试的人看现在是什么状态）
        try:
            raw = (prefs(emby, WANTS_ID).get("CustomPrefs") or {}).get("data")
            if raw:
                d = json.loads(raw)
                record("提示", "Emby 里的想要清单",
                       f"{len(d.get('items') or [])} 部，订阅 {len(d.get('subs') or [])} 位：" +
                       "、".join(s.get("name", "") for s in d.get("subs") or []))
            else:
                record("提示", "Emby 里的想要清单", "还是空的")
        except Exception as e:  # 只是提示，不算失败
            record("提示", "Emby 里的想要清单", f"读不到：{e}")

        # 4. 演员头像接口：找一位有头像的演员，看能不能查到图片存在哪
        views = emby.get(f"/Users/{emby.user_id}/Views").get("Items", [])
        library = next((v for v in views if v.get("Name") == "视频"), views[0] if views else None)
        if library is None:
            record("失败", "找媒体库", "Emby 里没有媒体库")
        else:
            page = emby.get(f"/Users/{emby.user_id}/Items", ParentId=library["Id"], Recursive="true",
                            IncludeItemTypes="Movie", Fields="People", Limit=50)
            person = next((p for i in page.get("Items", []) for p in i.get("People") or []
                           if p.get("Type") == "Actor" and p.get("PrimaryImageTag")), None)
            if person is None:
                record("提示", "演员头像接口", "前 50 部里没找到有头像的演员，跳过")
            else:
                infos = emby.get(f"/Items/{person['Id']}/Images") or []
                primary = next((x for x in infos if x.get("ImageType") == "Primary"), None)
                record("通过" if primary else "失败", "演员头像接口（查头像存在哪）",
                       f"{person.get('Name')}：{(primary or {}).get('Path', '没有 Primary')}")
    finally:
        emby.logout()

    failed = [r for r in results if r[0] == "失败"]
    print(f"\n共 {len(results)} 项，失败 {len(failed)} 项")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
