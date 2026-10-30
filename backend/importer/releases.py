"""检查订阅演员的新片（P5）。只查、只返回列表，不碰文件；并进想要清单、和片库对账由客户端做（它有 Emby）。

来源（用户 2026-10-28 定，比较见 docs/client/wants.md「新片来源」）：
  jav321   演员名 → 编号：用这位演员在库里的一部片的番号搜，片子页面上有演员链接（编号就是 DMM 的演员编号）
  r18.dev  编号 → 作品列表：公开的 JSON 接口，新的在前，带发行日期（含预售）、标题、DMM 封面
  r18.dev 打不开时退回 jav321 的演员页（列表没有日期，要逐部打开详情页取日期，慢）
都是普通的公开页面和接口，不用过验证。JavBus / JavDB 要绕验证，没用。只覆盖 DMM 收录的片，一本道、加勒比这类订阅不到。

一个来源要提供：
  find_actor(name, codes) -> (来源里的演员编号, 备注)；找不到抛 LookupError("原因")
      codes：这位演员在库里的几部片的番号，客户端给
  releases(演员编号, since) -> [dict(code, title, date, cover, url)]，新的在前；
      since 是 yyyy-mm-dd，翻到比它早的就停（客户端还会再按日期筛）
测试用 EMBYJAV_TEST_RELEASES 指向假来源（backend/tests/fake_releases.py）。
"""
from __future__ import annotations

import html
import importlib.util
import os
import re
import time
import unicodedata
from dataclasses import asdict, dataclass, field
from typing import Callable, Protocol

from .codes import extract_code

#: 不自动进想要的：合集、精选集（演员只是其中之一），还有 FANZA 混在作品列表里的活动券（「オンラインサイン会参加」）。
#: 客户端在演员页的库外作品里照样能看到、能手动加。
_COMPILATION = re.compile(r"ベスト|BEST|総集編|傑作選|名作選|コレクション|\d+時間|\d+人|サイン会|参加券", re.I)
#: 限定版、特典版的标题前缀。同一部片的几个版本合并时，留不带这个前缀的标题。
_EDITION = re.compile(r"^【[^】]*】")


def is_compilation(title: str) -> bool:
    return bool(_COMPILATION.search(title or ""))


class Source(Protocol):
    name: str

    def find_actor(self, name: str, codes: list[str]) -> tuple[str, str]: ...

    def releases(self, source_id: str, since: str) -> list[dict]: ...


@dataclass
class ActorResult:
    name: str
    source_id: str = ""
    note: str = ""
    error: str = ""
    releases: list[dict] = field(default_factory=list)


class _ModuleSource:
    """把一个 .py 模块当来源（测试用的假来源就是这样接进来的）。"""

    def __init__(self, path: str):
        spec = importlib.util.spec_from_file_location("embyjav_release_source", path)
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        self._mod = mod
        self.name = getattr(mod, "NAME", "test")

    def find_actor(self, name, codes):
        return self._mod.find_actor(name, codes)

    def releases(self, source_id, since):
        return self._mod.releases(source_id, since)


# ---------------------------------------------------------------- r18.dev + jav321

JAV321 = "https://www.jav321.com"
R18 = "https://r18.dev"
_UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36"
_STAR = re.compile(r'href="/star/(\d+)/1">([^<]+)</a>')
_DATE = re.compile(r"(20\d\d-\d\d-\d\d)")


def _norm(name: str) -> str:
    return "".join(unicodedata.normalize("NFKC", name).split())


def _variants(name: str) -> set[str]:
    """「名前（旧名）」也认括号外和括号里的名字（和补头像的匹配同一个规则）。"""
    n = _norm(name)
    out = {n}
    m = re.fullmatch(r"(.+?)\((.+)\)", n)
    if m:
        out |= {m.group(1), m.group(2)}
    return out


def cid_to_code(cid: str) -> str | None:
    """DMM 的内部编号 → 番号：`1start00658` → START-658，`h_1234abcd00123` → ABCD-123，`300mium00800` → 300MIUM-800。
    结尾的版本字母（`ec` 限定版、`so` 等）去掉，同一部片的几个版本就合成一个。"""
    c = re.sub(r"^h_\d+", "", (cid or "").lower())
    m = re.fullmatch(r"(\d*[a-z]+\d+)[a-z]*", c)
    return extract_code(m.group(1)) if m else None


def _r18_code(dvd_id: str | None, content_id: str) -> str | None:
    """r18.dev 一条记录的番号。通贩的蓝光、アウトレット版、4K 版 dvd_id 本身就带 DMM 的数字前缀
    （`88SSIS-063`、`9OFJE-588`、`4SONE141`，站点数据就是这样），直接用会和 `SSIS-063` 成了两部。
    这种前缀去掉后和内部编号推出来的番号一样，就用推出来的；其他情况（比如 `MKD-S123` 这类推不准的）还是信 dvd_id。"""
    from_cid = cid_to_code(content_id)
    dvd = (dvd_id or "").strip().upper()
    if not dvd or dvd == "NONE":
        return from_cid
    m = re.fullmatch(r"(.+)-(\d+)", from_cid or "")
    if m:
        # 4K 版的 dvd_id 连横杠都没有（`4SONE141`，2026-10-29 Windows 实测），所以横杠、前导零都不计较
        prefix, number = m.group(1).replace("-", ""), m.group(2).lstrip("0") or "0"
        if re.fullmatch(r"\d*" + re.escape(prefix) + r"-?0*" + number, dvd):
            return from_cid
    return dvd


def _merge_edition(kept: dict, other: dict) -> None:
    """同一部片的另一个版本（DVD / 配信 / 限定版）：日期取最早的（配信版先出，能下载的就是它），
    标题、封面取不带「【数量限定】」之类前缀的那个。"""
    if other["date"] and (not kept["date"] or other["date"] < kept["date"]):
        kept["date"] = other["date"]
    if _EDITION.match(kept["title"]) and not _EDITION.match(other["title"]):
        kept.update(title=other["title"], cover=other["cover"] or kept["cover"], url=other["url"])


class R18Source:
    name = "r18.dev + jav321"

    #: 一位演员最多翻几页（r18.dev 每页 100 部）。订阅起点只往前两个月，一般第一页就够了。
    MAX_PAGES = 3
    #: 退回 jav321 时最多打开几部的详情页取日期
    MAX_DETAIL = 30

    def __init__(self, proxy: str | None = None, session=None, pause: float = 0.5,
                 jav321: str | None = None):
        #: jav321 的地址和刮削共用设置页「站点地址」里的那个
        self.jav321 = (jav321 or JAV321).rstrip("/")
        if session is None:
            import requests
            session = requests.Session()
            session.headers["User-Agent"] = _UA
            if proxy:
                session.proxies = {"http": proxy, "https": proxy}
        self.http = session
        #: 两次请求之间停一下，别给人家的小网站添麻烦
        self.pause = pause

    def _get(self, url: str, **kw):
        time.sleep(self.pause)
        r = self.http.get(url, timeout=20, **kw)
        r.raise_for_status()
        return r

    def find_actor(self, name: str, codes: list[str]) -> tuple[str, str]:
        wanted = _variants(name)
        seen: dict[str, str] = {}
        for code in codes[:3]:
            time.sleep(self.pause)
            r = self.http.post(f"{self.jav321}/search", data={"sn": code}, timeout=20)
            if r.status_code >= 400:
                continue
            stars = {sid: html.unescape(n).strip() for sid, n in _STAR.findall(r.text)}
            for sid, n in stars.items():
                if _variants(n) & wanted:
                    return sid, ""
            seen.update(stars)
            if len(stars) == 1 and len(codes) == 1:
                # 只有一部片、片子只有一位演员：名字写法不同（新旧艺名）也认，备注里说明
                sid, n = next(iter(stars.items()))
                return sid, f"jav321 上叫「{n}」，按 {code} 认的"
        if not codes:
            raise LookupError("库里没有这位演员的片，没法确认是哪一位")
        hint = f"（jav321 上那几部片的演员：{'、'.join(seen.values())}）" if seen else ""
        raise LookupError(f"在 jav321 上没认出这位演员，用的是库里的 {'、'.join(codes[:3])}{hint}")

    def releases(self, source_id: str, since: str) -> list[dict]:
        try:
            return self._r18(source_id, since)
        except Exception:
            return self._jav321(source_id, since)

    def _r18(self, source_id: str, since: str) -> list[dict]:
        merged: dict[str, dict] = {}
        for page in range(1, self.MAX_PAGES + 1):
            data = self._get(f"{R18}/videos/vod/movies/list2/json",
                             params={"id": source_id, "type": "actress", "page": page}).json()
            results = data.get("results") or []
            older = False
            for v in results:
                date = (v.get("release_date") or "")[:10]
                if since and date and date < since:
                    older = True
                    break
                code = _r18_code(v.get("dvd_id"), v.get("content_id") or "")
                if not code:
                    continue
                item = {
                    "code": code,
                    "title": v.get("title_ja") or v.get("title_en") or "",
                    "date": date,
                    "cover": v.get("jacket_thumb_url") or "",
                    "url": f"{R18}/videos/vod/movies/detail/-/id={v.get('content_id')}/",
                }
                if code in merged:
                    _merge_edition(merged[code], item)
                else:
                    merged[code] = item
            if older or not results or page * 100 >= int(data.get("total_results") or 0):
                break
        # 合并版本后日期可能变早，按日期重新排（新的在前）
        return sorted(merged.values(), key=lambda x: x["date"], reverse=True)

    def _jav321(self, source_id: str, since: str) -> list[dict]:
        """r18.dev 打不开时：jav321 演员页（新的在前）+ 逐部打开详情页取日期，翻到比起点早就停。"""
        page = self._get(f"{self.jav321}/star/{source_id}/1").text
        out: list[dict] = []
        seen: set[str] = set()
        items = re.findall(r'<a href="/video/([^"]+)"><img[^>]*src="([^"]+)"[^>]*><br>([^<]+)</a>', page)
        for cid, cover, text in items[: self.MAX_DETAIL]:
            code = cid_to_code(cid)
            if not code or code in seen:
                continue
            m = _DATE.search(self._get(f"{self.jav321}/video/{cid}").text)
            date = m.group(1) if m else ""
            if since and date and date < since:
                break
            seen.add(code)
            title = html.unescape(text).strip()
            out.append({"code": code, "title": re.sub(r"\s+\S+-\d+$", "", title), "date": date,
                        "cover": cover.replace("http://", "https://", 1), "url": f"{self.jav321}/video/{cid}"})
        return out


def get_source(settings_scraper: dict) -> Source:
    """测试时用 EMBYJAV_TEST_RELEASES 指向的假来源；平时用 r18.dev + jav321，代理和刮削共用。"""
    test = os.environ.get("EMBYJAV_TEST_RELEASES")
    if test:
        return _ModuleSource(test)
    network = (settings_scraper or {}).get("network") or {}
    return R18Source(proxy=network.get("proxy_server"),
                     jav321=(network.get("site_urls") or {}).get("jav321"))


def check(actors: list[dict], source: Source,
          progress: Callable[[str], None] | None = None) -> dict:
    """actors：[{name, source_id?, since?, codes?}]。一位出错不影响其他人。"""
    say = progress or (lambda _s: None)
    out: list[ActorResult] = []
    for n, a in enumerate(actors, start=1):
        name = a["name"]
        say(f"{name}（{n}/{len(actors)}）")
        r = ActorResult(name, source_id=a.get("source_id") or "")
        try:
            if not r.source_id:
                r.source_id, r.note = source.find_actor(name, a.get("codes") or [])
            for item in source.releases(r.source_id, a.get("since") or ""):
                code = (item.get("code") or "").strip().upper()
                if not code:
                    continue
                r.releases.append({
                    "code": code,
                    "title": item.get("title") or "",
                    "date": item.get("date") or "",
                    "cover": item.get("cover") or "",
                    "url": item.get("url") or "",
                    "compilation": is_compilation(item.get("title") or ""),
                })
        except LookupError as e:
            r.error = str(e) or "来源网站上找不到这位演员"
        except Exception as e:  # 网站打不开、改版：只记在这位演员身上
            r.error = f"检查失败：{e}"
        out.append(r)
    return {"source": source.name, "actors": [asdict(r) for r in out]}
