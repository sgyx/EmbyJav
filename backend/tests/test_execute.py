"""执行与撤回：用假的刮削跑一整批，再撤回，文件要回到原样。"""
import json
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

from importer.execute import Settings, latest_batch, run_batch, undo
from importer.plan import Override, build_plan
from tests.fake_scraper import scrape as fake_scraper


class Execute(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name)
        self.s = Settings(incoming=root / "临时", library=root / "视频",
                          backup=root / "_localemby_backup" / "import", work=root / "work")
        self.s.incoming.mkdir()
        self.s.library.mkdir()
        self.refreshed = 0

    def tearDown(self):
        self.tmp.cleanup()

    def add(self, rel, data=b"video"):
        p = self.s.incoming / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(data)
        return p

    def snapshot(self):
        root = Path(self.tmp.name)
        return sorted(str(p.relative_to(root)) for p in root.rglob("*")
                      if p.is_file() and "_localemby_backup" not in p.parts)

    def run_all(self, overrides=None):
        items = build_plan(self.s.incoming, self.s.library, overrides=overrides, min_bytes=1)
        return items, run_batch(self.s, items, scraper=fake_scraper,
                                refresh=lambda: setattr(self, "refreshed", self.refreshed + 1))

    def test_单文件_改名移入_写NFO海报字幕_拆开脏标签(self):
        self.add("hhd800.com@ABP-123/hhd800.com@ABP-123.mp4")
        _, result = self.run_all()
        self.assertEqual([r.status for r in result.items], ["done"])
        folder = self.s.library / "ABP-123"
        self.assertEqual(sorted(p.name for p in folder.iterdir()),
                         ["ABP-123.mp4", "ABP-123.srt", "fanart.jpg", "movie.nfo", "poster.jpg"])
        tags = [t.text for t in ET.parse(folder / "movie.nfo").getroot().findall("tag")]
        self.assertEqual(tags, ["巨乳", "中出"])
        self.assertEqual(self.refreshed, 1)

    def test_多段_生成tvshow_nfo_不下字幕(self):
        for letter in "AB":
            self.add(f"DSVR-1760/DSVR-1760-{letter}.mp4")
        self.run_all()
        folder = self.s.library / "DSVR-1760"
        names = sorted(p.name for p in folder.iterdir())
        self.assertEqual(names, ["DSVR-1760 S01E01.mp4", "DSVR-1760 S01E02.mp4",
                                 "fanart.jpg", "poster.jpg", "tvshow.nfo"])
        root = ET.parse(folder / "tvshow.nfo").getroot()
        self.assertEqual(root.tag, "tvshow")
        self.assertIsNone(root.find("season"))

    def test_中文字幕版不再下字幕(self):
        self.add("ABP-124-C/ABP-124-C.mp4")
        self.run_all()
        self.assertFalse((self.s.library / "ABP-124-C" / "ABP-124-C.srt").exists())

    def test_刮不到的留在待导入(self):
        src = self.add("NOPE-001/NOPE-001.mp4")
        _, result = self.run_all()
        self.assertEqual(result.items[0].status, "failed")
        self.assertTrue(src.exists())
        self.assertEqual(self.refreshed, 0)

    def test_替换_旧版本进备份_撤回后全部复原(self):
        old = self.s.library / "ABP-200"
        old.mkdir()
        (old / "ABP-200.mp4").write_bytes(b"old")
        self.add("ABP-200-C/ABP-200-C.mp4")
        before = self.snapshot()
        _, result = self.run_all()
        self.assertEqual(result.items[0].status, "done")
        self.assertFalse(old.exists())
        self.assertTrue((self.s.library / "ABP-200-C" / "ABP-200-C.mp4").exists())

        manifest = latest_batch(self.s.backup)
        self.assertIsNotNone(manifest)
        self.assertEqual(undo(manifest, refresh=lambda: None), [])
        self.assertEqual(self.snapshot(), before)
        self.assertTrue(json.loads(manifest.read_text(encoding="utf-8"))["undone"])
        self.assertIsNone(latest_batch(self.s.backup))

    def test_保留为新版本(self):
        (self.s.library / "ABP-300").mkdir()
        self.add("ABP-300-C/ABP-300-C.mp4")
        items = build_plan(self.s.incoming, self.s.library, min_bytes=1)
        self.run_all(overrides={items[0].id: Override(action="keep")})
        self.assertTrue((self.s.library / "ABP-300").exists())
        self.assertTrue((self.s.library / "ABP-300-C").exists())

    def test_跳过的和认不出的不动(self):
        src = self.add("abc/random.mp4")
        _, result = self.run_all()
        self.assertEqual(result.items[0].status, "skipped")
        self.assertTrue(src.exists())


if __name__ == "__main__":
    unittest.main()
