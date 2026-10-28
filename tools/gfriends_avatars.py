#!/usr/bin/env python3
"""演员头像：统计 Emby 里的头像覆盖率，缺的用 Gfriends 头像库补（P3 设计决定第 5 条）。

默认只读：统计、找出缺头像和「外链坏头像」的演员、在 Gfriends 里能找到几位，写报告。
--apply 才上传，先写备份清单；--rollback 删掉本脚本上传过的头像。

改的是 Emby 的演员图片（存在 Emby 自己的元数据目录），不碰 NAS 上的视频和 NFO。

外链坏头像：有些演员的图片在 Emby 里只是一个外部网址（如 seejav.cyou），NAS 不走代理连不上，
Emby 取图时直接返回 500，客户端只能显示灰色占位。这类也用 Gfriends 的图替换。

用法（Windows，需要能访问 GitHub，走系统代理即可）：
  py -3 tools\\gfriends_avatars.py                  只读：写 _survey\\avatar_report.md
  py -3 tools\\gfriends_avatars.py --apply          上传（建议先加 --limit 20 试一次）
  py -3 tools\\gfriends_avatars.py --rollback       删掉本脚本上传的头像
选项：
  --library 视频      只看这个媒体库里的演员（默认「视频」）
  --limit N           只处理前 N 位（按作品数从多到少）
"""
from __future__ import annotations

import argparse
import base64
import json
import sys
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass, field

from common import SURVEY_DIR, load_env
from survey_emby import Emby

GFRIENDS = "https://raw.githubusercontent.com/gfriends/gfriends/master"
TREE_CACHE = SURVEY_DIR / "gfriends_Filetree.json"
TREE_MAX_AGE = 7 * 24 * 3600
BACKUP_DIR = SURVEY_DIR / "avatar_backup"
MANIFEST = BACKUP_DIR / "manifest.json"
REPORT = SURVEY_DIR / "avatar_report.md"


@dataclass
class Actor:
    id: str
    name: str
    image_tag: str | None
    works: int = 0
    # none：没有头像；ok：本地头像；external_ok / external_broken：外部网址，能取到 / 取不到
    state: str = "none"
    image_path: str = ""
    gfriends: str | None = None
    extra: dict = field(default_factory=dict)


# ---------- Emby ----------

class AvatarEmby(Emby):
    def raw(self, method: str, path: str, data: bytes | None = None,
            content_type: str | None = None, timeout: int = 60) -> tuple[int, bytes]:
        headers = {"X-Emby-Authorization": self.auth, "X-Emby-Token": self.token}
        if content_type:
            headers["Content-Type"] = content_type
        request = urllib.request.Request(self.base + path, data=data, headers=headers, method=method)
        try:
            with urllib.request.urlopen(request, timeout=timeout) as response:
                return response.status, response.read()
        except urllib.error.HTTPError as e:
            return e.code, e.read()

    def library_id(self, name: str) -> str:
        views = self.get(f"/Users/{self.user_id}/Views").get("Items", [])
        for v in views:
            if v.get("Name") == name:
                return v["Id"]
        names = "、".join(v.get("Name", "") for v in views)
        raise SystemExit(f"找不到媒体库「{name}」，现有：{names}")

    def actors(self, library_id: str) -> list[Actor]:
        actors: dict[str, Actor] = {}
        for item in self.items(self.user_id, ParentId=library_id, Recursive="true",
                               IncludeItemTypes="Movie,Series", Fields="People"):
            for p in item.get("People") or []:
                if p.get("Type") != "Actor" or not p.get("Id"):
                    continue
                a = actors.setdefault(p["Id"], Actor(p["Id"], p.get("Name", ""), p.get("PrimaryImageTag")))
                a.works += 1
        return sorted(actors.values(), key=lambda a: -a.works)

    def classify(self, actor: Actor) -> None:
        """有头像的再看图片存在哪：本地文件，还是只是一个外部网址。外部网址实际取一次图判断坏没坏。"""
        if not actor.image_tag:
            actor.state = "none"
            return
        infos = self.get(f"/Items/{actor.id}/Images") or []
        primary = next((i for i in infos if i.get("ImageType") == "Primary"), None)
        actor.image_path = (primary or {}).get("Path") or ""
        if not actor.image_path.lower().startswith(("http://", "https://")):
            actor.state = "ok"
            return
        status, _ = self.raw("GET", f"/Items/{actor.id}/Images/Primary?maxWidth=60", timeout=30)
        actor.state = "external_ok" if status == 200 else "external_broken"

    def upload(self, item_id: str, image: bytes, content_type: str) -> int:
        # Emby 的上传接口要的是 base64 文本，不是原始字节
        status, _ = self.raw("POST", f"/Items/{item_id}/Images/Primary",
                             base64.b64encode(image), content_type)
        return status

    def delete_image(self, item_id: str) -> int:
        status, _ = self.raw("DELETE", f"/Items/{item_id}/Images/Primary")
        if status == 405:
            status, _ = self.raw("POST", f"/Items/{item_id}/Images/Primary/Delete")
        return status


# ---------- Gfriends ----------

def norm_name(name: str) -> str:
    """全角转半角、去空格。Gfriends 的文件名是日文名，和 JavSP 写进 NFO 的一致。"""
    return "".join(unicodedata.normalize("NFKC", name).split())


def name_variants(name: str) -> list[str]:
    """「名前（旧名）」这样带括号的，也试试括号外和括号里的名字。"""
    n = norm_name(name)
    out = [n]
    for open_, close in (("(", ")"), ("（", "）")):
        if open_ in n and n.endswith(close):
            head, _, tail = n[:-1].partition(open_)
            out += [head, tail]
    return [v for v in dict.fromkeys(out) if v]


def load_tree() -> dict:
    if TREE_CACHE.exists() and time.time() - TREE_CACHE.stat().st_mtime < TREE_MAX_AGE:
        return json.loads(TREE_CACHE.read_text(encoding="utf-8"))
    print("下载 Gfriends 索引（约 6 MB）…")
    with urllib.request.urlopen(f"{GFRIENDS}/Filetree.json", timeout=120) as response:
        raw = response.read()
    TREE_CACHE.parent.mkdir(parents=True, exist_ok=True)
    TREE_CACHE.write_bytes(raw)
    return json.loads(raw)


def build_index(tree: dict) -> dict[str, str]:
    """名字 → 图片地址。同一个人在多个厂牌目录里都有时，优先 AI-Fix（放大修复过的），
    其次按 Filetree 里的目录顺序取第一个。"""
    index: dict[str, str] = {}
    for folder, files in tree.get("Content", {}).items():
        for key, value in files.items():
            name = norm_name(key.rsplit(".", 1)[0])
            filename = value.split("?", 1)[0]
            url = f"{GFRIENDS}/Content/{urllib.parse.quote(folder)}/{urllib.parse.quote(filename)}"
            if name not in index or ("AI-Fix" in filename and "AI-Fix" not in index[name]):
                index[name] = url
    return index


def match(actor: Actor, index: dict[str, str]) -> str | None:
    return next((index[v] for v in name_variants(actor.name) if v in index), None)


# ---------- 报告 ----------

STATE_LABEL = {
    "ok": "有头像（本地）",
    "external_ok": "外部网址，能取到",
    "external_broken": "外部网址，取不到（客户端显示灰色占位）",
    "none": "没有头像",
}


# 要补的：没有头像，或者外部网址取不到
FIX_STATES = ("none", "external_broken")


def needs_fix(a: Actor) -> bool:
    return a.state in FIX_STATES


def write_report(actors: list[Actor], library: str) -> None:
    total = len(actors)
    lines = [f"# 演员头像覆盖率（媒体库「{library}」）", "", f"演员 {total} 位（按作品数统计，只算 Actor）。", "",
             "| 状态 | 人数 | 其中 Gfriends 能补 |", "|---|---|---|"]
    for state, label in STATE_LABEL.items():
        group = [a for a in actors if a.state == state]
        hits = sum(1 for a in group if a.gfriends)
        lines.append(f"| {label} | {len(group)} | {hits if state in FIX_STATES else '—'} |")
    todo = [a for a in actors if needs_fix(a)]
    lines += ["", f"需要补的 {len(todo)} 位里，Gfriends 能找到 {sum(1 for a in todo if a.gfriends)} 位。", "",
              "## 需要补的演员（按作品数）", "", "| 演员 | 作品数 | 现状 | Gfriends |", "|---|---|---|---|"]
    for a in todo:
        lines.append(f"| {a.name} | {a.works} | {STATE_LABEL[a.state]} | {'有' if a.gfriends else '没有'} |")
    broken = [a for a in actors if a.state.startswith("external")]
    if broken:
        lines += ["", "## 外部网址头像", "", "| 演员 | 能否取到 | 网址 |", "|---|---|---|"]
        for a in broken:
            lines.append(f"| {a.name} | {'能' if a.state == 'external_ok' else '不能'} | {a.image_path} |")
    REPORT.parent.mkdir(parents=True, exist_ok=True)
    REPORT.write_text("\n".join(lines) + "\n", encoding="utf-8")


# ---------- 执行与还原 ----------

def download(url: str) -> tuple[bytes, str]:
    with urllib.request.urlopen(url, timeout=60) as response:
        return response.read(), response.headers.get_content_type() or "image/jpeg"


def save_manifest(entries: list[dict]) -> None:
    BACKUP_DIR.mkdir(parents=True, exist_ok=True)
    MANIFEST.write_text(json.dumps({"uploaded": entries}, ensure_ascii=False, indent=1), encoding="utf-8")


def apply(emby: AvatarEmby, actors: list[Actor]) -> list[str]:
    if MANIFEST.exists():
        raise SystemExit(f"已经执行过（{MANIFEST}），如需重做请先 --rollback")
    todo = [a for a in actors if needs_fix(a) and a.gfriends]
    entries: list[dict] = []
    lines: list[str] = []
    for n, a in enumerate(todo, 1):
        try:
            image, content_type = download(a.gfriends)
        except Exception as e:  # 单个下载失败不影响其他人
            lines.append(f"[跳过] {a.name}：下载失败 {e}")
            continue
        # 先记清单再上传：上传到一半中断时，还原也能找到它
        entries.append({"id": a.id, "name": a.name, "before": a.state,
                        "before_path": a.image_path, "source": a.gfriends})
        save_manifest(entries)
        status = emby.upload(a.id, image, content_type)
        if status >= 300:
            lines.append(f"[失败] {a.name}：Emby 返回 {status}")
        else:
            lines.append(f"[完成] {a.name}")
        print(f"\r{n}/{len(todo)}", end="", flush=True)
    print()
    return lines


def rollback(emby: AvatarEmby) -> list[str]:
    if not MANIFEST.exists():
        raise SystemExit(f"没有找到备份清单 {MANIFEST}，没有可还原的")
    entries = json.loads(MANIFEST.read_text(encoding="utf-8"))["uploaded"]
    lines = []
    for e in entries:
        status = emby.delete_image(e["id"])
        note = ""
        if e["before"] == "external_broken":
            # 原来的外部网址本来就取不到，删掉后就是没有头像；Emby 刷新这位演员的资料会重新写回网址
            note = "（原来是取不到的外部网址，现在为没有头像）"
        lines.append(f"[{'已删除' if status < 300 else f'失败 {status}'}] {e['name']}{note}")
    MANIFEST.rename(MANIFEST.with_name(f"manifest.rolledback.{int(time.time())}.json"))
    return lines


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--apply", action="store_true")
    group.add_argument("--rollback", action="store_true")
    parser.add_argument("--library", default="视频")
    parser.add_argument("--limit", type=int)
    args = parser.parse_args()

    env = load_env()
    emby = AvatarEmby(env["EMBY_URL"], env["EMBY_USER"], env["EMBY_PASSWORD"])
    try:
        if args.rollback:
            lines = rollback(emby)
        else:
            actors = emby.actors(emby.library_id(args.library))
            if args.limit:
                actors = actors[: args.limit]
            print(f"演员 {len(actors)} 位，检查头像…")
            for n, a in enumerate(actors, 1):
                emby.classify(a)
                if n % 50 == 0:
                    print(f"\r{n}/{len(actors)}", end="", flush=True)
            print()
            index = build_index(load_tree())
            for a in actors:
                a.gfriends = match(a, index)
            write_report(actors, args.library)
            todo = [a for a in actors if needs_fix(a)]
            hits = [a for a in todo if a.gfriends]
            lines = [f"演员 {len(actors)} 位，需要补 {len(todo)} 位，Gfriends 能找到 {len(hits)} 位。",
                     f"报告：{REPORT}"]
            if args.apply:
                lines += apply(emby, actors)
                lines.append(f"备份清单：{MANIFEST}（--rollback 用）")
            else:
                lines.append("这是预览，加 --apply 才会上传。")
    finally:
        emby.logout()
    print("\n".join(lines))
    return 0


if __name__ == "__main__":
    sys.exit(main())
