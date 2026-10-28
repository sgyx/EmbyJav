"""片库体检：找出片库里的杂项和不规范的文件，杂项移到备份目录（能撤回），其余只列出来。

路线图 P1 ③④。摸底（docs/方案.md 第 11 节）发现 3 个 .torrent、48 个 .db 缩略图缓存、
Synology Drive 留下的 `…_Conflict.nfo`、1 个认不出番号的视频、3 个带转载站前缀的文件名。

硬约束 4「NAS 上现有视频文件一律不动」：视频只列出，不移动、不改名。能移走的只有非视频的杂项和
没有视频的文件夹；移走 = 移到片库外的备份目录，不删除，按清单撤回（和导入共用 execute.undo）。
"""
from __future__ import annotations

import hashlib
import os
import re
import time
import uuid
from dataclasses import asdict, dataclass, field
from pathlib import Path

from .codes import extract_code, normalize, strip_promo
from .execute import MANIFEST, Manifest, _move, latest_batch, undo
from .plan import MIN_VIDEO_BYTES, SUBTITLE_EXTENSIONS, VIDEO_EXTENSIONS

#: 每一类：标题、说明、能不能移到备份、默认选不选。客户端照着显示（docs/backend/health.md）。
CATEGORIES = {
    "junk": ("下载残留和系统缓存",
             "种子、下载临时文件、Windows / macOS 的缩略图缓存。播放用不到。", True, True),
    "orphan": ("没有视频的文件夹",
               "只剩资料和图片、或者是空的文件夹。视频删掉后留下的。", True, True),
    "conflict": ("同步冲突文件",
                 "群晖 Synology Drive 留下的 …_Conflict 文件。来源还没查清，清掉后可能还会再出现，"
                 "先去群晖的 Synology Drive 管理控制台看看是谁在同步这个共享。", True, False),
    "conflict_video": ("同步冲突留下的视频副本",
                       "视频也有 …_Conflict 副本。视频一律不动，只列出来，确认是重复的再自己删。", False, False),
    "unrecognized": ("认不出番号的视频",
                     "只列出来，不动。改好文件名后在 Emby 里刷新这个条目。", False, False),
    "promo": ("文件名带转载站前缀",
              "比如 hhd800.com@PRED-792.mp4。只列出来，不动：改视频文件名后 Emby 会当成新条目，观看记录会丢。",
              False, False),
    "small_video": ("很小的视频",
                    "小于 100 MB，可能是广告或预告片。只列出来，不动，要删请自己确认。", False, False),
    "unknown": ("不认识的文件", "不是视频、资料、图片、字幕的文件。只列出来，不动。", False, False),
}

#: 片库里正常会有的东西（JavSP 和导入工具写的）。
_KNOWN_EXTENSIONS = (VIDEO_EXTENSIONS | SUBTITLE_EXTENSIONS
                     | {".nfo", ".jpg", ".jpeg", ".png", ".webp", ".bif"})
_JUNK_NAMES = frozenset({"thumbs.db", "ehthumbs.db", "ehthumbs_vista.db", "desktop.ini", ".ds_store"})
_JUNK_EXTENSIONS = frozenset({
    ".torrent", ".url", ".lnk",
    # 下载工具的临时文件（和 plan.DOWNLOADING_EXTENSIONS 一样，加上 aria2、qBittorrent）
    ".xltd", ".td", ".!ut", ".!qb", ".part", ".crdownload", ".bc!", ".aria2",
})
#: Synology Drive 的冲突命名：`原名_电脑名_Oct-19-235354-2025_Conflict.nfo`。
_CONFLICT = re.compile(r"_Conflict(?:\.[^.\\/]*)?$", re.I)
#: 群晖、系统自己的目录，不进去看（和 plan._walk 一样）。
_SKIP_DIR_PREFIX = (".", "#", "@")


@dataclass
class Finding:
    id: str
    category: str
    #: 相对片库的路径，用 / 分隔（客户端显示用）。
    path: str
    size: int
    is_dir: bool = False
    note: str = ""


@dataclass
class Report:
    findings: list[Finding] = field(default_factory=list)
    folders: int = 0
    files: int = 0

    def to_json(self, undoable: str | None) -> dict:
        return {
            "folders": self.folders,
            "files": self.files,
            "categories": [
                {"id": k, "title": t, "about": a, "movable": m, "default": d}
                for k, (t, a, m, d) in CATEGORIES.items()
            ],
            "findings": [asdict(f) for f in self.findings],
            "undoable": undoable,
        }


def _id(rel: str) -> str:
    return hashlib.sha1(rel.encode("utf-8")).hexdigest()[:12]


def _rel(library: Path, p: Path) -> str:
    return p.relative_to(library).as_posix()


def _classify_file(p: Path, size: int, min_video_bytes: int) -> tuple[str, str] | None:
    """一个文件属于哪一类（和备注）；正常文件返回 None。"""
    name = p.name
    low = name.lower()
    ext = p.suffix.lower()
    if name.startswith("._"):
        # macOS 在网络盘上留的附属文件（`._ABC-123.mp4` 只有几 KB），扩展名像视频但不是
        return "junk", ""
    conflict = bool(_CONFLICT.search(p.stem) or _CONFLICT.search(name))
    if ext in VIDEO_EXTENSIONS:
        # 视频一律只列出（硬约束 4），冲突副本也一样
        if conflict:
            return "conflict_video", ""
        stem = normalize(p.stem)
        if strip_promo(stem) != stem:
            return "promo", f"应为 {strip_promo(stem)}{p.suffix}"
        if extract_code(p.stem) is None and extract_code(p.parent.name) is None:
            return "unrecognized", ""
        if size < min_video_bytes:
            return "small_video", f"{size // (1024 * 1024)} MB"
        return None
    if conflict:
        return "conflict", ""
    if low in _JUNK_NAMES or ext in _JUNK_EXTENSIONS:
        return "junk", ""
    if ext in SUBTITLE_EXTENSIONS:
        stem = normalize(p.stem)
        if strip_promo(stem) != stem:
            return "promo", f"应为 {strip_promo(stem)}{p.suffix}"
        return None
    if ext not in _KNOWN_EXTENSIONS:
        return "unknown", "没有扩展名" if not ext else ""
    return None


def scan(library: Path, min_video_bytes: int = MIN_VIDEO_BYTES) -> Report:
    """只读。按第一层文件夹（一部作品一个）逐个看。"""
    if not library.is_dir():
        raise FileNotFoundError(f"片库文件夹打不开：{library}")
    report = Report()

    def add(category: str, p: Path, size: int, is_dir: bool = False, note: str = "") -> None:
        rel = _rel(library, p)
        report.findings.append(Finding(_id(rel), category, rel, size, is_dir, note))

    for entry in sorted(os.scandir(library), key=lambda e: e.name.casefold()):
        p = Path(entry.path)
        if entry.is_file():
            report.files += 1
            hit = _classify_file(p, entry.stat().st_size, min_video_bytes)
            if hit:
                add(hit[0], p, entry.stat().st_size, note=hit[1])
            continue
        if not entry.is_dir() or entry.name.startswith(_SKIP_DIR_PREFIX):
            continue
        report.folders += 1
        # 「没有视频」要确定：里面只有认识的资料、图片、字幕、杂项才算。有不认识的文件（可能是少见格式的视频）就不整个移走
        only_metadata = True
        folder_size = 0
        folder_hits: list[tuple[str, Path, int, str]] = []
        for dirpath, dirnames, filenames in os.walk(p):
            dirnames[:] = [d for d in dirnames if not d.startswith(_SKIP_DIR_PREFIX)]
            for name in filenames:
                f = Path(dirpath) / name
                try:
                    size = f.stat().st_size
                except OSError:
                    continue
                report.files += 1
                folder_size += size
                hit = _classify_file(f, size, min_video_bytes)
                category = hit[0] if hit else None
                if category == "unknown" or (f.suffix.lower() in VIDEO_EXTENSIONS and category != "junk"):
                    only_metadata = False
                if hit:
                    folder_hits.append((hit[0], f, size, hit[1]))
        if only_metadata:
            # 整个文件夹移走，里面的杂项不用再单列
            add("orphan", p, folder_size, is_dir=True)
            continue
        for category, f, size, note in folder_hits:
            add(category, f, size, note=note)
    return report


def clean(library: Path, backup: Path, ids: list[str],
          min_video_bytes: int = MIN_VIDEO_BYTES) -> dict:
    """把选中的杂项移到 `backup/<批次>/片库里的相对路径`。重新扫描一遍再动：只认这次还在、还能移的。"""
    report = scan(library, min_video_bytes)
    wanted = set(ids)
    todo = [f for f in report.findings
            if f.id in wanted and CATEGORIES[f.category][2]]
    batch = time.strftime("%Y%m%d-%H%M%S-") + uuid.uuid4().hex[:4]
    result = {"batch": batch, "moved": [], "problems": []}
    if not todo:
        return result
    manifest = Manifest(backup / batch / MANIFEST, batch)
    for f in todo:
        src = library / f.path
        dst = backup / batch / "files" / f.path
        try:
            _move(src, dst)
            manifest.add(op="move", src=str(src), dst=str(dst), why=CATEGORIES[f.category][0])
            manifest.data["items"].append({"category": f.category, "path": f.path})
            manifest.save()
            result["moved"].append(f.path)
        except Exception as e:  # 一个移不动不影响别的
            result["problems"].append(f"{f.path}：{e}")
    return result


def undo_latest(backup: Path) -> dict:
    manifest = latest_batch(backup)
    if manifest is None:
        raise ValueError("没有可以撤回的清理")
    return {"batch": manifest.parent.name, "problems": undo(manifest)}


def latest(backup: Path) -> str | None:
    m = latest_batch(backup)
    return m.parent.name if m else None
