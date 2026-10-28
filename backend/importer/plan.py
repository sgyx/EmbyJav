"""导入预览：扫描 待导入/，把文件归成一部部作品，算出改名后的名字、目标位置和冲突。

只读，不动任何文件。执行在 execute.py。
命名和现有片库一致（docs/方案.md 摸底结论）：`视频/{番号}{版本后缀}/{番号}{版本后缀}{ S01E0n}.ext`。
"""
from __future__ import annotations

import hashlib
import os
import re
from collections import defaultdict
from dataclasses import asdict, dataclass, field
from pathlib import Path

from .codes import Parsed, extract_code, parse

VIDEO_EXTENSIONS = frozenset({
    ".3gp", ".asf", ".avi", ".divx", ".f4v", ".flv", ".iso", ".m2ts", ".m4v", ".mkv",
    ".mov", ".mp4", ".mpeg", ".mpg", ".mts", ".rm", ".rmvb", ".ts", ".vob", ".webm", ".wmv",
})
#: 和视频同名的字幕跟着视频一起改名、移动。
SUBTITLE_EXTENSIONS = frozenset({".srt", ".ass", ".ssa", ".vtt", ".sub", ".idx", ".sup"})
#: 迅雷等下载中的临时文件。文件夹里有它们，说明还没下完，整个文件夹先不导入。
DOWNLOADING_EXTENSIONS = frozenset({".xltd", ".td", ".cfg", ".!ut", ".part", ".crdownload", ".bc!"})
#: 小于它的视频当作预告片、广告，不导入。
MIN_VIDEO_BYTES = 100 * 1024 * 1024


@dataclass
class PlanFile:
    source: str
    #: 改名后的文件名（不含目录）。
    target_name: str
    size: int
    #: 跟着这个视频走的字幕，`[(原路径, 新文件名)]`。
    sidecars: list[tuple[str, str]] = field(default_factory=list)


@dataclass
class PlanItem:
    #: 预览里这一项的 ID，由来源文件决定；同样的文件再预览一次 ID 不变，客户端的修改（改番号、选冲突处理）才能对上。
    id: str
    #: ready 可导入；downloading 还在下；unrecognized 认不出番号；skipped 被用户跳过
    status: str
    code: str | None
    versions: list[str]
    multi_part: bool
    vr: bool
    files: list[PlanFile]
    #: 目标文件夹名，如 `ABP-123-C`。
    folder: str | None
    #: 片库里已有的同番号文件夹（任何版本）。
    conflicts: list[str]
    #: replace 替换（默认，用户 2026-10-28 定）/ keep 作为新版本保留 / skip 跳过 / import 无冲突直接导入
    action: str
    notes: list[str] = field(default_factory=list)

    def to_json(self) -> dict:
        return asdict(self)


@dataclass
class Override:
    """客户端在预览里做的修改。"""

    code: str | None = None
    action: str | None = None


def _item_id(sources: list[str]) -> str:
    return hashlib.sha1("\n".join(sorted(sources)).encode()).hexdigest()[:12]


def code_key(code: str) -> str:
    """比较番号时忽略大小写、分隔符、前导零。日期番号的 `_` / `-` 是片商区别，不合并。"""
    s = code.upper().replace(" ", "-")
    if re.fullmatch(r"\d{6}[-_]\d{2,4}", s):
        return s
    m = re.match(r"^(.*[A-Z])[-_]?0*(\d+)$", s)
    return f"{m.group(1)}-{m.group(2)}" if m else s


def library_index(library: Path) -> dict[str, list[str]]:
    """片库里每个番号对应的文件夹名（一个番号可能有原版、-C、-4K 好几个文件夹）。"""
    index: dict[str, list[str]] = defaultdict(list)
    if not library.is_dir():
        return index
    for entry in os.scandir(library):
        if entry.is_dir() and not entry.name.startswith((".", "#", "@")):
            code = extract_code(entry.name)
            if code:
                index[code_key(code)].append(entry.name)
    return index


def _walk(root: Path):
    """按文件夹给出 (文件夹, [文件])；文件名自然排序，part2 排在 part10 前面。"""
    def natural(s: str):
        return [int(t) if t.isdigit() else t.casefold() for t in re.split(r"(\d+)", s)]

    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = sorted((d for d in dirnames if not d.startswith((".", "#", "@"))), key=natural)
        yield Path(dirpath), sorted(filenames, key=natural)


def build_plan(incoming: Path, library: Path,
               overrides: dict[str, Override] | None = None,
               min_bytes: int = MIN_VIDEO_BYTES) -> list[PlanItem]:
    overrides = overrides or {}
    index = library_index(library)
    items: list[PlanItem] = []

    for folder, names in _walk(incoming):
        exts = {Path(n).suffix.lower() for n in names}
        videos = [folder / n for n in names
                  if Path(n).suffix.lower() in VIDEO_EXTENSIONS]
        if not videos:
            continue
        if exts & DOWNLOADING_EXTENSIONS:
            items.append(PlanItem(
                id=_item_id([str(v) for v in videos]), status="downloading", code=None,
                versions=[], multi_part=False, vr=False,
                files=[PlanFile(str(v), v.name, _size(v)) for v in videos],
                folder=None, conflicts=[], action="skip",
                notes=[f"「{folder.name}」里还有下载中的临时文件"]))
            continue

        big = [v for v in videos if _size(v) >= min_bytes]
        small = [v for v in videos if _size(v) < min_bytes]

        # 按番号归组：文件名认不出时用文件夹名
        groups: dict[str, list[tuple[Path, Parsed]]] = defaultdict(list)
        unknown: list[Path] = []
        for v in big:
            code = extract_code(v.stem) or extract_code(folder.name)
            p = parse(v.stem, code=code) if code else None
            if p is None:
                unknown.append(v)
            else:
                groups[p.code].append((v, p))

        for v in unknown:
            iid = _item_id([str(v)])
            ov = overrides.get(iid)
            if ov and ov.code:
                groups[ov.code.upper()].append((v, parse(v.stem, code=ov.code.upper())))
                continue
            items.append(PlanItem(
                id=iid, status="unrecognized", code=None, versions=[], multi_part=False,
                vr=False, files=[PlanFile(str(v), v.name, _size(v))], folder=None,
                conflicts=[], action="skip", notes=["认不出番号，请手动填写"]))

        for code, members in groups.items():
            items.append(_group_item(code, members, folder, index, overrides))

        if small and big:
            # 预告片、广告：不导入，提示一下
            items[-1].notes.append(f"忽略了 {len(small)} 个小于 {min_bytes // 1024 // 1024} MB 的视频")
    return items


def _size(p: Path) -> int:
    try:
        return p.stat().st_size
    except OSError:
        return 0


def _group_item(code: str, members: list[tuple[Path, Parsed]], folder: Path,
                index: dict[str, list[str]], overrides: dict[str, Override]) -> PlanItem:
    iid = _item_id([str(v) for v, _ in members])
    ov = overrides.get(iid, Override())
    if ov.code and code_key(ov.code) != code_key(code):
        code = ov.code.upper()
        members = [(v, parse(v.stem, code=code)) for v, _ in members]

    # 多段的判断照搬 重命名.py：同一文件夹同番号 ≥2 个文件，且带分段字母、partN、S01E0n 或 VR 标记
    multi = len(members) >= 2 and (
        sum(p.letter is not None for _, p in members) >= 2
        or sum(p.part is not None for _, p in members) >= 2
        or sum(p.episode is not None for _, p in members) >= 2
        or sum(p.vr_marked for _, p in members) >= 2
    )
    notes: list[str] = []
    versions: list[str] = []
    if multi:
        # 多段时 `-C` 是第三段（A、B、C），不是中文字幕
        has_letters = any(p.letter for _, p in members)
        for _, p in members:
            for v in p.versions:
                if v == "C" and has_letters:
                    continue
                if v not in versions:
                    versions.append(v)

        def order(m):
            p = m[1]
            if p.episode is not None:
                return (0, p.episode)
            if p.letter is not None:
                return (1, ord(p.letter))
            if p.part is not None:
                return (2, p.part)
            return (3, m[0].name)
        members = sorted(members, key=order)
    else:
        if len(members) > 1:
            # 同一文件夹里同番号多个文件、又不像分段：只导入最大的，其他的提示出来
            members = sorted(members, key=lambda m: -_size(m[0]))
            notes.append(f"同番号有 {len(members)} 个文件，只导入最大的：{members[0][0].name}")
            members = members[:1]
        versions = list(members[0][1].versions)

    base = code + "".join(f"-{v}" for v in sorted(versions, key=["4K", "UC", "C"].index))
    files: list[PlanFile] = []
    for i, (v, _) in enumerate(members, start=1):
        stem = f"{base} S01E{i:02d}" if multi else base
        files.append(PlanFile(str(v), stem + v.suffix.lower(), _size(v), _sidecars(v, stem)))

    conflicts = sorted(index.get(code_key(code), []))
    action = ov.action or ("replace" if conflicts else "import")
    if action in ("replace", "keep") and not conflicts:
        action = "import"
    if action == "keep" and base in conflicts:
        notes.append(f"片库里已有同名文件夹 {base}，不能作为新版本保留，请选替换或跳过")
    return PlanItem(
        id=iid, status="skipped" if action == "skip" else "ready", code=code,
        versions=versions, multi_part=multi,
        vr=any(p.vr_marked for _, p in members), files=files, folder=base,
        conflicts=conflicts, action=action, notes=notes)


def _sidecars(video: Path, stem: str) -> list[tuple[str, str]]:
    """同名字幕（`ABP-123.srt`、`ABP-123.zh-CN.ass`）跟着改名。"""
    return sorted(
        (str(f), stem + f.name[len(video.stem):])
        for f in video.parent.iterdir()
        if f.suffix.lower() in SUBTITLE_EXTENSIONS and f.name.startswith(video.stem + ".")
    )
