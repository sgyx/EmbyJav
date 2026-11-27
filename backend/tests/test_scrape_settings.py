"""设置页的开关 → 刮削设置。"""
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

from importer.service import normalize_proxy, scraper_overrides


class ScraperOverrides(unittest.TestCase):
    def test_代理_字幕_封面(self):
        self.assertEqual(
            scraper_overrides({"proxy": "http://127.0.0.1:7897", "subtitles": False, "highres_cover": True}),
            {"network": {"proxy_server": "http://127.0.0.1:7897"},
             "summarizer": {"subtitle": {"enabled": False}, "cover": {"highres": True}}})

    def test_不用代理(self):
        self.assertEqual(scraper_overrides({"proxy": ""}), {"network": {"proxy_server": None}})

    def test_代理不要求写协议(self):
        # 用户 2026-10-28 定：只填 127.0.0.1:7897；写成 https:// 的（Windows 实测刮削全挂）改成 http://
        for raw in ["127.0.0.1:7897", "http://127.0.0.1:7897/", "https://127.0.0.1:7897", " HTTPS://127.0.0.1:7897 "]:
            self.assertEqual(normalize_proxy(raw), "http://127.0.0.1:7897", raw)
        self.assertEqual(normalize_proxy("socks5://127.0.0.1:7891"), "socks5://127.0.0.1:7891")
        self.assertIsNone(normalize_proxy("  "))
        self.assertEqual(scraper_overrides({"proxy": "https://127.0.0.1:7897"}),
                         {"network": {"proxy_server": "http://127.0.0.1:7897"}})

    def test_站点地址和开关(self):
        got = scraper_overrides({"sites": {
            "javdb": {"url": "javdb999.com/"}, "javbus": {"url": "", "enabled": False}, "不认识": {"url": "x"}}})
        self.assertEqual(got["network"], {"site_urls": {"javdb": "https://javdb999.com/"}})
        sel = got["crawler"]["selection"]
        self.assertNotIn("javbus", sel["normal"])
        self.assertIn("javdb", sel["normal"])
        from javsp import config
        config.configure(got)
        self.assertEqual(config.site_url("javdb"), "https://javdb999.com")
        self.assertEqual(config.site_url("jav321"), "https://www.jav321.com")
        config.configure({})
        self.assertIsNone(config.custom_site_url("javdb"))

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


class NotFoundMessage(unittest.TestCase):
    def test_连不上和没找到分开说(self):
        from javsp import config, scrape
        config.configure(scraper_overrides({"proxy": "127.0.0.1:7897"}))
        self.assertEqual(scrape._not_found_message(3, {}), "3 个站点都没找到这部片")
        msg = scrape._not_found_message(2, {"javdb": "代理连不上", "jav321": "代理连不上"})
        self.assertEqual(msg, "刮削网站大多连不上（2/2 个，代理连不上：jav321、javdb），请检查代理（现在是 http://127.0.0.1:7897）")
        self.assertIn("其中 1 个连不上：javdb", scrape._not_found_message(3, {"javdb": "超时"}))
        config.configure({})


class ScrapeRequestLog(unittest.TestCase):
    def test_逐站记录响应跳转和失败原因(self):
        import requests

        from cli import _scrape_log
        from javsp import config, scrape
        from javsp.datatype import Movie
        from javsp.web import base
        from javsp.web.exceptions import MovieNotFoundError

        def search(info):
            requests.get("https://user:password@search.example/search?q=private-query")
            raise MovieNotFoundError("javdb", info.dvdid)

        def lookup(info):
            requests.get("https://lookup.example/ABP-123")

        def respond(session, method, url, **kwargs):
            if "lookup.example" in url:
                raise requests.exceptions.ConnectTimeout("测试连接超时 with url: /ABP-123?token=private-retry")
            redirect = requests.Response()
            redirect.url = url
            redirect.status_code = 302
            response = requests.Response()
            response.url = "https://search.example/login?token=private-token"
            response.status_code = 200
            response.history = [redirect]
            return response

        config.configure({"crawler": {"selection": {"normal": ["javdb", "javbus"]}}})
        self.addCleanup(config.configure, {})
        movie = Movie("ABP-123")
        movie.data_src = "normal"
        crawlers = {"javsp.web.javdb": SimpleNamespace(parse_data=search),
                    "javsp.web.javbus": SimpleNamespace(parse_data=lookup)}
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            with (patch.dict(sys.modules, crawlers), patch.object(base, "_original_session_request", respond),
                  _scrape_log(directory)):
                self.assertEqual(scrape._parallel_crawler(movie, {}), {})
            content = next(directory.glob("*.log")).read_text(encoding="utf-8")

        self.assertIn("ABP-123 [javdb] 请求 GET https://search.example/search", content)
        self.assertIn("302 https://search.example/search → 200 https://search.example/login", content)
        self.assertIn("未找到影片", content)
        self.assertIn("ABP-123 [javbus] 请求重试用尽：ConnectTimeout('测试连接超时 with url: /ABP-123", content)
        self.assertEqual(content.count("[javbus] 请求 GET"), 3)
        for secret in ("password", "private-query", "private-token", "private-retry"):
            self.assertNotIn(secret, content)


if __name__ == "__main__":
    unittest.main()
