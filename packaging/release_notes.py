#!/usr/bin/env python3
"""生成发布页的说明（release.md）：版本信息 + CHANGELOG.md 里这一版的内容 + 下载按钮表格。

照 FlClash 的发布页做的（用户 2026-10-28 定）：按钮是 shields.io 的小图片，外面包一层指向安装包的链接。
**只给 dist 里真有的文件画按钮**：某个平台这次没打出来，就不出现它那一行，不会留下点了 404 的链接。
仓库是私有的，shields.io 读不到下载次数，所以不放下载数的图。

用法（GitHub Actions 里，.github/workflows/release.yml）：
  python packaging/release_notes.py --dist dist --tag nightly --version 0.261028.42 --sha abc1234 --out release.md
  --tag 是发布用的标签（nightly 或 v1.2.3），下载链接指向它；正式版取 CHANGELOG 里 `## v1.2.3` 那一节，取不到就用「未发布」。
"""
from __future__ import annotations

import argparse
import datetime
import re
import sys
from pathlib import Path

REPO = "sgyx/EmbyJav"
ROOT = Path(__file__).resolve().parent.parent

#: (平台, 说明, [(文件名匹配, 按钮左半, 按钮右半, 颜色, 图标)])。文件名和各平台打包步骤里的命名对应。
PLATFORMS = [
    ("Windows", "双击安装，装到当前用户目录。带导入、刮削、片库体检", [
        (r"^EmbyJav-Setup-.*\.exe$", "Setup", "x64", "2d7d9a", "windows"),
    ]),
    ("macOS", "Apple 芯片和 Intel 都能用。没有签名，第一次打开会被拦下：到「系统设置 → 隐私与安全性」点「仍要打开」", [
        (r"^EmbyJav-.*-macos\.dmg$", "DMG", "Universal", "000000", "apple"),
    ]),
    ("Android", "手机和 Quest 3 选 ARMv8；老手机选 ARMv7；模拟器选 x64", [
        (r"^EmbyJav-.*-android-arm64-v8a\.apk$", "APK", "ARMv8", "168039", "android"),
        (r"^EmbyJav-.*-android-armeabi-v7a\.apk$", "APK", "ARMv7", "45bf55", "android"),
        (r"^EmbyJav-.*-android-x86_64\.apk$", "APK", "x64", "96ed89", "android"),
    ]),
]


def changelog_section(text: str, tag: str) -> str:
    """取 `## v1.2.3…` 那一节；nightly 或找不到时取 `## 未发布`。只要正文，不要标题行。"""
    sections = re.split(r"(?m)^## ", text)[1:]
    wanted = [tag] if tag.startswith("v") else []
    for want in wanted + ["未发布"]:
        for s in sections:
            title, _, body = s.partition("\n")
            if title.strip().split()[0].split("（")[0] == want:
                return body.strip()
    return ""


def badge(left: str, right: str, color: str, logo: str) -> str:
    def esc(s: str) -> str:
        return s.replace("-", "--").replace("_", "__").replace(" ", "%20")
    return f"https://img.shields.io/badge/{esc(left)}-{esc(right)}-{color}.svg?logo={logo}&style=for-the-badge"


def download_table(files: list[str], tag: str) -> str:
    rows = []
    for name, note, kinds in PLATFORMS:
        links = []
        for pattern, left, right, color, logo in kinds:
            for f in files:
                if re.match(pattern, f):
                    url = f"https://github.com/{REPO}/releases/download/{tag}/{f}"
                    links.append(f'<a href="{url}"><img src="{badge(left, right, color, logo)}" alt="{left} {right}"></a>')
        if links:
            rows.append(f"<tr><td><b>{name}</b></td><td>{'<br>'.join(links)}</td><td>{note}</td></tr>")
    if not rows:
        return "_这次没有打出安装包，看 Actions 的日志。_"
    return ("<table>\n<thead><tr><th>系统</th><th>下载</th><th>说明</th></tr></thead>\n<tbody>\n"
            + "\n".join(rows) + "\n</tbody>\n</table>")


def render(dist: Path, tag: str, version: str, sha: str, changelog: str, today: str | None = None) -> str:
    files = sorted(p.name for p in dist.iterdir() if p.is_file()) if dist.exists() else []
    day = today or datetime.date.today().isoformat()
    kind = "最新构建（main 分支最新一次，未正式发布）" if tag == "nightly" else "正式版"
    changes = changelog_section(changelog, tag) or "_这次没有写更新内容。_"
    return f"""<div align="center">

**EmbyJav {version}** · {kind} · {day} · 提交 [`{sha[:7]}`](https://github.com/{REPO}/commit/{sha})

</div>

## 更新内容

{changes}

## 下载

{download_table(files, tag)}

下载要先登录 GitHub（仓库是私有的）。全部更新记录见 [CHANGELOG.md](https://github.com/{REPO}/blob/main/CHANGELOG.md)。
"""


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--dist", required=True)
    p.add_argument("--tag", required=True)
    p.add_argument("--version", required=True)
    p.add_argument("--sha", required=True)
    p.add_argument("--out", required=True)
    a = p.parse_args()
    changelog = (ROOT / "CHANGELOG.md").read_text(encoding="utf-8")
    Path(a.out).write_text(render(Path(a.dist), a.tag, a.version, a.sha, changelog), encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
