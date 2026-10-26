#!/usr/bin/env python3
"""Emby 片库摸底（只读）。

用 .env 里的管理员账号登录，只调用 GET 接口（登录除外），统计媒体库设置、命名形态、
元数据覆盖、多段与多版本、VR 剧集结构，以及每个用户的观看记录分布。

输出：
  _survey/emby_report.md    给人看的报告
  _survey/emby_raw/*.json   原始数据（媒体库设置、样例条目），用于细化字段约定

用法：python3 tools/survey_emby.py
"""
from __future__ import annotations

import json
import sys
import urllib.error
import urllib.parse
import urllib.request
import uuid
from collections import Counter, defaultdict
from pathlib import PurePosixPath, PureWindowsPath

from common import SURVEY_DIR, file_shape, find_code, folder_shape, load_env

CLIENT = 'Emby Client="localemby-survey", Device="survey", DeviceId="{device}", Version="0.1"'
PAGE = 500
VIDEO_TYPES = "Movie,Episode,Video,MusicVideo"
FIELDS = ",".join([
    "Path", "ProviderIds", "Genres", "Tags", "Studios", "People", "MediaSources",
    "PremiereDate", "ProductionYear", "OriginalTitle", "SortName", "Overview",
    "DateCreated", "ParentId", "SeriesName", "PartCount", "TagItems",
])


class Emby:
    def __init__(self, base: str, username: str, password: str):
        self.base = base.rstrip("/")
        if not self.base.endswith("/emby"):
            self.base += "/emby"
        self.auth = CLIENT.format(device=uuid.uuid4().hex)
        self.token = ""
        body = self._request("POST", "/Users/AuthenticateByName",
                             {"Username": username, "Pw": password})
        self.token = body["AccessToken"]
        self.user_id = body["User"]["Id"]

    def _request(self, method: str, path: str, payload: dict | None = None, params=None):
        url = self.base + path
        if params:
            url += "?" + urllib.parse.urlencode(params)
        headers = {"X-Emby-Authorization": self.auth, "Accept": "application/json"}
        if self.token:
            headers["X-Emby-Token"] = self.token
        data = None
        if payload is not None:
            data = json.dumps(payload).encode()
            headers["Content-Type"] = "application/json"
        request = urllib.request.Request(url, data=data, headers=headers, method=method)
        with urllib.request.urlopen(request, timeout=60) as response:
            raw = response.read()
        return json.loads(raw) if raw else None

    def get(self, path: str, **params):
        return self._request("GET", path, params=params)

    def items(self, user_id: str, **params):
        """分页取完 /Users/{id}/Items 的全部结果。"""
        start = 0
        while True:
            page = self.get(f"/Users/{user_id}/Items", StartIndex=start, Limit=PAGE, **params)
            batch = page.get("Items", [])
            yield from batch
            start += len(batch)
            if not batch or start >= page.get("TotalRecordCount", 0):
                break

    def logout(self):
        try:
            self._request("POST", "/Sessions/Logout")
        except Exception:
            pass


def split_path(path: str):
    """Emby 返回的路径可能是 /volume1/... 也可能是 Windows/UNC 形式。"""
    return PureWindowsPath(path) if ("\\" in path or ":" in path[:3]) else PurePosixPath(path)


def relative_parts(path: str, locations: list[str]) -> tuple[str, ...]:
    p = split_path(path)
    for location in locations:
        loc = split_path(location)
        try:
            return p.relative_to(loc).parts
        except ValueError:
            continue
    return p.parts


def pct(n: int, total: int) -> str:
    return f"{n}（{n * 100 // total}%）" if total else "0"


def table(headers: list[str], rows: list[list]) -> list[str]:
    out = ["| " + " | ".join(headers) + " |", "|" + "---|" * len(headers)]
    out += ["| " + " | ".join(str(c).replace("|", "\\|") for c in row) + " |" for row in rows]
    return out + [""]


def normalise_tags(items: list[dict]) -> None:
    """Emby 4.8 起标签放在 TagItems（[{Name, Id}]），旧版本是 Tags（字符串列表）。"""
    for i in items:
        if not i.get("Tags") and i.get("TagItems"):
            i["Tags"] = [t.get("Name") for t in i["TagItems"]]


def has_actor(item: dict) -> bool:
    return any(p.get("Type") == "Actor" for p in item.get("People") or [])


def coverage_lines(items: list[dict]) -> list[str]:
    normalise_tags(items)
    total = len(items)

    def has(key):
        return sum(1 for i in items if i.get(key))

    provider_keys = Counter(k for i in items for k in (i.get("ProviderIds") or {}))
    primary = sum(1 for i in items if (i.get("ImageTags") or {}).get("Primary"))
    backdrop = sum(1 for i in items if i.get("BackdropImageTags"))
    lines = [f"共 {total} 个条目。", ""]
    lines += table(["字段", "有值的条目"], [
        ["演员（People/Actor）", pct(sum(map(has_actor, items)), total)],
        ["厂牌/片商（Studios）", pct(has("Studios"), total)],
        ["类型（Genres）", pct(has("Genres"), total)],
        ["标签（Tags）", pct(has("Tags"), total)],
        ["发行日期（PremiereDate）", pct(has("PremiereDate"), total)],
        ["原标题（OriginalTitle）", pct(has("OriginalTitle"), total)],
        ["简介（Overview）", pct(has("Overview"), total)],
        ["海报（Primary）", pct(primary, total)],
        ["背景图（Backdrop）", pct(backdrop, total)],
    ])
    if provider_keys:
        lines.append("外部 ID（ProviderIds）：" + "，".join(f"`{k}` {v}" for k, v in provider_keys.most_common()))
        lines.append("")
    tag_counter = Counter(t for i in items for t in i.get("Tags") or [])
    if tag_counter:
        lines.append("最常见的标签：" + "，".join(f"{k}({v})" for k, v in tag_counter.most_common(20)))
        lines.append("")
    return lines


def series_lines(emby: "Emby", parent: str, locations: list[str], episodes: list[dict]) -> list[str]:
    """多段片（剧集结构）：剧集层的信息是否完整，客户端要把剧集当成一部作品来读。"""
    lines = ["### 多段片（剧集结构）", ""]
    by_series = defaultdict(list)
    for ep in episodes:
        by_series[ep.get("SeriesId") or ep.get("SeriesName") or "?"].append(ep)
    lines.append(f"分集 {len(episodes)} 个，属于 {len(by_series)} 部剧集；"
                 f"每部的分集数分布：{dict(sorted(Counter(len(v) for v in by_series.values()).items()))}")
    lines.append("")

    series = list(emby.items(emby.user_id, ParentId=parent, Recursive="true",
                             IncludeItemTypes="Series", Fields=FIELDS))
    if not series:
        return lines + ["没有取到剧集条目。", ""]
    lines.append("**剧集层的元数据覆盖**（客户端的作品信息取自这一层）")
    lines.append("")
    lines += coverage_lines(series)

    seasons_per_series = Counter(ep.get("SeriesId") for ep in episodes if ep.get("ParentIndexNumber") not in (None, 1))
    if seasons_per_series:
        lines.append(f"有 {len(seasons_per_series)} 部剧集的分集不在第 1 季，需要留意。")
        lines.append("")

    def code_of(item):
        return (item.get("ProviderIds") or {}).get("num") or find_code(item.get("Name") or "") or ""

    vr = [x for x in series if "VR" in code_of(x).upper().split("-")[0]]
    lines.append(f"番号前缀含 VR 的剧集：{len(vr)} 部；其余 {len(series) - len(vr)} 部按普通多段片处理。")
    lines.append("")
    others = sorted({code_of(x) or x.get("Name") for x in series} - {code_of(x) or x.get("Name") for x in vr})
    if others:
        lines.append("前缀不含 VR 的剧集（前 40 个，请确认里面有没有其实是 VR 的）：" + "，".join(f"`{c}`" for c in others[:40]))
        lines.append("")

    missing = [x for x in series if not has_actor(x) or not (x.get("ProviderIds") or {}).get("num")
               or not (x.get("ImageTags") or {}).get("Primary")]
    lines.append(f"缺演员、番号或海报的剧集：{len(missing)} 部")
    for x in missing[:20]:
        flags = [name for name, ok in (("演员", has_actor(x)), ("番号", (x.get("ProviderIds") or {}).get("num")),
                                       ("海报", (x.get("ImageTags") or {}).get("Primary"))) if not ok]
        path = "/".join(relative_parts(x.get("Path") or "", locations)[-1:])
        lines.append(f"- `{x.get('Name')}`（`{path}`）缺：{'、'.join(flags)}")
    lines.append("")
    return lines


def survey_library(emby: Emby, lib: dict, users: list[dict], raw_dir) -> list[str]:
    name = lib.get("Name")
    locations = lib.get("Locations", [])
    parent = lib.get("ItemId")
    lines = [f"## 媒体库：{name}", ""]
    lines.append(f"- 类型：`{lib.get('CollectionType') or '混合'}`")
    lines.append(f"- 路径：{', '.join(f'`{x}`' for x in locations)}")

    options = lib.get("LibraryOptions", {})
    lines.append(f"- 保存本地元数据（SaveLocalMetadata）：`{options.get('SaveLocalMetadata')}`")
    lines.append(f"- 元数据写回（MetadataSavers）：`{options.get('MetadataSavers')}`")
    lines.append(f"- 实时监控（EnableRealtimeMonitor）：`{options.get('EnableRealtimeMonitor')}`")
    for type_option in options.get("TypeOptions", []):
        lines.append(
            f"- {type_option.get('Type')} 在线元数据：`{type_option.get('MetadataFetchers')}`，"
            f"在线图片：`{type_option.get('ImageFetchers')}`")
    lines.append("")

    items = list(emby.items(emby.user_id, ParentId=parent, Recursive="true",
                            IncludeItemTypes=VIDEO_TYPES, Fields=FIELDS))
    total = len(items)
    type_counts = Counter(i.get("Type") for i in items)
    lines.append(f"视频条目 {total} 个：" + "，".join(f"{k} {v}" for k, v in type_counts.most_common()))
    lines.append("")
    if not total:
        return lines

    (raw_dir / f"items_sample_{parent}.json").write_text(
        json.dumps(items[:8], ensure_ascii=False, indent=2), encoding="utf-8")

    # 命名形态
    depth = Counter()
    parent_shapes, grand_shapes, file_shapes = Counter(), Counter(), Counter()
    shape_examples: dict[str, str] = {}
    no_code = []
    by_code = defaultdict(list)
    for item in items:
        path = item.get("Path") or ""
        parts = relative_parts(path, locations)
        depth[len(parts)] += 1
        stem = split_path(path).stem
        fs = file_shape(stem)
        file_shapes[fs] += 1
        shape_examples.setdefault("file:" + fs, "/".join(parts[-3:]))
        if len(parts) >= 2:
            ps = folder_shape(parts[-2])
            parent_shapes[ps] += 1
            shape_examples.setdefault("parent:" + ps, "/".join(parts[-3:]))
        if len(parts) >= 3:
            gs = folder_shape(parts[-3])
            grand_shapes[gs] += 1
            shape_examples.setdefault("grand:" + gs, "/".join(parts[-3:]))
        code = find_code(stem) or next(
            (c for c in (find_code(p) for p in reversed(parts[:-1][-2:])) if c), None)
        if code:
            by_code[code.replace("_", "-")].append(item)
        else:
            no_code.append("/".join(parts[-2:]))

    lines.append("### 目录与命名")
    lines.append("")
    lines += table(["相对媒体库的层级", "条目数"], [[k, v] for k, v in sorted(depth.items())])
    for title, counter, key in (("所在文件夹", parent_shapes, "parent:"),
                                ("上上级文件夹", grand_shapes, "grand:"),
                                ("文件名", file_shapes, "file:")):
        lines.append(f"**{title}形态**")
        lines.append("")
        lines += table(["形态", "条目数", "示例"],
                       [[k, v, f"`{shape_examples.get(key + k, '')}`"] for k, v in counter.most_common()])
    lines.append(f"能从文件名或所在文件夹认出番号：{pct(total - len(no_code), total)}")
    if no_code:
        lines.append("")
        lines.append("认不出番号的样例（最多 15 个）：")
        lines += [f"- `{x}`" for x in no_code[:15]]
    lines.append("")

    # 多段、多版本、重复
    multi_source = [i for i in items if len(i.get("MediaSources") or []) > 1]
    part_count = [i for i in items if (i.get("PartCount") or 0) > 1]
    dup_codes = {c: v for c, v in by_code.items() if len(v) > 1}
    lines.append("### 多段、多版本、同番号多条目")
    lines.append("")
    lines.append(f"- 一个条目有多个媒体源（Emby 识别成多版本）：{len(multi_source)}")
    lines.append(f"- 一个条目有多个分段（PartCount > 1）：{len(part_count)}")
    lines.append(f"- 同一番号对应多个条目：{len(dup_codes)} 个番号")
    for code, group in list(dup_codes.items())[:10]:
        names = "；".join("/".join(relative_parts(i.get("Path") or "", locations)[-2:]) for i in group[:4])
        lines.append(f"  - `{code}` × {len(group)}：`{names}`")
    for item in (multi_source + part_count)[:5]:
        sources = [split_path(s.get("Path") or "").name for s in item.get("MediaSources") or []]
        lines.append(f"  - 多源/分段样例 `{item.get('Name')}`：{sources}")
    lines.append("")

    # 元数据覆盖：分集本身不带资料（信息在剧集层），所以影片和剧集分开统计
    movies = [i for i in items if i.get("Type") != "Episode"]
    if movies:
        lines.append("### 元数据覆盖：单文件影片")
        lines.append("")
        lines += coverage_lines(movies)

    episodes = [i for i in items if i.get("Type") == "Episode"]
    if episodes:
        lines += series_lines(emby, parent, locations, episodes)

    # 每个用户的观看记录
    lines.append("### 观看记录（按用户）")
    lines.append("")
    rows = []
    for user in users:
        played = in_progress = favorite = 0
        for item in emby.items(user["Id"], ParentId=parent, Recursive="true",
                               IncludeItemTypes=VIDEO_TYPES, Fields="UserData"):
            data = item.get("UserData") or {}
            played += bool(data.get("Played"))
            in_progress += bool(data.get("PlaybackPositionTicks")) and not data.get("Played")
            favorite += bool(data.get("IsFavorite"))
        rows.append([user["Name"], played, in_progress, favorite])
    lines += table(["用户", "已看", "看到一半", "收藏"], rows)
    return lines


def main() -> int:
    env = load_env()
    missing = [k for k in ("EMBY_URL", "EMBY_USER", "EMBY_PASSWORD") if not env.get(k)]
    if missing:
        print(f"缺少配置：{', '.join(missing)}。请参考 .env.example 在项目根目录建 .env。", file=sys.stderr)
        return 2

    try:
        emby = Emby(env["EMBY_URL"], env["EMBY_USER"], env["EMBY_PASSWORD"])
    except urllib.error.HTTPError as exc:
        print(f"登录失败：HTTP {exc.code}，请检查账号密码。", file=sys.stderr)
        return 1
    except urllib.error.URLError as exc:
        print(f"连不上 Emby：{exc.reason}，请检查 EMBY_URL。", file=sys.stderr)
        return 1

    raw_dir = SURVEY_DIR / "emby_raw"
    raw_dir.mkdir(parents=True, exist_ok=True)
    try:
        info = emby.get("/System/Info")
        users = emby.get("/Users")
        libraries = emby.get("/Library/VirtualFolders")
        (raw_dir / "libraries.json").write_text(
            json.dumps(libraries, ensure_ascii=False, indent=2), encoding="utf-8")

        counts = {}
        for endpoint in ("Persons", "Studios", "Genres", "Tags"):
            try:
                counts[endpoint] = emby.get(f"/{endpoint}", Limit=1, Recursive="true").get("TotalRecordCount")
            except urllib.error.HTTPError:
                counts[endpoint] = "接口不可用"

        lines = ["# Emby 片库摸底报告", ""]
        lines.append(f"- 服务器：{info.get('ServerName')}，版本 {info.get('Version')}，"
                     f"系统 {info.get('OperatingSystemDisplayName') or info.get('OperatingSystem')}")
        lines.append("- 用户：" + "，".join(
            f"{u['Name']}{'（管理员）' if (u.get('Policy') or {}).get('IsAdministrator') else ''}"
            for u in users))
        lines.append("- 全库计数：" + "，".join(f"{k} {v}" for k, v in counts.items()))
        lines.append(f"- 媒体库：{len(libraries)} 个")
        lines.append("")
        for lib in libraries:
            print(f"正在统计媒体库：{lib.get('Name')} …")
            lines += survey_library(emby, lib, users, raw_dir)
    finally:
        emby.logout()

    report = SURVEY_DIR / "emby_report.md"
    report.write_text("\n".join(lines), encoding="utf-8")
    print(f"完成：{report}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
