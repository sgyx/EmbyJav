#!/usr/bin/env python3
"""回归检查：用导入的番号规则认一遍 Emby「视频」库里现有的每个文件，结果要等于 Emby 里的番号 `num`。

只读。差异写到 _survey/codes_diff.md，逐条看是规则的问题还是库里命名本身特殊。

用法（Windows，仓库根目录有 .env）：py -3 backend\\check_codes.py
"""
from __future__ import annotations

import re
import sys
from collections import Counter
from pathlib import Path, PureWindowsPath, PurePosixPath

ROOT = Path(__file__).resolve().parent.parent
sys.path[:0] = [str(ROOT / "backend"), str(ROOT / "tools")]

from common import SURVEY_DIR, load_env  # noqa: E402
from importer.codes import extract_code, parse  # noqa: E402
from survey_emby import Emby  # noqa: E402


def key(code: str) -> str:
    """比较时忽略大小写、分隔符和前导零（库里有 PRDVR-44 和 PRDVR-044 两种写法）。"""
    s = code.upper().replace("_", "-").replace(" ", "-")
    m = re.match(r"^(.*[A-Z])-?0*(\d+)$", s)
    return f"{m.group(1)}-{m.group(2)}" if m else s


def main() -> int:
    env = load_env()
    emby = Emby(env["EMBY_URL"], env["EMBY_USER"], env["EMBY_PASSWORD"])
    try:
        views = emby.get(f"/Users/{emby.user_id}/Views")["Items"]
        lib = next(v for v in views if v.get("Name") == "视频")
        items = list(emby.items(emby.user_id, ParentId=lib["Id"], Recursive="true",
                                IncludeItemTypes="Movie,Episode", Fields="ProviderIds,Path,SeriesId"))
        series_num = {
            s["Id"]: (s.get("ProviderIds") or {}).get("num")
            for s in emby.items(emby.user_id, ParentId=lib["Id"], Recursive="true",
                                IncludeItemTypes="Series", Fields="ProviderIds")
        }
    finally:
        emby.logout()

    stats = Counter()
    rows = []
    for item in items:
        num = (item.get("ProviderIds") or {}).get("num") or series_num.get(item.get("SeriesId"))
        path = item.get("Path") or ""
        if not num or not path:
            stats["Emby 里没有番号"] += 1
            continue
        p = PureWindowsPath(path) if "\\" in path else PurePosixPath(path)
        got = extract_code(p.stem) or extract_code(p.parent.name)
        if got and key(got) == key(num):
            stats["一致"] += 1
            continue
        stats["不一致" if got else "认不出"] += 1
        parsed = parse(p.stem, code=got) if got else None
        rows.append(f"| {p.parent.name}/{p.name} | {num} | {got or '—'} | {', '.join(parsed.versions) if parsed else ''} |")

    out = SURVEY_DIR / "codes_diff.md"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("\n".join([
        "# 番号规则回归检查", "",
        "、".join(f"{k} {v}" for k, v in stats.items()), "",
        "| 文件 | Emby 的 num | 规则认出的 | 版本 |", "|---|---|---|---|", *rows,
    ]) + "\n", encoding="utf-8")
    print("、".join(f"{k} {v}" for k, v in stats.items()))
    print(f"差异：{out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
