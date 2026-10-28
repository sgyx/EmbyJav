"""片库体检：分类对、视频一律不动、移到备份能撤回。片库照摸底里见过的样子搭（docs/方案.md 第 11 节）。"""
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from importer import health

BACKEND = Path(__file__).resolve().parents[1]
BIG = 150 * 1024 * 1024


class Health(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name)
        self.library = root / "视频"
        self.backup = root / "_localemby_backup" / "cleanup"
        lib = self.library
        # 正常的片：不该出现在结果里
        self.file("ABF-017-C/ABF-017-C.mp4", BIG)
        self.file("ABF-017-C/movie.nfo")
        self.file("ABF-017-C/fanart.jpg")
        self.file("ABF-017-C/ABF-017-C.srt")
        self.file("OFJE-252/OFJE-252 S01E01.mp4", BIG)
        self.file("OFJE-252/tvshow.nfo")
        # 杂项
        self.file("ABF-017-C/Thumbs.db")
        self.file("ABF-017-C/ABF-017-C.torrent")
        self.file("ABF-017-C/._ABF-017-C.mp4", 4096)
        self.file("dsvr-1795/dsvr-1795 S01E01.mp4", BIG)
        self.file("dsvr-1795/dsvr-1795 S01E01_ADMIN_Oct-19-235354-2025_Conflict.nfo")
        # 没有视频的文件夹（整个算一项，里面的 Thumbs.db 不单列）
        self.file("OLD-001/movie.nfo")
        self.file("OLD-001/poster.jpg")
        self.file("OLD-001/Thumbs.db")
        (lib / "EMPTY-001").mkdir()
        # 只列出来的
        self.file("PRED-792/hhd800.com@PRED-792.mp4", BIG)
        self.file("PRED-792/hhd800.com@PRED-792.srt")
        self.file("杂/随便什么.mp4", BIG)
        self.file("ABC-123/ABC-123.mp4", 20 * 1024 * 1024)
        self.file("ABC-123/readme")
        self.file("XYZ-001/XYZ-001_PC_Oct-19-235354-2025_Conflict.mp4", BIG)
        self.file("XYZ-001/XYZ-001.mp4", BIG)
        # 少见格式的视频：文件夹里有不认识的文件，不能当成「没有视频」整个移走
        self.file("RARE-001/RARE-001.ogv", BIG)
        # 群晖自己的目录不看
        self.file("ABF-017-C/@eaDir/SYNOVIDEO_VIDEO_SCREENSHOT.jpg")

    def tearDown(self):
        self.tmp.cleanup()

    def file(self, rel, size=10):
        p = self.library / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        with p.open("wb") as f:
            f.truncate(size)

    def by_category(self):
        out = {}
        for f in health.scan(self.library).findings:
            out.setdefault(f.category, set()).add(f.path)
        return out

    def test_分类(self):
        got = self.by_category()
        self.assertEqual(got["junk"], {"ABF-017-C/Thumbs.db", "ABF-017-C/ABF-017-C.torrent",
                                       "ABF-017-C/._ABF-017-C.mp4"})
        self.assertEqual(got["conflict"], {"dsvr-1795/dsvr-1795 S01E01_ADMIN_Oct-19-235354-2025_Conflict.nfo"})
        self.assertEqual(got["orphan"], {"OLD-001", "EMPTY-001"})
        self.assertEqual(got["promo"], {"PRED-792/hhd800.com@PRED-792.mp4", "PRED-792/hhd800.com@PRED-792.srt"})
        self.assertEqual(got["unrecognized"], {"杂/随便什么.mp4"})
        self.assertEqual(got["small_video"], {"ABC-123/ABC-123.mp4"})
        self.assertEqual(got["conflict_video"], {"XYZ-001/XYZ-001_PC_Oct-19-235354-2025_Conflict.mp4"})
        self.assertEqual(got["unknown"], {"ABC-123/readme", "RARE-001/RARE-001.ogv"})

    def test_只移能移的_能撤回(self):
        findings = health.scan(self.library).findings
        # 客户端把所有 id 都传过来，也只有能移的几类会动
        result = health.clean(self.library, self.backup, [f.id for f in findings])
        moved = set(result["moved"])
        self.assertEqual(result["problems"], [])
        self.assertIn("OLD-001", moved)
        self.assertIn("ABF-017-C/Thumbs.db", moved)
        self.assertIn("dsvr-1795/dsvr-1795 S01E01_ADMIN_Oct-19-235354-2025_Conflict.nfo", moved)
        # 视频一个都没动
        self.assertTrue((self.library / "PRED-792/hhd800.com@PRED-792.mp4").exists())
        self.assertTrue((self.library / "XYZ-001/XYZ-001_PC_Oct-19-235354-2025_Conflict.mp4").exists())
        self.assertTrue((self.library / "ABC-123/ABC-123.mp4").exists())
        self.assertFalse((self.library / "OLD-001").exists())
        self.assertTrue((self.backup / result["batch"] / "files" / "OLD-001" / "movie.nfo").exists())
        self.assertNotIn("junk", self.by_category())
        self.assertEqual(health.latest(self.backup), result["batch"])

        undone = health.undo_latest(self.backup)
        self.assertEqual(undone["problems"], [])
        self.assertTrue((self.library / "OLD-001/movie.nfo").exists())
        self.assertTrue((self.library / "ABF-017-C/Thumbs.db").exists())
        self.assertIsNone(health.latest(self.backup))

    def test_只移选中的(self):
        findings = health.scan(self.library).findings
        torrent = next(f for f in findings if f.path.endswith(".torrent"))
        result = health.clean(self.library, self.backup, [torrent.id])
        self.assertEqual(result["moved"], ["ABF-017-C/ABF-017-C.torrent"])
        self.assertTrue((self.library / "ABF-017-C/Thumbs.db").exists())

    def test_命令行(self):
        settings = Path(self.tmp.name) / "settings.json"
        settings.write_text(json.dumps({"incoming": self.tmp.name, "library": str(self.library)}),
                            encoding="utf-8")

        def cli(*args):
            out = subprocess.run([sys.executable, str(BACKEND / "cli.py"), "--settings", str(settings), *args],
                                 capture_output=True, text=True, encoding="utf-8", env=os.environ)
            return out.returncode, json.loads(out.stdout.splitlines()[-1])

        code, report = cli("health")
        self.assertEqual(code, 0)
        self.assertIn("junk", [c["id"] for c in report["categories"]])
        self.assertIsNone(report["undoable"])
        ids = [f["id"] for f in report["findings"] if f["category"] == "junk"]
        code, result = cli("clean", "--ids", ",".join(ids))
        self.assertEqual(len(result["moved"]), 3)
        # 备份放在导入备份旁边（同一个共享里），不和导入的撤回混在一起
        self.assertTrue((Path(self.tmp.name) / "_localemby_backup" / "cleanup" / result["batch"]).is_dir())
        code, report = cli("health")
        self.assertEqual(report["undoable"], result["batch"])
        code, undone = cli("clean-undo")
        self.assertEqual(undone["problems"], [])
        code, err = cli("clean-undo")
        self.assertEqual(code, 1)
        self.assertIn("没有可以撤回", err["error"])


if __name__ == "__main__":
    unittest.main()
