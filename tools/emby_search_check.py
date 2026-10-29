#!/usr/bin/env python3
"""排查「Emby 网页端搜不到『视频』库的片」（docs/QA_PENDING.md 2026-10-28）：只读，只发 GET，不改任何设置。

已知（2026-10-28 用接口查过）：`SearchTerm=pred` / `PRED-792` / `葵つかさ` 都是 0 条，`NameStartsWith=pred` 有 71 条，
电影库能搜到。「视频」库 `MetadataSavers: []`、`SaveLocalMetadata: false`。原因没确认，这个脚本把可能的原因分开看：
  1. 各媒体库的设置：「视频」库和能搜到的库差在哪（库类型、库选项逐项对比）。
  2. 条目本身：类型、名称、排序名、锁定字段——搜索是按什么字段匹配的。
  3. 换几种搜法：带不带类型过滤、限定在库里、/Search/Hints（网页端搜索框用的接口）、按名称开头。
     能区分「索引里根本没有这些条目」和「只是某种搜法搜不到」。

读项目根目录的 .env。用法（Windows，在仓库根目录）：
  py -3 tools\\emby_search_check.py                          默认查 PRED-792、DSVR-047
  py -3 tools\\emby_search_check.py --code ABF-017 --code MIDA-278
输出里没有令牌和 NAS 路径，可以整段贴进测试文档。docs/Quest4XVR测试.md 第 5.5 节用它。
"""
from __future__ import annotations

import argparse
import sys

from common import load_env
from survey_emby import Emby

VIDEO_LIBRARY = "视频"
#: 和搜索可能有关、值得逐项看的库选项（其余不同的也会列出来）
INTERESTING = ("MetadataSavers", "SaveLocalMetadata", "EnableRealtimeMonitor", "ExcludeFromSearch",
               "ImportMissingEpisodes", "EnableInternetProviders", "MetadataCountryCode",
               "PreferredMetadataLanguage", "ContentType")


def count(emby: Emby, **params) -> int:
    body = emby.get(f"/Users/{emby.user_id}/Items", Recursive="true", Limit=0, **params)
    return int(body.get("TotalRecordCount") or 0)


def hints(emby: Emby, term: str, **params) -> list[dict]:
    body = emby.get("/Search/Hints", UserId=emby.user_id, SearchTerm=term, Limit=50, **params)
    # 4.9.5 实测直接返回数组（2026-10-29 Windows 上跑到这里报错），老版本是 {"SearchHints": [...]}
    if isinstance(body, list):
        return body
    return (body or {}).get("SearchHints") or []


def find(emby: Emby, code: str, library_id: str) -> dict | None:
    """不靠搜索找条目：按名称开头在库里找，再按外部 ID num 对。"""
    prefix = code.split("-")[0]
    body = emby.get(f"/Users/{emby.user_id}/Items", Recursive="true", ParentId=library_id,
                    NameStartsWith=prefix, IncludeItemTypes="Movie,Series,Video",
                    Fields="ProviderIds,SortName,OriginalTitle,LockedFields,People", Limit=500)
    for item in body.get("Items") or []:
        num = ((item.get("ProviderIds") or {}).get("num") or "").upper()
        if code.upper() in (num, (item.get("Name") or "").upper()):
            return item
    return None


def main() -> int:
    parser = argparse.ArgumentParser(description="排查 Emby 搜不到「视频」库的片（只读）")
    parser.add_argument("--code", action="append", help="要拿来试的番号，可以给多次；默认 PRED-792、DSVR-047")
    args = parser.parse_args()
    codes = args.code or ["PRED-792", "DSVR-047"]

    env = load_env()
    missing = [k for k in ("EMBY_URL", "EMBY_USER", "EMBY_PASSWORD") if not env.get(k)]
    if missing:
        print(f"缺少配置：{', '.join(missing)}（仓库根目录的 .env 或 .env.txt）", file=sys.stderr)
        return 2
    emby = Emby(env["EMBY_URL"], env["EMBY_USER"], env["EMBY_PASSWORD"])
    try:
        info = emby.get("/System/Info") or {}
        print(f"Emby {info.get('Version')}\n")

        # ---- 1. 媒体库设置
        libraries = emby.get("/Library/VirtualFolders") or []
        video = next((lib for lib in libraries if lib.get("Name") == VIDEO_LIBRARY), None)
        if video is None:
            print(f"找不到名为「{VIDEO_LIBRARY}」的媒体库：{[lib.get('Name') for lib in libraries]}")
            return 1
        print("== 1. 媒体库（库类型、条目数）")
        for lib in libraries:
            lid = lib.get("ItemId")
            types = {t: count(emby, ParentId=lid, IncludeItemTypes=t) for t in ("Movie", "Series", "Episode", "Video")}
            print(f"  {lib.get('Name')}：类型 {lib.get('CollectionType') or '混合'}，"
                  + "，".join(f"{t} {n}" for t, n in types.items() if n))
        vopts = video.get("LibraryOptions") or {}
        print("\n== 1b. 「视频」库和其他库不同的库选项")
        for lib in libraries:
            if lib is video:
                continue
            opts = lib.get("LibraryOptions") or {}
            keys = sorted(k for k in set(vopts) | set(opts)
                          if vopts.get(k) != opts.get(k) and k not in ("PathInfos", "TypeOptions"))
            keys.sort(key=lambda k: k not in INTERESTING)  # 和搜索可能有关的排前面
            print(f"  对比「{lib.get('Name')}」：")
            for k in keys:
                print(f"    {k}：视频={vopts.get(k)!r}  {lib.get('Name')}={opts.get(k)!r}")

        # ---- 2、3. 拿具体的片试各种搜法
        lid = video.get("ItemId")
        print("\n== 2/3. 具体条目和各种搜法（数字是搜到几条，✓ 表示结果里有这部）")
        for code in codes:
            item = find(emby, code, lid)
            if item is None:
                print(f"  {code}：库里按名称开头也找不到，跳过")
                continue
            iid = item["Id"]
            name = item.get("Name") or ""
            print(f"  {code}：类型 {item.get('Type')}，Name={name!r}，SortName={item.get('SortName')!r}，"
                  f"OriginalTitle={(item.get('OriginalTitle') or '')[:30]!r}，锁定字段={item.get('LockedFields') or []}")
            actor = next((p.get("Name") for p in item.get("People") or [] if p.get("Type") == "Actor"), None)

            def items_search(term, **params):
                body = emby.get(f"/Users/{emby.user_id}/Items", Recursive="true", SearchTerm=term, Limit=50, **params)
                got = body.get("Items") or []
                # 4.9.5 带 SearchTerm 时 TotalRecordCount 恒为 0（2026-10-29 实测，电影库能搜到的片也是 0），按实际返回的条数算
                return f"{len(got)}{' ✓' if any(i.get('Id') == iid for i in got) else ''}"

            def hint_search(term, **params):
                got = hints(emby, term, **params)
                return f"{len(got)}{' ✓' if any((h.get('ItemId') or h.get('Id')) == iid for h in got) else ''}"

            prefix = code.split("-")[0].lower()
            rows = [
                ("Items SearchTerm=名称", items_search(name)),
                ("Items SearchTerm=名称（限 Movie,Series,Video）", items_search(name, IncludeItemTypes="Movie,Series,Video")),
                ("Items SearchTerm=名称（限在视频库）", items_search(name, ParentId=lid)),
                (f"Items SearchTerm={prefix}", items_search(prefix)),
                ("Search/Hints=名称（网页端搜索框）", hint_search(name)),
                (f"Search/Hints={prefix}", hint_search(prefix)),
                (f"Items NameStartsWith={prefix}（对照，不走搜索）",
                 str(count(emby, ParentId=lid, NameStartsWith=prefix.upper()))),
            ]
            if actor:
                rows.append((f"Search/Hints=演员 {actor}", hint_search(actor)))
            for label, result in rows:
                print(f"    {label}：{result}")

        # ---- 对照：别的库里的一部片用同样的搜法
        other = next((lib for lib in libraries if lib is not video and lib.get("CollectionType") == "movies"), None)
        if other:
            body = emby.get(f"/Users/{emby.user_id}/Items", Recursive="true", ParentId=other.get("ItemId"),
                            IncludeItemTypes="Movie", Limit=1, SortBy="DateCreated", SortOrder="Descending")
            sample = (body.get("Items") or [None])[0]
            if sample:
                n = sample.get("Name") or ""
                got = hints(emby, n)
                found = (emby.get(f"/Users/{emby.user_id}/Items", Recursive="true", SearchTerm=n, Limit=50)
                         .get("Items") or [])
                print(f"\n== 对照：「{other.get('Name')}」库的 {n!r}：Search/Hints 搜到 {len(got)} 条，"
                      f"{'有' if any((h.get('ItemId') or h.get('Id')) == sample.get('Id') for h in got) else '没有'}这部；"
                      f"Items SearchTerm 搜到 {len(found)} 条，"
                      f"{'有' if any(i.get('Id') == sample.get('Id') for i in found) else '没有'}这部")
    finally:
        emby.logout()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
