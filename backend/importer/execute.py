"""执行导入和撤回。

一批的步骤，逐部做：
  1. 刮削：调用随程序带的刮削功能（javsp/scrape.py，由 JavSP 改来），资料先放在本地工作目录。
     刮不到的这部不导入，文件留在 待导入/。
  2. 库里有同番号且选了「替换」的，旧文件夹先移到备份目录 → 建目标文件夹 → 视频和字幕改名移入
     → 写 NFO（单文件 movie.nfo，多段 tvshow.nfo）、海报、背景图、下载到的字幕。
  3. 通知 Emby 扫描由客户端做（它有登录），这里不管。

待导入/、视频/、备份目录都在同一个共享里，移动在 NAS 上瞬间完成，不经过网络复制。
每做一步就记进清单（manifest.json）；撤回按清单倒着做。
"""
from __future__ import annotations

import json
import logging
import os
import shutil
import time
import uuid
from dataclasses import dataclass, field
from pathlib import Path
from typing import Callable

from .nfo import as_movie, as_tvshow
from .plan import MIN_VIDEO_BYTES, PlanItem

MANIFEST = "manifest.json"
IMAGE_SUFFIXES = (".jpg", ".jpeg", ".png", ".webp")
SUBTITLE_SUFFIXES = (".srt", ".ass", ".ssa", ".vtt")
scrape_logger = logging.getLogger("javsp.scrape.batch")


@dataclass
class Settings:
    incoming: Path
    library: Path
    #: 导入批次的备份和清单。和片库在同一个共享里（默认 `{片库上一级}/_localemby_backup/import`）。
    backup: Path
    #: 刮削用的本地工作目录（Windows 本地盘，不放 NAS）。
    work: Path
    #: 刮削设置（代理、翻译、字幕、高清封面…），由客户端的设置页传进来，转给 javsp.config.configure()。
    scraper: dict = field(default_factory=dict)
    #: 小于它的视频当作预告片、广告，不导入。
    min_video_bytes: int = MIN_VIDEO_BYTES


@dataclass
class ItemResult:
    id: str
    code: str
    status: str  # done / failed / skipped
    message: str = ""


@dataclass
class BatchResult:
    batch: str
    items: list[ItemResult] = field(default_factory=list)


@dataclass
class Scraped:
    ok: bool
    message: str = ""


Scraper = Callable[[PlanItem, Path, Callable[[str], None]], Scraped]
"""(作品, 资料输出目录, 进度回调) → 刮一部片，资料（movie.nfo、poster、fanart、字幕）写进输出目录。测试里换成假的。"""


def javsp_scraper(settings: Settings) -> Scraper:
    """随程序带的刮削功能。第一次用时按设置初始化（抓取器导入时就会读设置）。"""
    from javsp.config import configure
    configure(settings.scraper)

    def run(item: PlanItem, out: Path, say: Callable[[str], None]) -> Scraped:
        from javsp.scrape import scrape
        first = Path(item.files[0].source)
        stem = None if item.multi_part else Path(item.files[0].target_name).stem
        # 已带中文字幕的版本（-C / -UC）不用再下字幕
        if {"C", "UC"} & set(item.versions):
            stem = None
        r = scrape(item.code, out, versions=tuple(item.versions), source_name=first.name,
                   subtitle_stem=stem, progress=lambda s: say(f"{item.code}：{s}"))
        return Scraped(r.ok, r.message)
    return run


class Manifest:
    """一批导入做过的每一步。每次追加都立刻写盘：中途断电，撤回也找得到已经做了的。"""

    def __init__(self, path: Path, batch: str):
        self.path = path
        self.data = {"batch": batch, "created": time.strftime("%Y-%m-%d %H:%M:%S"),
                     "undone": False, "steps": [], "items": []}

    def add(self, **step) -> None:
        self.data["steps"].append(step)
        self.save()

    def save(self) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        tmp = self.path.with_suffix(".tmp")
        tmp.write_text(json.dumps(self.data, ensure_ascii=False, indent=1), encoding="utf-8")
        tmp.replace(self.path)


def _move(src: Path, dst: Path) -> None:
    """同一共享内改名移动。目标已存在时报错，不覆盖。"""
    if dst.exists():
        raise FileExistsError(f"目标已存在：{dst}")
    dst.parent.mkdir(parents=True, exist_ok=True)
    # 同一共享里的改名，NAS 上瞬间完成；跨共享会报错而不是慢慢复制几十 GB
    os.rename(src, dst)


def run_batch(settings: Settings, items: list[PlanItem], scraper: Scraper | None = None,
              refresh: Callable[[], None] | None = None,
              progress: Callable[[str], None] | None = None) -> BatchResult:
    say = progress or (lambda _msg: None)
    batch = time.strftime("%Y%m%d-%H%M%S-") + uuid.uuid4().hex[:4]
    result = BatchResult(batch)
    todo = [i for i in items if i.status == "ready" and i.action in ("import", "replace", "keep")]
    for i in items:
        if i not in todo:
            result.items.append(ItemResult(i.id, i.code or "", "skipped", i.status))
    if not todo:
        return result
    scrape_logger.debug("批次 %s，共 %s 部待刮削", batch, len(todo))
    scraper = scraper or javsp_scraper(settings)

    manifest = Manifest(settings.backup / batch / MANIFEST, batch)
    work = settings.work / batch
    for n, item in enumerate(todo, start=1):
        say(f"{item.code}（{n}/{len(todo)}）")
        out = work / item.id
        scrape_logger.debug("%s 开始刮削（%s/%s）", item.code, n, len(todo))
        try:
            scraped = scraper(item, out, say)
        except Exception as e:  # 刮削出错只影响这一部
            scraped = Scraped(False, f"刮削出错：{e}")
        if not scraped.ok:
            scrape_logger.debug("%s 刮削失败：%s", item.code, scraped.message or "刮不到资料")
            result.items.append(ItemResult(item.id, item.code, "failed",
                                           f"{scraped.message or '刮不到资料'}，文件留在待导入"))
            continue
        scrape_logger.debug("%s 刮削成功", item.code)
        try:
            _import_one(settings, item, out / "movie.nfo", manifest)
            result.items.append(ItemResult(item.id, item.code, "done"))
            manifest.data["items"].append({"id": item.id, "code": item.code, "folder": item.folder})
            manifest.save()
        except Exception as e:  # 一部失败不影响后面的；已做的步骤在清单里，可以撤回
            result.items.append(ItemResult(item.id, item.code, "failed", str(e)))

    shutil.rmtree(work, ignore_errors=True)
    if refresh and any(r.status == "done" for r in result.items):
        refresh()
    return result


def _import_one(settings: Settings, item: PlanItem, nfo: Path, manifest: Manifest) -> None:
    target = settings.library / item.folder
    if item.action == "replace":
        for old in item.conflicts:
            src = settings.library / old
            dst = settings.backup / manifest.data["batch"] / "replaced" / old
            _move(src, dst)
            manifest.add(op="move", src=str(src), dst=str(dst), why="替换：旧版本移到备份")
    if target.exists():
        raise FileExistsError(f"片库里已有 {item.folder}")
    target.mkdir(parents=True)
    manifest.add(op="mkdir", path=str(target))

    for f in item.files:
        dst = target / f.target_name
        _move(Path(f.source), dst)
        manifest.add(op="move", src=f.source, dst=str(dst))
        for sub_src, sub_name in f.sidecars:
            sub_dst = target / sub_name
            _move(Path(sub_src), sub_dst)
            manifest.add(op="move", src=sub_src, dst=str(sub_dst))

    # NFO：多段片是 Emby 的剧集，要 tvshow.nfo（P1 发现分段 NFO 读不出资料）
    name = "tvshow.nfo" if item.multi_part else "movie.nfo"
    data = as_tvshow(nfo) if item.multi_part else as_movie(nfo)
    _write(target / name, data, manifest)
    for f in nfo.parent.iterdir():
        low = f.name.lower()
        if f.suffix.lower() in IMAGE_SUFFIXES and low.startswith(("poster", "fanart", "thumb")):
            _write(target / f.name, f.read_bytes(), manifest)
        elif f.suffix.lower() in SUBTITLE_SUFFIXES and not item.multi_part:
            # 下到的字幕和视频同名，播放器才能自动加载
            stem = Path(item.files[0].target_name).stem
            sub = target / (stem + f.suffix.lower())
            if not sub.exists():
                _write(sub, f.read_bytes(), manifest)


def _write(path: Path, data: bytes, manifest: Manifest) -> None:
    if path.exists():
        raise FileExistsError(f"目标已存在：{path}")
    path.write_bytes(data)
    manifest.add(op="write", path=str(path))


# ---------------------------------------------------------------- 撤回

def latest_batch(backup: Path) -> Path | None:
    """最近一批还没撤回的清单。"""
    manifests = sorted(backup.glob(f"*/{MANIFEST}"), reverse=True)
    for m in manifests:
        if not json.loads(m.read_text(encoding="utf-8")).get("undone"):
            return m
    return None


def undo(manifest_path: Path, refresh: Callable[[], None] | None = None) -> list[str]:
    """按清单倒着做：删掉写的文件、视频移回 待导入/ 的原位置、被替换的旧版本放回、删掉建的空文件夹。"""
    data = json.loads(manifest_path.read_text(encoding="utf-8"))
    if data.get("undone"):
        raise RuntimeError("这一批已经撤回过了")
    problems: list[str] = []
    for step in reversed(data["steps"]):
        try:
            if step["op"] == "write":
                Path(step["path"]).unlink(missing_ok=True)
            elif step["op"] == "move":
                _move(Path(step["dst"]), Path(step["src"]))
            elif step["op"] == "mkdir":
                p = Path(step["path"])
                if p.exists() and not any(p.iterdir()):
                    p.rmdir()
                elif p.exists():
                    problems.append(f"{p} 里还有别的文件，没有删除")
        except Exception as e:
            problems.append(f"{step}：{e}")
    data["undone"] = True
    data["undo_problems"] = problems
    manifest_path.write_text(json.dumps(data, ensure_ascii=False, indent=1), encoding="utf-8")
    if refresh:
        refresh()
    return problems
