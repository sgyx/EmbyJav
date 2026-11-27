#!/usr/bin/env python3
"""导入的命令行入口。Windows 版客户端按需启动它（不常驻、不开端口），读它打印的 JSON。
打包后是 embyjav-tool.exe，用户看不到它；开发时用 python backend/cli.py。

  cli.py --settings 设置.json status
  cli.py --settings 设置.json plan
  cli.py --settings 设置.json override ID [--code ABP-123] [--action replace|keep|skip|auto]
  cli.py --settings 设置.json import [--ids ID,ID]
  cli.py --settings 设置.json undo
  cli.py --settings 设置.json health                 片库体检（只读）
  cli.py --settings 设置.json clean --ids ID,ID      选中的杂项移到备份
  cli.py --settings 设置.json clean-undo             撤回最近一次清理
  cli.py --settings 设置.json backups                列出备份
  cli.py --settings 设置.json releases --request 文件  检查订阅演员的新片（请求文件：{"actors": [{name, source_id, since}]}）
  cli.py --settings 设置.json backup-delete 类型 批次  删掉一批备份（真的删）
  cli.py --settings 设置.json sites                  刮削站点和默认地址（设置页「站点地址」用，设置文件可以不完整）

设置文件由客户端写（字段见 docs/backend/import.md「设置」），不读 .env。
输出约定（客户端按这个读）：stdout 每行一个 JSON。
  import 执行中打印 {"progress": "…"}，最后一行是结果；其他命令只打印一行结果。
  出错时打印 {"error": "原因"}，退出码 1。
"""
from __future__ import annotations

import argparse
import importlib.util
import json
import logging
import os
import re
import sys
import time
from contextlib import contextmanager
from dataclasses import asdict
from pathlib import Path
from tempfile import NamedTemporaryFile

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

from importer.service import ImportService, settings_from_json, sites  # noqa: E402


def emit(obj) -> None:
    print(json.dumps(obj, ensure_ascii=False), flush=True)


def _test_scraper():
    """只给测试用：EMBYJAV_TEST_SCRAPER 指向一个带 scrape(item, out, say) 的 .py，代替真的联网刮削。"""
    path = os.environ.get("EMBYJAV_TEST_SCRAPER")
    if not path:
        return None
    spec = importlib.util.spec_from_file_location("embyjav_test_scraper", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod.scrape


def _read_json(path: str):
    # utf-8-sig：Windows PowerShell 5.1 的 `Out-File -Encoding utf8` 会写 BOM，
    # 手写的设置 / 请求文件照样能读（客户端自己写的不带 BOM）
    return json.loads(Path(path).read_text(encoding="utf-8-sig"))


class _ScrapeLogFormatter(logging.Formatter):
    # 站点异常也可能带完整 URL。保留域名和路径供排查，避免把 URL 中的凭据和签名留在可分享的日志里。
    _url = re.compile(
        r"(https?|socks[45]h?)://([^/?#\s\x22\x27<>]+)(/[^?#\s\x22\x27<>]*)?(?:[?#][^\s\x22\x27<>]*)?",
        re.I)
    _relative_request_url = re.compile(r"(\burl: /[^?#\s]*)[?#]\S+")

    def format(self, record: logging.LogRecord) -> str:
        message = self._url.sub(
            lambda m: f"{m[1]}://{m[2].rsplit('@', 1)[-1]}{m[3] or ''}", super().format(record))
        return self._relative_request_url.sub(r"\1", message)


@contextmanager
def _scrape_log(directory: Path):
    """每批用一个独立文件，同时运行的导入不会争用同一个日志。"""
    try:
        directory.mkdir(parents=True, exist_ok=True)
        stream = NamedTemporaryFile(mode="w", encoding="utf-8", errors="backslashreplace",
                                    dir=directory, prefix=time.strftime("scrape-%Y%m%d-%H%M%S-"),
                                    suffix=".log", delete=False)
    except OSError as e:
        logging.getLogger("javsp.scrape").warning("无法写入本地刮削日志：%s", e)
        yield
        return
    with stream:
        handler = logging.StreamHandler(stream)
        handler.setFormatter(_ScrapeLogFormatter("%(asctime)s %(levelname)s %(message)s"))
        logger = logging.getLogger("javsp.scrape")
        level = logger.level
        logger.addHandler(handler)
        logger.setLevel(logging.DEBUG)
        try:
            yield
        finally:
            logger.removeHandler(handler)
            logger.setLevel(level)
            handler.close()


def main(argv: list[str] | None = None) -> int:
    # 打包成无窗口程序（避免每次调用都闪一个黑色命令行窗口）时，Python 可能没给 sys.stdout；
    # 客户端是用管道启动的，句柄其实在，直接按文件描述符打开
    for name, fd in (("stdout", 1), ("stderr", 2)):
        if getattr(sys, name) is None:
            try:
                setattr(sys, name, open(fd, "w", encoding="utf-8", closefd=False))
            except OSError:
                setattr(sys, name, open(os.devnull, "w", encoding="utf-8"))
    # Windows 控制台默认 GBK；客户端按 UTF-8 读（stderr 也是：出错时客户端显示它的最后一行）
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8", errors="replace")
    # 逐请求的 DEBUG 只留在本地文件，客户端继续从 stderr 读取原有的诊断信息。
    console = logging.StreamHandler(sys.stderr)
    console.setLevel(logging.INFO)
    logging.basicConfig(level=logging.INFO, handlers=[console], format="%(name)s %(levelname)s %(message)s")
    parser = argparse.ArgumentParser(description="EmbyJav 导入")
    parser.add_argument("--settings", required=True, help="客户端写的设置文件（JSON）")
    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("status")
    sub.add_parser("plan")
    ov = sub.add_parser("override")
    ov.add_argument("id")
    ov.add_argument("--code")
    ov.add_argument("--action", choices=["replace", "keep", "skip", "auto"])
    imp = sub.add_parser("import")
    imp.add_argument("--ids", help="逗号分隔；不给就导入预览里全部可导入的")
    sub.add_parser("undo")
    sub.add_parser("health")
    cl = sub.add_parser("clean")
    cl.add_argument("--ids", required=True, help="逗号分隔，体检结果里的 id")
    sub.add_parser("clean-undo")
    sub.add_parser("backups")
    rel = sub.add_parser("releases")
    rel.add_argument("--request", required=True, help="客户端写的请求文件（JSON），演员名里有日文，不放命令行")
    bd = sub.add_parser("backup-delete")
    bd.add_argument("kind")
    bd.add_argument("name")
    sub.add_parser("sites")
    args = parser.parse_args(argv)

    try:
        if args.cmd == "sites":
            # 设置页还没填文件夹时也要能列出来，所以不建 ImportService
            emit({"sites": sites()})
            return 0
        data = _read_json(args.settings)
        default_work = Path(args.settings).resolve().parent / "work"
        service = ImportService(settings_from_json(data, default_work), scraper=_test_scraper())
        if args.cmd == "status":
            emit(service.status())
        elif args.cmd == "plan":
            emit({"items": [i.to_json() for i in service.plan()]})
        elif args.cmd == "override":
            items = service.override(
                args.id, code=args.code, set_code=args.code is not None,
                action=None if args.action == "auto" else args.action,
                set_action=args.action is not None)
            emit({"items": [i.to_json() for i in items]})
        elif args.cmd == "import":
            ids = args.ids.split(",") if args.ids else None
            with _scrape_log(Path(args.settings).resolve().parent / "logs"):
                result = service.run(ids, progress=lambda s: emit({"progress": s}))
            emit({"batch": result.batch, "results": [asdict(r) for r in result.items]})
        elif args.cmd == "undo":
            emit(service.undo_latest())
        elif args.cmd == "health":
            emit(service.health())
        elif args.cmd == "clean":
            emit(service.clean([i for i in args.ids.split(",") if i]))
        elif args.cmd == "clean-undo":
            emit(service.undo_clean())
        elif args.cmd == "backups":
            emit(service.backups())
        elif args.cmd == "releases":
            request = _read_json(args.request)
            emit(service.releases(request.get("actors") or [], progress=lambda s: emit({"progress": s})))
        elif args.cmd == "backup-delete":
            emit(service.delete_backup(args.kind, args.name))
    except Exception as e:  # 客户端只认 {"error"}；详细堆栈打到 stderr 方便排查
        import traceback
        traceback.print_exc()
        emit({"error": str(e)})
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
