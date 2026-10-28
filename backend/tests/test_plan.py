"""导入预览：在临时目录里摆出各种下载情形，看归组、命名、冲突是否对。"""
import tempfile
import unittest
from pathlib import Path

from importer.plan import Override, build_plan, code_key


class Plan(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name)
        self.incoming = root / "临时"
        self.library = root / "视频"
        self.incoming.mkdir()
        self.library.mkdir()

    def tearDown(self):
        self.tmp.cleanup()

    def add(self, rel, size=10):
        p = self.incoming / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(b"x" * size)
        return p

    def plan(self, **kw):
        items = build_plan(self.incoming, self.library, min_bytes=5, **kw)
        return {i.code or i.files[0].target_name: i for i in items}

    def test_单文件_去掉推广前缀_带版本(self):
        self.add("hhd800.com@ABP-123-C/hhd800.com@ABP-123-C.mp4")
        self.add("hhd800.com@ABP-123-C/hhd800.com@ABP-123-C.srt", 1)
        item = self.plan()["ABP-123"]
        self.assertEqual(item.status, "ready")
        self.assertEqual(item.folder, "ABP-123-C")
        self.assertEqual(item.files[0].target_name, "ABP-123-C.mp4")
        self.assertEqual([n for _, n in item.files[0].sidecars], ["ABP-123-C.srt"])
        self.assertEqual(item.action, "import")

    def test_VR_多段_字母分段里的C是第三段(self):
        for letter in "ABC":
            self.add(f"DSVR-1760/DSVR-1760-{letter}.mp4")
        item = self.plan()["DSVR-1760"]
        self.assertTrue(item.multi_part)
        self.assertTrue(item.vr)
        self.assertEqual(item.versions, [])
        self.assertEqual(item.folder, "DSVR-1760")
        self.assertEqual(
            [f.target_name for f in item.files],
            ["DSVR-1760 S01E01.mp4", "DSVR-1760 S01E02.mp4", "DSVR-1760 S01E03.mp4"],
        )

    def test_DMM_part_分段按序号排(self):
        for n in (2, 10, 1):
            self.add(f"x/13dsvr01627.part{n}.mp4")
        item = self.plan()["DSVR-1627"]
        self.assertEqual(
            [Path(f.source).name for f in item.files],
            ["13dsvr01627.part1.mp4", "13dsvr01627.part2.mp4", "13dsvr01627.part10.mp4"],
        )

    def test_文件名认不出时用文件夹名(self):
        self.add("SSIS-001/video.mp4")
        self.assertEqual(self.plan()["SSIS-001"].files[0].target_name, "SSIS-001.mp4")

    def test_认不出_手动填番号(self):
        self.add("abc/random.mp4")
        item = self.plan()["random.mp4"]
        self.assertEqual(item.status, "unrecognized")
        fixed = self.plan(overrides={item.id: Override(code="MKBD-S120")})["MKBD-S120"]
        self.assertEqual(fixed.files[0].target_name, "MKBD-S120.mp4")

    def test_下载中的文件夹不导入(self):
        self.add("ABP-200/ABP-200.mp4")
        self.add("ABP-200/ABP-200.mp4.xltd", 1)
        item = list(self.plan().values())[0]
        self.assertEqual(item.status, "downloading")

    def test_小文件当作广告忽略(self):
        self.add("ABP-300/ABP-300.mp4")
        self.add("ABP-300/广告.mp4", 1)
        item = self.plan()["ABP-300"]
        self.assertEqual(len(item.files), 1)
        self.assertTrue(any("忽略" in n for n in item.notes))

    def test_库里有同番号_默认替换_可改成保留或跳过(self):
        (self.library / "ABP-123").mkdir()
        (self.library / "ABP-0123-4K").mkdir()
        self.add("ABP-123-C/ABP-123-C.mp4")
        item = self.plan()["ABP-123"]
        self.assertEqual(item.conflicts, ["ABP-0123-4K", "ABP-123"])
        self.assertEqual(item.action, "replace")
        self.assertEqual(self.plan(overrides={item.id: Override(action="keep")})["ABP-123"].action, "keep")
        skipped = self.plan(overrides={item.id: Override(action="skip")})["ABP-123"]
        self.assertEqual(skipped.status, "skipped")

    def test_同番号多个文件又不像分段_只取最大的(self):
        self.add("ABP-400/ABP-400.mp4", 20)
        self.add("ABP-400/ABP-400 (1).mp4", 10)
        item = self.plan()["ABP-400"]
        self.assertEqual([Path(f.source).name for f in item.files], ["ABP-400.mp4"])

    def test_预览_ID_稳定(self):
        self.add("ABP-500/ABP-500.mp4")
        self.assertEqual(self.plan()["ABP-500"].id, self.plan()["ABP-500"].id)

    def test_番号比较(self):
        self.assertEqual(code_key("PRDVR-044"), code_key("prdvr-44"))
        self.assertNotEqual(code_key("092415_001"), code_key("092415-001"))


if __name__ == "__main__":
    unittest.main()
