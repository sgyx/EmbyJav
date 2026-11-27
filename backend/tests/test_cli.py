"""命令行入口：客户端就是这样调用的（设置文件 + 子命令）。用假的刮削跑一遍 状态 → 预览 → 改番号 → 导入 → 撤回。"""
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

BACKEND = Path(__file__).resolve().parents[1]
FAKE_SCRAPER = BACKEND / "tests" / "fake_scraper.py"
FAKE_RELEASES = BACKEND / "tests" / "fake_releases.py"


class Cli(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name)
        self.incoming, self.library = root / "临时", root / "视频"
        self.incoming.mkdir()
        self.library.mkdir()
        self.settings_file = root / "settings.json"
        self.settings = {"incoming": str(self.incoming), "library": str(self.library),
                         "scraper": {"proxy": "", "subtitles": True}}
        self.env = {**os.environ, "EMBYJAV_TEST_SCRAPER": str(FAKE_SCRAPER),
                    "EMBYJAV_TEST_RELEASES": str(FAKE_RELEASES)}
        exe = os.environ.get("EMBYJAV_TEST_TOOL")
        self.command = [exe] if exe else [sys.executable, str(BACKEND / "cli.py")]
        # Windows 打包测试沿用客户端的启动方式，不分配控制台窗口，三条标准流都用管道。
        self.creationflags = subprocess.CREATE_NO_WINDOW if exe and os.name == "nt" else 0

    def tearDown(self):
        self.tmp.cleanup()

    def cli(self, *args):
        self.settings_file.write_text(json.dumps(self.settings, ensure_ascii=False), encoding="utf-8")
        out = self.invoke(*args)
        lines = [json.loads(line) for line in out.stdout.splitlines() if line.strip()]
        self.assertTrue(lines, out.stderr or f"导入工具未输出 JSON（退出码 {out.returncode}）")
        return out.returncode, lines

    def invoke(self, *args):
        return subprocess.run([*self.command, "--settings", str(self.settings_file), *args], env=self.env,
                              input="", capture_output=True, encoding="utf-8", creationflags=self.creationflags,
                              timeout=30)

    def add(self, rel, size=150 * 1024 * 1024):
        p = self.incoming / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        with p.open("wb") as f:
            f.truncate(size)  # 稀疏文件，过 100 MB 门槛又不占空间
        return p

    def test_全流程(self):
        self.add("hhd800.com@ABP-123/hhd800.com@ABP-123.mp4")
        self.add("abc/random.mp4")
        code, [st] = self.cli("status")
        self.assertEqual((code, st["pending"], st["unrecognized"], st["undoable"]), (0, 1, 1, None))

        _, [plan] = self.cli("plan")
        unknown = next(i for i in plan["items"] if i["status"] == "unrecognized")
        _, [plan] = self.cli("override", unknown["id"], "--code", "mkbd-s120")
        self.assertIn("MKBD-S120", [i["code"] for i in plan["items"]])

        code, lines = self.cli("import")
        self.assertEqual(code, 0)
        self.assertTrue(any("progress" in line for line in lines))
        done = sorted(r["code"] for r in lines[-1]["results"] if r["status"] == "done")
        self.assertEqual(done, ["ABP-123", "MKBD-S120"])
        folder = self.library / "ABP-123"
        self.assertEqual(sorted(p.name for p in folder.iterdir()),
                         ["ABP-123.mp4", "ABP-123.srt", "fanart.jpg", "movie.nfo", "poster.jpg"])

        _, [st] = self.cli("status")
        self.assertIsNotNone(st["undoable"])
        code, [res] = self.cli("undo")
        self.assertEqual((code, res["problems"]), (0, []))
        self.assertTrue((self.incoming / "abc" / "random.mp4").exists())

        code, [res] = self.cli("undo")
        self.assertEqual((code, res), (1, {"error": "没有可以撤回的批次"}))

    def test_没设置文件夹给出中文原因(self):
        self.settings["incoming"] = ""
        code, [res] = self.cli("status")
        self.assertEqual((code, res["error"]), (1, "还没设置下载文件夹"))

    def test_每次导入单独写本地刮削日志(self):
        incoming = self.add("NOPE-001.mp4")
        logs = self.settings_file.parent / "logs"
        self.cli("plan")
        self.assertFalse(logs.exists())

        for _ in range(2):
            code, lines = self.cli("import")
            self.assertEqual((code, lines[-1]["results"][0]["status"]), (0, "failed"))
        paths = list(logs.glob("scrape-*.log"))
        self.assertEqual(len(paths), 2)
        for path in paths:
            self.assertIn("NOPE-001 刮削失败：3 个站点都没找到这部片", path.read_text(encoding="utf-8"))
        self.assertTrue(incoming.exists())

    def test_设置文件带_BOM_也能读(self):
        # Windows PowerShell 5.1 的 Out-File -Encoding utf8 会写 BOM（2026-10-28 Windows 实测）
        self.settings_file.write_bytes(b"\xef\xbb\xbf" + json.dumps(self.settings).encode("utf-8"))
        out = self.invoke("status")
        self.assertEqual(out.returncode, 0, out.stdout)
        self.assertEqual(json.loads(out.stdout.splitlines()[-1])["pending"], 0)

    def test_检查新片输出进度和结果(self):
        request = self.settings_file.with_name("releases.json")
        request.write_text(json.dumps({"actors": [{"name": "三上悠亜"}, {"name": "坏网站"}]}), encoding="utf-8")
        code, lines = self.cli("releases", "--request", str(request))
        self.assertEqual(code, 0)
        self.assertEqual(lines[:2], [{"progress": "三上悠亜（1/2）"}, {"progress": "坏网站（2/2）"}])
        first, second = lines[-1]["actors"]
        self.assertEqual(first["releases"][0]["code"], "SONE-999")
        self.assertEqual(second["error"], "检查失败：网站打不开")

    def test_站点列表不要求设置完整(self):
        self.settings["incoming"] = ""
        code, [res] = self.cli("sites")
        self.assertEqual(code, 0)
        javdb = next(s for s in res["sites"] if s["id"] == "javdb")
        self.assertEqual((javdb["default_url"], javdb["enabled"]), ("https://javdb.com", True))


if __name__ == "__main__":
    unittest.main()
