#!/usr/bin/env python3
"""搭一个测试用的「下载文件夹 + 片库」，夜间测试导入、片库体检、备份时用，不碰真实片库。

视频是假的（按大小建的空文件，内容全是 0），番号是真的：导入时刮削照样能抓到资料、封面、字幕。
要和真实片库在同一个共享里（比如都在 Z: 盘），导入时的「同一共享内移动」才和真实情况一样。

用法（Windows）：
  py -3 tools\\make_test_sandbox.py Z:\\_embyjav_test --proxy http://127.0.0.1:7897
  py -3 tools\\make_test_sandbox.py Z:\\_embyjav_test --reset      删掉整个测试目录（只认本脚本建的）

建好后：
  Z:\\_embyjav_test\\临时\\      下载文件夹（几种典型的下载命名）
  Z:\\_embyjav_test\\视频\\      片库（有一部会和下载冲突，还有各种杂项给片库体检）
  Z:\\_embyjav_test\\settings_cli.json   直接给 embyjav-tool.exe 用的设置
备份会出现在 Z:\\_embyjav_test\\_localemby_backup\\（片库的上一级），也在测试目录里。
详细步骤见 docs/Windows夜间测试.md。
"""
from __future__ import annotations

import argparse
import json
import shutil
import sys
import tempfile
from pathlib import Path

MARKER = ".embyjav_test_sandbox"
MB = 1024 * 1024
#: 过导入的 100 MB 门槛（客户端的设置固定 100 MB）
BIG = 120 * MB

INCOMING = {
    # 转载站前缀 + 库里已有同番号 → 预览里是「冲突，默认替换」
    "hhd800.com@SSIS-001/hhd800.com@SSIS-001.mp4": BIG,
    # 根目录单文件，中文字幕版
    "ABF-017-C.mp4": BIG,
    # 多段：导入后是 OFJE-252 S01E01 / S01E02，写 tvshow.nfo
    "OFJE-252/OFJE-252 part1.mp4": BIG,
    "OFJE-252/OFJE-252 part2.mp4": BIG,
    # 认不出番号 → 要在导入页手动填
    "随便下的/random_video.mp4": BIG,
    # 还在下载：一个下完了、一个还是迅雷临时文件 → 整个文件夹先不导入
    "MIDV-001/MIDV-001.mp4": BIG,
    "MIDV-001/MIDV-001-2.mp4.xltd": 1 * MB,
    # 小于 100 MB → 当作预告片，不导入
    "预告/SSIS-002.mp4": 5 * MB,
}

LIBRARY = {
    "SSIS-001/SSIS-001.mp4": BIG,
    "SSIS-001/movie.nfo": 0,
    "SSIS-001/poster.jpg": 0,
    # 杂项
    "ABP-100/ABP-100.mp4": BIG,
    "ABP-100/movie.nfo": 0,
    "ABP-100/Thumbs.db": 0,
    "ABP-100/ABP-100.torrent": 0,
    "ABP-100/._ABP-100.mp4": 0,
    # 没有视频的文件夹
    "OLD-001/movie.nfo": 0,
    "OLD-001/poster.jpg": 0,
    # 同步冲突文件
    "dsvr-1795/dsvr-1795 S01E01.mp4": BIG,
    "dsvr-1795/tvshow.nfo": 0,
    "dsvr-1795/dsvr-1795 S01E01_ADMIN_Oct-19-235354-2025_Conflict.nfo": 0,
    # 只列出不处理的
    "PRED-792/hhd800.com@PRED-792.mp4": BIG,
    "ABC-123/ABC-123.mp4": 20 * MB,
    "ABC-123/readme": 0,
}

NFO = '<?xml version="1.0" encoding="utf-8"?><movie><title>测试用</title><num>{code}</num></movie>'


def make(root: Path, files: dict[str, int]) -> None:
    for rel, size in files.items():
        p = root / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        if p.suffix == ".nfo":
            p.write_text(NFO.format(code=p.parent.name), encoding="utf-8")
            continue
        with p.open("wb") as f:
            f.truncate(size)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("root", help="测试目录，比如 Z:\\_embyjav_test")
    parser.add_argument("--proxy", default="", help="刮削用的代理，比如 http://127.0.0.1:7897")
    parser.add_argument("--reset", action="store_true", help="删掉整个测试目录")
    args = parser.parse_args()
    root = Path(args.root)

    if args.reset:
        if not root.exists():
            print(f"{root} 不存在，不用删")
            return 0
        if not (root / MARKER).exists():
            print(f"{root} 不是本脚本建的（没有 {MARKER}），不删")
            return 1
        shutil.rmtree(root)
        print(f"已删除 {root}")
        return 0

    if root.exists() and any(root.iterdir()):
        print(f"{root} 已经有东西了。要重建先加 --reset 删掉")
        return 1
    root.mkdir(parents=True, exist_ok=True)
    (root / MARKER).write_text("make_test_sandbox.py 建的测试目录，可以整个删掉\n", encoding="utf-8")
    incoming, library = root / "临时", root / "视频"
    make(incoming, INCOMING)
    make(library, LIBRARY)
    settings = {
        "incoming": str(incoming),
        "library": str(library),
        # 刮削的工作目录放本机临时目录，和客户端一样不放 NAS
        "work": str(Path(tempfile.gettempdir()) / "embyjav_test_work"),
        "scraper": {"proxy": args.proxy, "subtitles": True, "highres_cover": False},
    }
    (root / "settings_cli.json").write_text(json.dumps(settings, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"测试目录建好了：{root}")
    print(f"  下载文件夹：{incoming}")
    print(f"  片库：{library}")
    print(f"  命令行设置：{root / 'settings_cli.json'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
