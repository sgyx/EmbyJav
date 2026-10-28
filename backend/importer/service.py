"""导入的对外操作：状态、预览、改预览、执行、撤回。命令行（backend/cli.py）调用它。
设置由客户端传入（JSON），不读 .env；导入后通知 Emby 扫描由客户端做（它有登录）。

不常驻：每次由 Windows 版客户端按需启动一个进程，做完就退出（用户 2026-10-28 定：导入不需要实时，
打开软件时手动点）。以后要实时（手机上看到新下载的红点）时，在外面包一层 HTTP 服务即可，这里不用改。
"""
from __future__ import annotations

import json
from dataclasses import asdict
from pathlib import Path
from typing import Callable

from . import backups, health, releases
from .execute import Scraper, Settings, latest_batch, run_batch, undo
from .plan import Override, PlanItem, build_plan


class ImportService:
    def __init__(self, settings: Settings, refresh: Callable[[], None] | None = None,
                 scraper: Scraper | None = None):
        self.settings = settings
        self.refresh = refresh
        self.scraper = scraper
        self._overrides_file = settings.work / "overrides.json"

    # ---- 预览里的修改（改番号、冲突处理）存盘：客户端每次操作都是一个新进程
    def overrides(self) -> dict[str, Override]:
        if not self._overrides_file.exists():
            return {}
        raw = json.loads(self._overrides_file.read_text(encoding="utf-8"))
        return {k: Override(**v) for k, v in raw.items()}

    def _save_overrides(self, data: dict[str, Override]) -> None:
        self._overrides_file.parent.mkdir(parents=True, exist_ok=True)
        self._overrides_file.write_text(
            json.dumps({k: asdict(v) for k, v in data.items()}, ensure_ascii=False),
            encoding="utf-8")

    def plan(self) -> list[PlanItem]:
        s = self.settings
        return build_plan(s.incoming, s.library, self.overrides(), min_bytes=s.min_video_bytes)

    def status(self) -> dict:
        items = self.plan()
        last = latest_batch(self.settings.backup)
        return {
            "incoming": str(self.settings.incoming),
            "library": str(self.settings.library),
            "pending": sum(i.status == "ready" for i in items),
            "unrecognized": sum(i.status == "unrecognized" for i in items),
            "undoable": last.parent.name if last else None,
        }

    def override(self, item_id: str, code: str | None = None, action: str | None = None,
                 set_code: bool = False, set_action: bool = False) -> list[PlanItem]:
        data = self.overrides()
        current = data.get(item_id, Override())
        if set_code:
            current.code = (code or "").strip().upper() or None
        if set_action:
            if action not in ("replace", "keep", "skip", None):
                raise ValueError("action 只能是 replace / keep / skip")
            current.action = action
        data[item_id] = current
        self._save_overrides(data)
        return self.plan()

    def run(self, ids: list[str] | None = None, progress: Callable[[str], None] | None = None):
        items = self.plan()
        if ids is not None:
            wanted = set(ids)
            items = [i for i in items if i.id in wanted]
        result = run_batch(self.settings, items, scraper=self.scraper, refresh=self.refresh,
                           progress=progress)
        # 导入成功的项，预览里的修改用完了
        data = self.overrides()
        for r in result.items:
            if r.status == "done":
                data.pop(r.id, None)
        self._save_overrides(data)
        return result

    def undo_latest(self) -> dict:
        manifest = latest_batch(self.settings.backup)
        if manifest is None:
            raise ValueError("没有可以撤回的批次")
        problems = undo(manifest, refresh=self.refresh)
        return {"batch": manifest.parent.name, "problems": problems}

    # ---- 片库体检（importer/health.py）。备份和导入分开放，撤回互不影响
    @property
    def _cleanup_backup(self) -> Path:
        return self.settings.backup.parent / "cleanup"

    def health(self) -> dict:
        report = health.scan(self.settings.library, self.settings.min_video_bytes)
        return report.to_json(health.latest(self._cleanup_backup))

    def clean(self, ids: list[str]) -> dict:
        return health.clean(self.settings.library, self._cleanup_backup, ids,
                            self.settings.min_video_bytes)

    def undo_clean(self) -> dict:
        return health.undo_latest(self._cleanup_backup)

    # ---- 检查订阅演员的新片（importer/releases.py）。只返回列表，并进想要清单由客户端做
    def releases(self, actors: list[dict], progress: Callable[[str], None] | None = None) -> dict:
        return releases.check(actors, releases.get_source(self.settings.scraper), progress)

    # ---- 备份管理（importer/backups.py）。导入、清理、补 tvshow.nfo 的备份都在这一个目录下
    def backups(self) -> dict:
        return backups.to_json(self.settings.backup.parent)

    def delete_backup(self, kind: str, name: str) -> dict:
        backups.delete_batch(self.settings.backup.parent, kind, name)
        return self.backups()


def settings_from_json(data: dict, default_work: Path) -> Settings:
    """客户端设置页传来的设置 → Settings。字段见 docs/backend/import.md「设置」。"""
    missing = [k for k, label in (("incoming", "下载文件夹"), ("library", "片库文件夹"))
               if not data.get(k)]
    if missing:
        raise ValueError("还没设置" + "、".join(
            label for k, label in (("incoming", "下载文件夹"), ("library", "片库文件夹")) if k in missing))
    library = Path(data["library"])
    return Settings(
        incoming=Path(data["incoming"]),
        library=library,
        backup=Path(data.get("backup") or library.parent / "_localemby_backup" / "import"),
        work=Path(data.get("work") or default_work),
        scraper=scraper_overrides(data.get("scraper") or {}),
        min_video_bytes=int(data.get("min_video_mb") or 100) * 1024 * 1024,
    )


def scraper_overrides(s: dict) -> dict:
    """设置页里给普通人看的几个开关 → 刮削设置（javsp.config 的结构）。没给的用刮削的默认值。"""
    out: dict = {"network": {}, "summarizer": {}, "translator": {}}
    if "proxy" in s:
        out["network"]["proxy_server"] = s["proxy"] or None
    if "subtitles" in s:
        out["summarizer"]["subtitle"] = {"enabled": bool(s["subtitles"])}
    if "highres_cover" in s:
        out["summarizer"]["cover"] = {"highres": bool(s["highres_cover"])}
    t = s.get("translate")
    if t is not None:
        engine = (t or {}).get("engine")
        if not engine:
            out["translator"]["engine"] = None
        else:
            out["translator"]["engine"] = {k: v for k, v in t.items() if k != "engine" and v} | {"name": engine}
    return {k: v for k, v in out.items() if v}
