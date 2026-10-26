#!/usr/bin/env python3
"""在 Emby 里按路径或名称查条目（只读）。

Emby 的搜索只看显示名称，名称被 NFO 改掉后就搜不到了；这里直接比对文件路径，
能看到条目现在叫什么、是什么类型、读到了哪些资料。

用法：py -3 tools\\emby_find.py dsvr-047
"""
from __future__ import annotations

import sys

from common import load_env
from survey_emby import FIELDS, Emby

TYPES = "Series,Season,Episode,Movie,Video"


def main() -> int:
    if len(sys.argv) < 2:
        print("用法：py -3 tools\\emby_find.py 关键词（番号或文件夹名）", file=sys.stderr)
        return 2
    keyword = sys.argv[1].casefold()
    env = load_env()
    emby = Emby(env["EMBY_URL"], env["EMBY_USER"], env["EMBY_PASSWORD"])
    found = 0
    try:
        for item in emby.items(emby.user_id, Recursive="true", IncludeItemTypes=TYPES, Fields=FIELDS):
            path = item.get("Path") or ""
            if keyword not in path.casefold() and keyword not in (item.get("Name") or "").casefold():
                continue
            found += 1
            actors = [p.get("Name") for p in item.get("People") or [] if p.get("Type") == "Actor"]
            tags = [t.get("Name") for t in item.get("TagItems") or []] or item.get("Tags") or []
            print(f"\n[{item.get('Type')}] 名称：{item.get('Name')}")
            print(f"  路径：{path}")
            print(f"  原标题：{item.get('OriginalTitle') or '无'}")
            print(f"  外部 ID：{item.get('ProviderIds') or '无'}")
            print(f"  演员：{'、'.join(actors) or '无'}")
            print(f"  厂牌：{'、'.join(s.get('Name') for s in item.get('Studios') or []) or '无'}")
            print(f"  标签：{'、'.join(tags[:10]) or '无'}")
            if item.get("Type") == "Episode":
                print(f"  所属剧集：{item.get('SeriesName')}")
    finally:
        emby.logout()
    print(f"\n共找到 {found} 个条目。" if found else "\n没有找到。Emby 里可能还没有这个路径，或者媒体库还在扫描。")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
