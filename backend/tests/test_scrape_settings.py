"""设置页的开关 → 刮削设置。"""
import unittest

from importer.service import scraper_overrides


class ScraperOverrides(unittest.TestCase):
    def test_代理_字幕_封面(self):
        self.assertEqual(
            scraper_overrides({"proxy": "http://127.0.0.1:7897", "subtitles": False, "highres_cover": True}),
            {"network": {"proxy_server": "http://127.0.0.1:7897"},
             "summarizer": {"subtitle": {"enabled": False}, "cover": {"highres": True}}})

    def test_不用代理(self):
        self.assertEqual(scraper_overrides({"proxy": ""}), {"network": {"proxy_server": None}})

    def test_翻译(self):
        self.assertEqual(
            scraper_overrides({"translate": {"engine": "baidu", "app_id": "id", "api_key": "k", "model": ""}}),
            {"translator": {"engine": {"name": "baidu", "app_id": "id", "api_key": "k"}}})
        self.assertEqual(scraper_overrides({"translate": {"engine": ""}}), {"translator": {"engine": None}})

    def test_设置能被刮削接受(self):
        from javsp import config
        config.configure(scraper_overrides({
            "proxy": "http://127.0.0.1:7897", "subtitles": False,
            "translate": {"engine": "baidu", "app_id": "id", "api_key": "k"}}))
        c = config.Cfg()
        self.assertEqual(str(c.network.proxy_server), "http://127.0.0.1:7897/")
        self.assertFalse(c.summarizer.subtitle.enabled)
        self.assertEqual(c.translator.engine.name, "baidu")
        # 没给的保持默认
        self.assertTrue(c.summarizer.cover.highres)
        config.configure({})


if __name__ == "__main__":
    unittest.main()
