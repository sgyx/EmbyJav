"""备份管理：列出 `_localemby_backup` 下的各批备份，按用户的选择删掉。

备份留多久一直没定（docs/QA_PENDING.md「P1 备份什么时候删」），用户 2026-10-28 定：做成按钮，自己决定删哪批。
删除是真的删（备份本来就在片库外，再移一次没有意义），所以：
- 只认这几种已知结构的目录，名字对不上的一律不碰；路径解析后必须还在备份根目录里。
- 导入的备份里是被替换下来的旧版本视频，客户端删除前会单独提醒。
"""
from __future__ import annotations

import json
import os
import re
import shutil
from dataclasses import asdict, dataclass
from pathlib import Path

from .execute import MANIFEST
from .plan import VIDEO_EXTENSIONS

#: 子目录 → 显示名、说明。和客户端的分组对应。
KINDS = {
    "import": ("导入时替换下来的旧版本",
               "导入选了「替换」时，库里原来的版本移到这里。删了这批，这次导入就不能撤回了，旧版本也找不回来。"),
    "cleanup": ("片库体检移走的杂项",
                "种子、缩略图缓存、没有视频的文件夹等。删了这批，这次清理就不能撤回了。"),
    "series_nfo": ("补 tvshow.nfo 时的备份",
                   "2026-10 给多段片补 tvshow.nfo 前备份的原文件（tools/series_nfo.py）。删了就不能 --rollback。"),
}
_BATCH = re.compile(r"^\d{8}-\d{6}-[0-9a-f]{4}$")


@dataclass
class Batch:
    kind: str
    #: 批次名；series_nfo 整个目录算一项，名字固定为 "all"。
    name: str
    created: str
    #: 这批已经撤回过（剩下的只是清单）。
    undone: bool
    #: 是这一类里最近一批还没撤回的，现在还能撤回。
    undoable: bool
    items: int
    files: int
    size: int
    videos: int


def _usage(path: Path) -> tuple[int, int, int]:
    files = size = videos = 0
    for dirpath, _dirnames, filenames in os.walk(path):
        for name in filenames:
            try:
                size += (Path(dirpath) / name).stat().st_size
            except OSError:
                continue
            files += 1
            # `._ABC-123.mp4` 是 macOS 留的附属文件，不是视频；算进去的话删这批时会多要求确认「里面有视频」
            if Path(name).suffix.lower() in VIDEO_EXTENSIONS and not name.startswith("._"):
                videos += 1
    return files, size, videos


def list_batches(root: Path) -> list[Batch]:
    out: list[Batch] = []
    for kind in ("import", "cleanup"):
        base = root / kind
        if not base.is_dir():
            continue
        newest_open = True
        for d in sorted((p for p in base.iterdir() if p.is_dir() and _BATCH.match(p.name)), reverse=True):
            data = {}
            try:
                data = json.loads((d / MANIFEST).read_text(encoding="utf-8"))
            except (OSError, ValueError):
                pass  # 清单坏了或没有：照样列出来，让用户能删
            undone = bool(data.get("undone"))
            files, size, videos = _usage(d)
            out.append(Batch(kind, d.name, data.get("created") or d.name[:15], undone,
                             undoable=not undone and newest_open and bool(data),
                             items=len(data.get("items") or []), files=files, size=size, videos=videos))
            if not undone and data:
                newest_open = False
    nfo = root / "series_nfo"
    if nfo.is_dir() and any(nfo.iterdir()):
        files, size, videos = _usage(nfo)
        folders = sum(1 for p in nfo.iterdir() if p.is_dir())
        out.append(Batch("series_nfo", "all", "", False, False, folders, files, size, videos))
    return out


def delete_batch(root: Path, kind: str, name: str) -> None:
    if kind not in KINDS:
        raise ValueError(f"不认识的备份类型：{kind}")
    if kind == "series_nfo":
        if name != "all":
            raise ValueError("tvshow.nfo 的备份只能整个删")
        target = root / "series_nfo"
    else:
        if not _BATCH.match(name):
            raise ValueError(f"批次名不对：{name}")
        target = root / kind / name
    # 名字已经限定了字符，再确认一下解析后还在备份根目录里（防符号链接之类的意外）
    resolved = target.resolve()
    if resolved.parent != (root / kind).resolve() and resolved != (root / kind).resolve():
        raise ValueError(f"路径不在备份目录里：{target}")
    if not target.is_dir():
        raise FileNotFoundError(f"这批备份已经不在了：{target}")
    shutil.rmtree(target)


def to_json(root: Path) -> dict:
    return {
        "root": str(root),
        "kinds": [{"id": k, "title": t, "about": a} for k, (t, a) in KINDS.items()],
        "batches": [asdict(b) for b in list_batches(root)],
    }
