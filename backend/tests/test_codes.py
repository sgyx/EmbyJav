"""番号识别：用户 重命名.py 和 peach 两边用例的并集，外加摸底里遇到的文件名。"""
import unittest

from importer.codes import extract_code, parse, strip_promo


class ExtractCode(unittest.TestCase):
    def check(self, cases):
        for name, want in cases:
            with self.subTest(name=name):
                self.assertEqual(extract_code(name), want)

    def test_普通番号(self):
        self.check([
            ("ABP-968", "ABP-968"),
            ("abp-968", "ABP-968"),
            ("ABP 968", "ABP-968"),
            ("SIRO-4567", "SIRO-4567"),
            ("KIRARI-123", "KIRARI-123"),
            ("300MIUM-123", "300MIUM-123"),
            ("DSVR-1760-A", "DSVR-1760"),
            ("ABP-968-C", "ABP-968"),
        ])

    def test_推广域名和画质前缀(self):
        self.check([
            ("hhd800.com@ABW-132", "ABW-132"),
            ("[44x.me]SSIS-001-uc", "SSIS-001"),
            ("www.98t.la@ssis-001", "SSIS-001"),
            ("bei88@sis001@ABP-123", "ABP-123"),
            ("ABP-762-fuckbe.com", "ABP-762"),
            ("HD-abp-758", "ABP-758"),
            ("x265-ABP-123", "ABP-123"),
            ("FHD-ABP-123", "ABP-123"),
            # 只有水印、没有番号
            ("hhd800.com", None),
        ])

    def test_DMM_紧凑命名(self):
        self.check([
            ("ipx00219", "IPX-219"),
            ("mdvr00388_1", "MDVR-388"),
            ("MIAD573_01", "MIAD-573"),
            ("13dsvr01627.part1", "DSVR-1627"),
            ("abp00007", "ABP-007"),
            # 摸底里唯一认不出的：版本字母贴在序号后面
            ("SSNI520C", "SSNI-520"),
            ("ipx219ch", "IPX-219"),
        ])

    def test_素人番号的数字前缀(self):
        self.check([
            # 登记过的素人厂牌保留 300；DMM 内部编号 13 去掉
            ("300mium00123", "300MIUM-123"),
            ("259LUXU-1007", "259LUXU-1007"),
        ])

    def test_无码与特殊体系(self):
        self.check([
            ("FC2-PPV-1234567", "FC2-PPV-1234567"),
            ("fc2ppv_1234567", "FC2-PPV-1234567"),
            ("FC2-1234567", "FC2-PPV-1234567"),
            ("heyzo_hd_1234_full", "HEYZO-1234"),
            ("HEYZO-1234", "HEYZO-1234"),
            ("n1234", "n1234"),
            ("Tokyo-Hot n1234", "n1234"),
            ("MKBD-S120", "MKBD-S120"),
            # 分隔符是片商标识：一本道 _，加勒比 -
            ("092415-001", "092415-001"),
            ("092415_001", "092415_001"),
            ("1pondo 092415_001", "092415_001"),
            # 月日不成立的不是日期番号
            ("999999-123", None),
        ])

    def test_认不出(self):
        self.check([
            ("random", None),
            ("VID_20241015_071039_730", None),
            ("IMG-1234", None),
        ])

    def test_strip_promo_只动头尾(self):
        self.assertEqual(strip_promo("[javday.tv]ABP-123[javday.tv]"), "ABP-123")
        self.assertEqual(strip_promo("ABP-123 [Vixen.com] x"), "ABP-123 [Vixen.com] x")


class Parse(unittest.TestCase):
    def test_版本后缀(self):
        self.assertEqual(parse("ABP-968-C").versions, ("C",))
        self.assertEqual(parse("ABP-968-CH").versions, ("C",))
        self.assertEqual(parse("SSNI520C").versions, ("C",))
        self.assertEqual(parse("SSIS-001-UC").versions, ("UC",))
        self.assertEqual(parse("[44x.me]SSIS-001-uc").versions, ("UC",))
        self.assertEqual(parse("IPVR-256-4K").versions, ("4K",))
        self.assertEqual(parse("IPVR-256 2160p").versions, ("4K",))
        self.assertEqual(parse("ABP-968").versions, ())
        # 番号本身带 C 不算字幕版
        self.assertEqual(parse("CAWD-186").versions, ())

    def test_分段(self):
        self.assertEqual(parse("DSVR-1760-A").letter, "A")
        self.assertEqual(parse("DSVR-1760-B").letter, "B")
        self.assertEqual(parse("13dsvr01627.part2").part, 2)
        self.assertEqual(parse("mdvr00388_1").part, 1)
        self.assertEqual(parse("ABP-123-cd2").part, 2)
        self.assertEqual(parse("DSVR-1795 S01E02").episode, 2)

    def test_VR(self):
        self.assertTrue(parse("DSVR-1760-A").vr_marked)
        self.assertTrue(parse("ABP-123 VR").vr_marked)
        self.assertFalse(parse("ABP-123").vr_marked)

    def test_文件名认不出时用文件夹的番号(self):
        p = parse("1", code="ABP-123")
        self.assertEqual(p.code, "ABP-123")


if __name__ == "__main__":
    unittest.main()
