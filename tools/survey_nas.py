#!/usr/bin/env python3
"""NAS 目录摸底（只读）。

在 Mac 上把 NAS 的媒体库共享文件夹挂载好（Finder → 前往 → 连接服务器 → smb://NAS地址），
把挂载路径写进 .env 的 NAS_ROOTS（多个用英文分号分隔），例如：
  NAS_ROOTS=/Volumes/影片;/Volumes/下载

统计目录层级、扩展名、刮削附属文件（NFO、海报、剧照、演员头像、字幕）、NFO 里实际用到的字段、
下载临时文件和路径长度。只读取，不改动任何文件。

输出：
  _survey/nas_report.md       给人看的报告
  _survey/nas_samples/*.nfo   抽样的 NFO 原文（最多 5 份）

用法：python3 tools/survey_nas.py
"""
from __future__ import annotations

import os
import re
import shutil
import sys
import xml.etree.ElementTree as ET
from collections import Counter
from pathlib import Path

from common import SURVEY_DIR, file_shape, find_code, folder_shape, load_env

VIDEO = {".mp4", ".mkv", ".avi", ".wmv", ".mov", ".ts", ".m2ts", ".m4v", ".flv",
         ".rmvb", ".mpg", ".mpeg", ".webm", ".iso", ".strm", ".3gp", ".vob"}
SUBTITLE = {".srt", ".ass", ".ssa", ".vtt", ".sub", ".idx", ".sup"}
IMAGE = {".jpg", ".jpeg", ".png", ".webp", ".bmp", ".gif"}
TEMP = re.compile(r"\.(xltd|td|bt\.td|!qb|part|crdownload|tmp|downloading)$", re.I)
ART_NAMES = ("poster", "fanart", "thumb", "folder", "cover", "landscape", "banner", "clearart", "logo")
NFO_SAMPLES = 5
NFO_PARSE_LIMIT = 400


def classify_image(name: str) -> str:
    stem = Path(name).stem.lower()
    for art in ART_NAMES:
        if stem == art or stem.endswith("-" + art) or stem.endswith("_" + art) or stem.endswith("." + art):
            return art
    return "其他图片"


def survey_root(root: Path, sample_dir: Path, nfo_state: dict) -> list[str]:
    lines = [f"## {root}", ""]
    if not root.is_dir():
        return lines + ["**路径不存在或未挂载。**", ""]

    top = Counter()
    exts = Counter()
    depth = Counter()
    video_folder_shapes, video_file_shapes = Counter(), Counter()
    examples: dict[str, str] = {}
    sidecars = Counter()
    sub_suffixes = Counter()
    temp_files = []
    video_dirs = 0
    longest = ("", 0)
    no_code = []
    multi_video_dirs = []

    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if not d.startswith((".", "@", "#recycle"))]
        here = Path(dirpath)
        rel = here.relative_to(root)
        videos = [f for f in filenames if Path(f).suffix.lower() in VIDEO]
        for f in filenames:
            ext = Path(f).suffix.lower() or "（无扩展名）"
            exts[ext] += 1
            if rel.parts:
                top[rel.parts[0]] += 1
            full = str(here / f)
            if len(full) > longest[1]:
                longest = (full, len(full))
            if TEMP.search(f):
                temp_files.append(str(rel / f))
        if not videos:
            continue

        video_dirs += 1
        depth[len(rel.parts)] += 1
        if len(videos) > 1:
            multi_video_dirs.append((str(rel), sorted(videos)[:6]))
        shape = folder_shape(here.name) if rel.parts else "（根目录）"
        video_folder_shapes[shape] += 1
        examples.setdefault("folder:" + shape, str(rel))
        for v in videos:
            fs = file_shape(Path(v).stem)
            video_file_shapes[fs] += 1
            examples.setdefault("file:" + fs, str(rel / v))
            if not (find_code(v) or find_code(here.name)):
                no_code.append(str(rel / v))

        lower = [f.lower() for f in filenames]
        if any(f.endswith(".nfo") for f in lower):
            sidecars["NFO"] += 1
        for f in filenames:
            suffix = Path(f).suffix.lower()
            if suffix in IMAGE:
                sidecars["图片：" + classify_image(f)] += 1
            elif suffix in SUBTITLE:
                stem_parts = Path(f).stem.split(".")
                sub_suffixes[("." + stem_parts[-1]) if len(stem_parts) > 1 else "（与视频同名）"] += 1
        if "extrafanart" in {d.lower() for d in dirnames}:
            sidecars["extrafanart 剧照目录"] += 1
        if ".actors" in os.listdir(here):
            sidecars[".actors 演员头像目录"] += 1

        for f in filenames:
            if f.lower().endswith(".nfo") and nfo_state["parsed"] < NFO_PARSE_LIMIT:
                parse_nfo(here / f, nfo_state, sample_dir)

    lines.append(f"含视频的文件夹 {video_dirs} 个。")
    lines.append("")
    lines.append("**第一层目录（文件数）**")
    lines.append("")
    lines += [f"- `{k}`：{v}" for k, v in top.most_common(30)]
    lines.append("")
    lines.append("**视频文件夹的层级（相对根目录）**：" + "，".join(f"{k} 层 {v}" for k, v in sorted(depth.items())))
    lines.append("")
    lines.append("**视频所在文件夹的命名形态**")
    lines.append("")
    lines += [f"- {k}：{v}，例 `{examples.get('folder:' + k, '')}`" for k, v in video_folder_shapes.most_common()]
    lines.append("")
    lines.append("**视频文件名形态**")
    lines.append("")
    lines += [f"- {k}：{v}，例 `{examples.get('file:' + k, '')}`" for k, v in video_file_shapes.most_common()]
    lines.append("")
    lines.append("**一个文件夹里有多个视频（多段 / 多版本 / 未整理），前 15 个**")
    lines.append("")
    lines += [f"- `{d}`：{', '.join(v)}" for d, v in multi_video_dirs[:15]]
    lines.append(f"\n共 {len(multi_video_dirs)} 个这样的文件夹。")
    lines.append("")
    lines.append("**刮削附属文件（按含视频的文件夹计）**")
    lines.append("")
    lines += [f"- {k}：{v}" for k, v in sidecars.most_common()]
    lines.append("")
    if sub_suffixes:
        lines.append("**字幕文件名后缀**：" + "，".join(f"`{k}` {v}" for k, v in sub_suffixes.most_common()))
        lines.append("")
    lines.append("**扩展名统计（前 25）**：" + "，".join(f"`{k}` {v}" for k, v in exts.most_common(25)))
    lines.append("")
    lines.append(f"**最长路径**：{longest[1]} 个字符，`{longest[0]}`")
    lines.append("")
    if temp_files:
        lines.append(f"**下载临时文件**：{len(temp_files)} 个，例：" + "，".join(f"`{x}`" for x in temp_files[:5]))
        lines.append("")
    if no_code:
        lines.append(f"**认不出番号的视频**：{len(no_code)} 个，前 15 个：")
        lines += [f"- `{x}`" for x in no_code[:15]]
        lines.append("")
    return lines


def parse_nfo(path: Path, state: dict, sample_dir: Path) -> None:
    state["parsed"] += 1
    try:
        tree = ET.parse(path)
    except (ET.ParseError, OSError):
        state["broken"] += 1
        return
    root = tree.getroot()
    state["roots"][root.tag] += 1
    for child in root:
        state["tags"][child.tag] += 1
        if child.tag == "uniqueid":
            state["uniqueid"][child.get("type") or "（无 type）"] += 1
    if state["copied"] < NFO_SAMPLES:
        state["copied"] += 1
        shutil.copyfile(path, sample_dir / f"sample_{state['copied']}_{path.name}")


def main() -> int:
    env = load_env()
    roots = [r.strip() for r in env.get("NAS_ROOTS", "").split(";") if r.strip()]
    if not roots:
        print("缺少配置 NAS_ROOTS。请参考 .env.example，把 NAS 共享文件夹在 Mac 上的挂载路径写进 .env。",
              file=sys.stderr)
        return 2

    sample_dir = SURVEY_DIR / "nas_samples"
    sample_dir.mkdir(parents=True, exist_ok=True)
    nfo_state = {"parsed": 0, "broken": 0, "copied": 0,
                 "roots": Counter(), "tags": Counter(), "uniqueid": Counter()}

    lines = ["# NAS 目录摸底报告", ""]
    for root in roots:
        print(f"正在遍历：{root} …（网络挂载可能需要几分钟）")
        lines += survey_root(Path(root), sample_dir, nfo_state)

    lines.append("## NFO 字段")
    lines.append("")
    lines.append(f"解析 {nfo_state['parsed']} 份，损坏 {nfo_state['broken']} 份。"
                 f"根元素：{dict(nfo_state['roots'])}")
    lines.append("")
    lines.append("用到的字段（出现次数）：" + "，".join(f"`{k}` {v}" for k, v in nfo_state["tags"].most_common()))
    if nfo_state["uniqueid"]:
        lines.append("")
        lines.append("`uniqueid` 的 type：" + "，".join(f"`{k}` {v}" for k, v in nfo_state["uniqueid"].most_common()))
    lines.append("")

    report = SURVEY_DIR / "nas_report.md"
    report.write_text("\n".join(lines), encoding="utf-8")
    print(f"完成：{report}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
