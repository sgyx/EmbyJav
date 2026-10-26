#!/usr/bin/env python3
"""给多段片（剧集结构）补剧集层的 tvshow.nfo。

背景：多段片文件夹里的分段 NFO 和 tvshow.nfo 基本都是没有演员、没有番号的空壳，
Emby 里这些片因此没有资料。资料只能重新刮削。

做法分三步，全程**不碰视频文件、不改分段 NFO**，观看进度不受影响：

1. 准备刮削（--prepare-scrape 目录）：为每部缺资料的多段片在本机目录里建一个 0 字节的
   占位文件 `{番号}.mp4`。JavSP 只对这些占位文件刮削，真实视频完全不参与。
2. 用 JavSP 刮削占位目录（命令见 docs，或运行 --prepare-scrape 后屏幕上的提示）。
3. 生成 tvshow.nfo（--scraped 刮削输出目录）：按番号找到刮削出的 NFO，转换成 tvshow.nfo
   放进对应的多段片文件夹。已有的空壳 tvshow.nfo 先备份再替换。
   分段 NFO 本身有资料的（少数），直接用分段 NFO，不需要刮削。

默认只预览，--apply 执行，--rollback 还原。
备份和执行记录：媒体库根目录的上一级 `_localemby_backup/series_nfo/{文件夹名}/`。

用法（Windows，在 localemby-survey 文件夹里运行）：
  py -3 tools\\series_nfo.py --root "Z:\\视频" --prepare-scrape _scrape
  （运行 JavSP，见屏幕提示）
  py -3 tools\\series_nfo.py --root "Z:\\视频" --scraped _scrape\\output              预览
  py -3 tools\\series_nfo.py "Z:\\视频\\dsvr-047" --scraped _scrape\\output --apply    先试一部
  py -3 tools\\series_nfo.py "Z:\\视频\\dsvr-047" --rollback                          还原
"""
from __future__ import annotations

import argparse
import json
import re
import shutil
import sys
import xml.etree.ElementTree as ET
from collections import Counter
from pathlib import Path

VIDEO = {".mp4", ".mkv", ".avi", ".wmv", ".mov", ".ts", ".m2ts", ".m4v", ".flv", ".rmvb", ".mpg", ".webm"}
EPISODE = re.compile(r"^(?P<code>.+?)[\s._-]+S\d{1,2}E(?P<ep>\d{1,3})(?![0-9])", re.I)
CODE = re.compile(r"(?<![A-Z0-9])(\d{0,4}[A-Z]{2,10}-\d{2,6})(?![0-9])", re.I)
MANIFEST = "manifest.json"
# 分集、文件技术信息这类字段不属于剧集层
DROP = {"season", "episode", "displayseason", "displayepisode", "showtitle", "fileinfo", "aired"}
REPORT = Path(__file__).resolve().parent.parent / "_survey" / "series_nfo_preview.txt"


def backup_dir(folder: Path) -> Path:
    return folder.parent.parent / "_localemby_backup" / "series_nfo" / folder.name


def parse(path: Path) -> ET.Element | None:
    try:
        return ET.parse(path).getroot()
    except (ET.ParseError, OSError):
        return None


def nfo_code(root: ET.Element) -> str:
    return (root.findtext("uniqueid[@type='num']") or root.findtext("num") or "").strip().upper()


def has_data(root: ET.Element | None) -> bool:
    """有演员或番号才算有资料；只有标题、时长的是空壳。"""
    return root is not None and (root.find("actor") is not None or bool(nfo_code(root)))


def code_key(code: str) -> str:
    """比较用的番号：忽略数字部分的前导零（`PRDVR-44` 与 `PRDVR-044` 是同一部）。"""
    match = re.fullmatch(r"(.*?)-0*(\d+)", code.strip().upper())
    return f"{match.group(1)}-{match.group(2)}" if match else code.strip().upper()


def folder_code(folder: Path) -> str:
    match = CODE.search(folder.name)
    return match.group(1).upper() if match else folder.name.upper()


def scraped_index(directory: Path | None) -> dict[str, Path]:
    """刮削输出目录里的 NFO，按番号索引。"""
    index: dict[str, Path] = {}
    if directory is None:
        return index
    for nfo in directory.rglob("*.nfo"):
        root = parse(nfo)
        if has_data(root):
            code = nfo_code(root) or folder_code(nfo.parent)
            index.setdefault(code_key(code), nfo)
    return index


def plan(folder: Path, scraped: dict[str, Path]) -> dict:
    """返回 {status, source, detail}。status：create / replace / skip / scrape / problem。"""
    videos = [p for p in folder.iterdir() if p.is_file() and p.suffix.lower() in VIDEO and EPISODE.match(p.stem)]
    if not videos:
        return {"status": "problem", "detail": "没有 SxxEyy 命名的分段视频"}
    code = folder_code(folder)
    existing = folder / "tvshow.nfo"
    if existing.exists() and has_data(parse(existing)):
        return {"status": "skip", "detail": "已有带资料的 tvshow.nfo"}

    segments = [(p, parse(p)) for p in sorted(v.with_suffix(".nfo") for v in videos) if p.exists()]
    usable = [(p, r) for p, r in segments if has_data(r) and r.tag in ("movie", "episodedetails")]
    if usable:
        source, root = max(usable, key=lambda pr: len(pr[1]))
        origin = f"分段 NFO {source.name}"
    elif code_key(code) in scraped:
        source = scraped[code_key(code)]
        root = parse(source)
        origin = f"刮削结果 {source.parent.name}/{source.name}"
    else:
        return {"status": "scrape", "code": code,
                "detail": f"番号 {code}，{len(videos)} 段，分段 NFO 没有资料，需要刮削"}

    nums = {nfo_code(r) for _, r in usable} - {""}
    if len(nums) > 1:
        return {"status": "problem", "detail": f"{code}：各分段 NFO 的番号不一致 {sorted(nums)}"}
    if nfo_code(root) and code_key(nfo_code(root)) != code_key(code):
        return {"status": "problem", "detail": f"{code}：NFO 里的番号是 {nfo_code(root)}，和文件夹不一致"}
    actors = "、".join(a.findtext("name") or "" for a in root.findall("actor")) or "无"
    return {"status": "replace" if existing.exists() else "create", "source": str(source),
            "detail": f"番号 {code}，{len(videos)} 段；取{origin}；演员 {actors}"}


def split_joined(root: ET.Element, tag: str) -> None:
    """JavSP 的 custom_tags_fields 会把整个类型列表拼成一条（`a,b,c`），拆回多条并去重。"""
    elements = root.findall(tag)
    if not elements:
        return
    values: list[str] = []
    for el in elements:
        for value in re.split(r"[,，]", el.text or ""):
            value = value.strip()
            if value and value not in values:
                values.append(value)
    position = list(root).index(elements[0])
    for el in elements:
        root.remove(el)
    for offset, value in enumerate(values):
        new = ET.Element(tag)
        new.text = value
        root.insert(position + offset, new)


def as_tvshow(source: Path) -> bytes:
    root = ET.parse(source).getroot()
    root.tag = "tvshow"
    for el in [el for el in root if el.tag in DROP]:
        root.remove(el)
    split_joined(root, "genre")
    split_joined(root, "tag")
    ET.indent(root)
    return ET.tostring(root, encoding="utf-8", xml_declaration=True)


def apply(folder: Path, step: dict) -> None:
    backup = backup_dir(folder)
    if (backup / MANIFEST).exists():
        raise SystemExit(f"{folder.name} 已经执行过（{backup / MANIFEST}），如需重做请先 --rollback")
    backup.mkdir(parents=True, exist_ok=True)
    target = folder / "tvshow.nfo"
    replaced = target.exists()
    content = as_tvshow(Path(step["source"]))
    if replaced:
        shutil.copy2(target, backup / "tvshow.nfo")
    (backup / MANIFEST).write_text(
        json.dumps({"folder": str(folder), "replaced": replaced, "source": step["source"]}, ensure_ascii=False),
        encoding="utf-8")
    target.write_bytes(content)


def rollback(folder: Path) -> str:
    backup = backup_dir(folder)
    manifest = backup / MANIFEST
    if not manifest.exists():
        return "没有执行记录，跳过"
    replaced = json.loads(manifest.read_text(encoding="utf-8"))["replaced"]
    if replaced:
        shutil.copy2(backup / "tvshow.nfo", folder / "tvshow.nfo")
        (backup / "tvshow.nfo").unlink()
    else:
        (folder / "tvshow.nfo").unlink(missing_ok=True)
    manifest.unlink()
    try:
        backup.rmdir()
    except OSError:
        pass
    return "已还原（放回了原来的 tvshow.nfo）" if replaced else "已还原（删除了新建的 tvshow.nfo）"


def series_folders(root: Path) -> list[Path]:
    found = []
    for folder in sorted(p for p in root.iterdir() if p.is_dir() and not p.name.startswith((".", "@", "#"))):
        try:
            if any(f.suffix.lower() in VIDEO and EPISODE.match(f.stem) for f in folder.iterdir() if f.is_file()):
                found.append(folder)
        except OSError:
            continue
    return found


def prepare_scrape(directory: Path, codes: list[str]) -> None:
    inbox = directory / "input"
    inbox.mkdir(parents=True, exist_ok=True)
    for code in codes:
        (inbox / f"{code}.mp4").touch()
    output = (directory / "output").resolve()
    print(f"\n已在 {inbox.resolve()} 建好 {len(codes)} 个 0 字节占位文件（真实视频不参与刮削）。")
    print("下一步：用 JavSP 刮削这个目录。在 JavSP.exe 所在的文件夹里打开 PowerShell，粘贴运行下面这一整行：\n")
    print(f'  .\\JavSP.exe --oscanner.input_directory "{inbox.resolve()}" --oscanner.minimum_size 0 '
          f'--oscanner.skip_nfo_dir false --osummarizer.move_files true '
          f'--osummarizer.path.output_folder_pattern "{output}\\{{num}}" '
          f'--osummarizer.subtitle.enabled false --osummarizer.extra_fanarts.enabled false '
          f'--oother.interactive false\n')
    print(f"刮完后再运行本脚本并加上：--scraped \"{output}\"")


def main() -> int:
    parser = argparse.ArgumentParser(description="给多段片补 tvshow.nfo，默认只预览")
    parser.add_argument("folders", nargs="*", type=Path)
    parser.add_argument("--root", type=Path, help="媒体库根目录，处理其中所有多段片文件夹")
    parser.add_argument("--scraped", type=Path, help="JavSP 刮削输出目录")
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--prepare-scrape", type=Path, metavar="目录", help="为需要刮削的番号建占位文件")
    group.add_argument("--apply", action="store_true")
    group.add_argument("--rollback", action="store_true")
    args = parser.parse_args()

    folders = list(args.folders)
    if args.root:
        print(f"正在查找 {args.root} 里的多段片文件夹 …")
        folders += series_folders(args.root)
    if not folders:
        parser.error("请给出文件夹，或用 --root 指定媒体库根目录")
    scraped = scraped_index(args.scraped)
    if args.scraped:
        print(f"刮削结果里找到 {len(scraped)} 份带资料的 NFO。")

    lines: list[str] = []
    stats = Counter()
    to_scrape: list[str] = []
    labels = {"create": "新建", "replace": "替换空壳", "skip": "跳过", "scrape": "需刮削", "problem": "问题"}
    for folder in folders:
        if not folder.is_dir():
            lines.append(f"[不存在] {folder}")
            continue
        if args.rollback:
            lines.append(f"[还原] {folder.name}：{rollback(folder)}")
            continue
        step = plan(folder, scraped)
        stats[step["status"]] += 1
        lines.append(f"[{labels[step['status']]}] {folder.name}：{step['detail']}")
        if step["status"] == "scrape":
            to_scrape.append(step["code"])
        if args.apply and step["status"] in ("create", "replace"):
            apply(folder, step)
            lines.append("        已执行")

    for line in lines:
        print(line)
    if not args.rollback:
        print("\n合计：" + "，".join(f"{labels[k]} {v}" for k, v in stats.items()))
        if args.prepare_scrape:
            prepare_scrape(args.prepare_scrape, sorted(set(to_scrape)))
        elif not args.apply:
            print("当前为预览，确认无误后加 --apply 执行。")
    if args.root:
        REPORT.parent.mkdir(parents=True, exist_ok=True)
        REPORT.write_text("\n".join(lines) + f"\n\n合计：{dict(stats)}\n", encoding="utf-8")
        print(f"完整结果已保存：{REPORT}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
