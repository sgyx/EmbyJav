"""备份管理：列得对（能不能撤回、有没有视频、多大），只删认得的目录。"""
import json
import tempfile
import unittest
from pathlib import Path

from importer import backups


class Backups(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name) / "_localemby_backup"

    def tearDown(self):
        self.tmp.cleanup()

    def batch(self, kind, name, undone=False, files=()):
        d = self.root / kind / name
        d.mkdir(parents=True)
        (d / "manifest.json").write_text(json.dumps(
            {"batch": name, "created": "2026-10-28 12:00:00", "undone": undone,
             "steps": [], "items": [{}] * len(files)}), encoding="utf-8")
        for rel, size in files:
            p = d / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_bytes(b"x" * size)
        return d

    def test_列出(self):
        self.batch("import", "20261027-100000-aaaa", files=[("replaced/ABP-123/ABP-123.mp4", 100)])
        self.batch("import", "20261028-100000-bbbb", undone=True)
        self.batch("cleanup", "20261028-110000-cccc", files=[("files/X/Thumbs.db", 10), ("files/X/._X.mp4", 0)])
        (self.root / "series_nfo" / "OFJE-252").mkdir(parents=True)
        (self.root / "series_nfo" / "OFJE-252" / "tvshow.nfo").write_text("x")
        (self.root / "import" / "随便什么").mkdir()  # 名字对不上的不列、不删

        got = {(b.kind, b.name): b for b in backups.list_batches(self.root)}
        self.assertEqual(len(got), 4)
        old = got[("import", "20261027-100000-aaaa")]
        # 较新的那批已撤回，所以这批才是现在能撤回的
        self.assertTrue(old.undoable)
        self.assertEqual((old.videos, old.items), (1, 1))
        self.assertGreater(old.size, 100)
        self.assertFalse(got[("import", "20261028-100000-bbbb")].undoable)
        self.assertTrue(got[("cleanup", "20261028-110000-cccc")].undoable)
        # ._X.mp4 是 macOS 的附属文件，不算视频（2026-10-28 Windows 实测时被算成了 1 个视频）
        self.assertEqual(got[("cleanup", "20261028-110000-cccc")].videos, 0)
        self.assertEqual(got[("series_nfo", "all")].items, 1)

    def test_删除(self):
        d = self.batch("cleanup", "20261028-110000-cccc", files=[("files/X/Thumbs.db", 10)])
        backups.delete_batch(self.root, "cleanup", "20261028-110000-cccc")
        self.assertFalse(d.exists())
        (self.root / "series_nfo" / "A").mkdir(parents=True)
        backups.delete_batch(self.root, "series_nfo", "all")
        self.assertFalse((self.root / "series_nfo").exists())

    def test_不认得的不删(self):
        self.batch("import", "20261028-100000-bbbb")
        for kind, name in [("import", "../import"), ("import", ".."), ("视频", "20261028-100000-bbbb"),
                           ("series_nfo", "OFJE-252"), ("import", "20261028-100000-zzzz")]:
            with self.assertRaises((ValueError, FileNotFoundError), msg=f"{kind}/{name}"):
                backups.delete_batch(self.root, kind, name)
        self.assertTrue((self.root / "import" / "20261028-100000-bbbb").exists())


if __name__ == "__main__":
    unittest.main()
