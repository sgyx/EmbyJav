"""检查新片：一位出错不影响别人、标出合集、没接来源时报人话、命令行走通。"""
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from importer import releases

BACKEND = Path(__file__).resolve().parents[1]
FAKE = BACKEND / "tests" / "fake_releases.py"


class Releases(unittest.TestCase):
    def test_合集和出错(self):
        os.environ["EMBYJAV_TEST_RELEASES"] = str(FAKE)
        try:
            source = releases.get_source({})
        finally:
            del os.environ["EMBYJAV_TEST_RELEASES"]
        out = releases.check([{"name": "三上悠亜"}, {"name": "没这个人"}, {"name": "坏网站"},
                              {"name": "河北彩伽", "source_id": "x1"}], source)
        by = {a["name"]: a for a in out["actors"]}
        self.assertEqual(by["三上悠亜"]["source_id"], "okq")
        flags = {r["code"]: r["compilation"] for r in by["三上悠亜"]["releases"]}
        self.assertEqual(flags, {"SONE-999": False, "OFJE-667": True, "SSIS-001": False})
        self.assertIn("找不到", by["没这个人"]["error"])
        self.assertIn("网站打不开", by["坏网站"]["error"])
        self.assertEqual([r["code"] for r in by["河北彩伽"]["releases"]], ["MIDV-001"])

    def test_默认来源用刮削的代理(self):
        os.environ.pop("EMBYJAV_TEST_RELEASES", None)
        src = releases.get_source({"network": {"proxy_server": "http://127.0.0.1:7897"}})
        self.assertIsInstance(src, releases.R18Source)
        self.assertEqual(src.http.proxies["https"], "http://127.0.0.1:7897")

    def test_合集判断(self):
        for t in ["S1 ベスト 8時間", "BEST OF 2026", "総集編", "人気女優30人", "【オンラインサイン会参加権付き】"]:
            self.assertTrue(releases.is_compilation(t), t)
        self.assertFalse(releases.is_compilation("新人NO.1STYLE"))

    def test_番号换算(self):
        cases = {"1start00658": "START-658", "ssis00001": "SSIS-001", "h_1234abcd00123": "ABCD-123",
                 "300mium00800": "300MIUM-800", "1start658ec": "START-658", "13dsvr01627": "DSVR-1627"}
        for cid, code in cases.items():
            self.assertEqual(releases.cid_to_code(cid), code, cid)
        self.assertIsNone(releases.cid_to_code(""))

    def test_通贩版的数字前缀(self):
        # r18.dev 上蓝光、アウトレット版的 dvd_id 就是 88SSIS-063（2026-10-28 查过），要和 SSIS-063 合成一部
        self.assertEqual(releases._r18_code("88SSIS-063", "88ssis063"), "SSIS-063")
        self.assertEqual(releases._r18_code("9OFJE-588", "9ofje588"), "OFJE-588")
        self.assertEqual(releases._r18_code("SSIS-063", "ssis00063"), "SSIS-063")
        self.assertEqual(releases._r18_code(None, "ssis00063"), "SSIS-063")
        self.assertEqual(releases._r18_code("300MIUM-800", "300mium00800"), "300MIUM-800")
        # 4K 版：数字前缀、没有横杠（2026-10-29 Windows 实测葵つかさ的库外作品里有 40 部这样的）
        self.assertEqual(releases._r18_code("4SONE141", "4sone141"), "SONE-141")
        self.assertEqual(releases._r18_code("4OFJE562", "4ofje00562"), "OFJE-562")
        # 推不准的（编号里有字母）还是信 dvd_id
        self.assertEqual(releases._r18_code("MKD-S123", "mkds00123"), "MKD-S123")

    def test_jav321_地址跟设置(self):
        src = releases.get_source({"network": {"site_urls": {"jav321": "https://jav321.example/"}}})
        self.assertEqual(src.jav321, "https://jav321.example")

    def test_r18_和_jav321(self):
        """不联网：假的 session 按地址回放实测时的页面结构。"""
        star_page = '<a href="/star/1012844/1">紗倉まな</a><a href="/star/1006229/1">葵つかさ</a>'
        r18 = {"total_results": 6, "results": [
            {"content_id": "1start658ec", "dvd_id": None, "release_date": "2026-11-19",
             "title_ja": "【数量限定】女講師まな", "jacket_thumb_url": "https://pics.dmm.co.jp/a.jpg"},
            {"content_id": "1start00658", "dvd_id": None, "release_date": "2026-10-27",
             "title_ja": "女講師まな", "jacket_thumb_url": "https://pics.dmm.co.jp/b.jpg"},
            {"content_id": "1sodlv004", "dvd_id": None, "release_date": "2026-09-06",
             "title_ja": "【オンラインサイン会参加権付き】"},
            {"content_id": "x", "dvd_id": "ABP-123", "release_date": "2026-09-01", "title_ja": "t"},
            {"content_id": "88abp123", "dvd_id": "88ABP-123", "release_date": "2026-09-20", "title_ja": "t 蓝光"},
            {"content_id": "1start00500", "dvd_id": None, "release_date": "2026-01-01", "title_ja": "旧片"},
        ]}

        class Resp:
            def __init__(self, text="", data=None, status=200):
                self.text, self._data, self.status_code = text, data, status

            def json(self):
                return self._data

            def raise_for_status(self):
                if self.status_code >= 400:
                    raise RuntimeError(self.status_code)

        class Session:
            def post(self, url, data, timeout):
                return Resp(star_page if data["sn"] == "START-658" else "")

            def get(self, url, timeout, params=None):
                return Resp(data=r18)

        src = releases.R18Source(session=Session(), pause=0)
        self.assertEqual(src.find_actor("紗倉まな", ["NONE-1", "START-658"]), ("1012844", ""))
        with self.assertRaises(LookupError) as e:
            src.find_actor("別人", ["START-658"])
        self.assertIn("紗倉まな", str(e.exception))
        got = src.releases("1012844", "2026-08-29")
        self.assertEqual([r["code"] for r in got], ["START-658", "SODLV-004", "ABP-123"])
        # 限定版和配信版合成一部：日期取早的，标题取不带【数量限定】的
        self.assertEqual((got[0]["date"], got[0]["title"]), ("2026-10-27", "女講師まな"))
        # 蓝光版 88ABP-123 并进 ABP-123，日期取早的
        self.assertEqual(got[2]["date"], "2026-09-01")
        out = releases.check([{"name": "紗倉まな", "codes": ["START-658"], "since": "2026-08-29"}], src)
        flags = {r["code"]: r["compilation"] for r in out["actors"][0]["releases"]}
        self.assertTrue(flags["SODLV-004"])
        self.assertFalse(flags["START-658"])

    def test_命令行(self):
        with tempfile.TemporaryDirectory() as tmp:
            settings = Path(tmp) / "s.json"
            settings.write_text(json.dumps({"incoming": tmp, "library": tmp}), encoding="utf-8")
            request = Path(tmp) / "r.json"
            request.write_text(json.dumps({"actors": [{"name": "三上悠亜", "since": "2026-09-01"}]},
                                          ensure_ascii=False), encoding="utf-8")
            out = subprocess.run([sys.executable, str(BACKEND / "cli.py"), "--settings", str(settings),
                                  "releases", "--request", str(request)],
                                 env={**os.environ, "EMBYJAV_TEST_RELEASES": str(FAKE)},
                                 capture_output=True, text=True, encoding="utf-8")
            lines = [json.loads(line) for line in out.stdout.splitlines() if line.strip()]
            self.assertEqual(lines[0], {"progress": "三上悠亜（1/1）"})
            self.assertEqual(lines[-1]["actors"][0]["source_id"], "okq")


if __name__ == "__main__":
    unittest.main()
