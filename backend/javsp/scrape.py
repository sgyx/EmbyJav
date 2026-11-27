"""刮削入口：给一个番号和一个文件夹，刮好资料放进去。

EmbyJav 只把 JavSP 当作「刮削」这一个功能用：扫描文件夹、认番号、改名移动都由导入工具（importer/）做，
这里只做 JavSP 原来 process_movie 里的抓取 → 汇总 → 翻译 → 封面 → NFO → 字幕。
各站抓取、汇总规则照搬 JavSP 原来的 __main__.py（parallel_crawler、info_summary、download_cover），
去掉了命令行进度条、命名模板和移动文件。

调用前先 `javsp.config.configure(设置)`。
"""
from __future__ import annotations

import logging
import os
import re
import sys
import threading
from dataclasses import dataclass, field
from pathlib import Path
from typing import Callable, Dict, List

import requests
from PIL import Image

from javsp.avid import get_uncensored_studio, guess_av_type
from javsp.config import Cfg, CrawlerID, UseJavDBCover
from javsp.cropper import get_cropper
from javsp.datatype import Movie, MovieInfo
from javsp.func import remove_trail_actor_in_title
from javsp.image import valid_pic
from javsp.lib import resource_path
from javsp.nfo import write_nfo
from javsp.subtitle import download_subtitle
from javsp.web.base import download, trace_scrape_requests
from javsp.web.exceptions import (CredentialError, MovieDuplicateError, MovieNotFoundError,
                                  SiteBlocked, SitePermissionError)
from javsp.web.translate import translate_movie_info

logger = logging.getLogger('javsp.scrape')


@dataclass
class ScrapeResult:
    ok: bool
    #: 网站上的番号（大小写、前导零以网站为准，respect_site_avid）
    code: str
    message: str = ''
    nfo: Path | None = None
    poster: Path | None = None
    fanart: Path | None = None
    subtitle: Path | None = None
    title: str | None = None
    actors: List[str] = field(default_factory=list)
    #: 每个站点抓到了没有，排查用
    sources: List[str] = field(default_factory=list)


# ---------------------------------------------------------------- 抓取器

_imported = False
_actress_alias: dict = {}


def _import_crawlers() -> None:
    """按设置里的站点导入抓取器。抓取器导入时就会读设置，所以要在 configure() 之后。"""
    global _imported, _actress_alias
    if _imported:
        return
    for _, mods in Cfg().crawler.selection.items():
        for name in mods:
            __import__('javsp.web.' + name.value)
    if Cfg().crawler.normalize_actress_name:
        import json
        with open(resource_path('data/actress_alias.json'), encoding='utf-8') as f:
            _actress_alias = json.load(f)
    _imported = True


def _resolve_alias(name: str) -> str:
    for fixed, aliases in _actress_alias.items():
        if name in aliases:
            return fixed
    return name


def _parallel_crawler(movie: Movie, unreachable: Dict[str, str] | None = None) -> Dict[str, MovieInfo]:
    """多线程同时问各个站点（JavSP 原样，去掉进度条）。

    unreachable：EmbyJav 加的，记下重试完还连不上的站点和最后的错误。代理写错时每个站点都连不上，
    要和「站点上没有这部片」分开报，否则用户会以为番号不对（2026-10-28 Windows 实测）。
    """
    def wrapper(parser, info: MovieInfo, retry):
        name = threading.current_thread().name
        label = f'{avid} [{name}]'
        for cnt in range(retry):
            try:
                logger.debug('%s 开始抓取 %s（第 %s/%s 次）', label, info.dvdid or info.cid, cnt + 1, retry)
                with trace_scrape_requests(label):
                    parser(info)
                setattr(info, 'success', True)
                logger.debug('%s 抓取完成：%s %s（标题%s，封面%s）', label, info.dvdid or info.cid,
                             info.url or '', '有' if info.title else '缺失', '有' if info.cover else '缺失')
                break
            except MovieNotFoundError as e:
                logger.debug('%s %s', label, e)
                break
            except MovieDuplicateError as e:
                logger.warning('%s %s', label, e)
                break
            except (SiteBlocked, SitePermissionError, CredentialError) as e:
                logger.warning('%s %s：%s', label, type(e).__name__, e)
                break
            except requests.exceptions.RequestException as e:
                logger.debug('%s 请求异常（第 %s/%s 次）：%r', label, cnt + 1, retry, e)
                if cnt + 1 == retry:
                    logger.warning('%s 请求重试用尽：%r', label, e)
                    if unreachable is not None:
                        unreachable[name] = _short_error(e)
            except Exception as e:
                # 解析错误通常是网页改版，重试也不会成功
                logger.warning('%s 抓取出错：%r', label, e)
                break

    avid = movie.dvdid or movie.cid
    crawler_mods: List[CrawlerID] = Cfg().crawler.selection[movie.data_src]
    all_info = {i.value: MovieInfo(movie) for i in crawler_mods}
    if movie.data_src == 'cid' and movie.dvdid:
        crawler_mods = crawler_mods + Cfg().crawler.selection.normal
        for i in all_info.values():
            i.dvdid = None
        for i in Cfg().crawler.selection.normal:
            all_info[i.value] = MovieInfo(movie.dvdid)
    logger.debug('%s 按 %s 类别刮削，候选站点：%s', avid, movie.data_src, '、'.join(all_info) or '无')
    threads = []
    for name, info in all_info.items():
        mod = sys.modules[f'javsp.web.{name}']
        parser = getattr(mod, 'parse_clean_data', None) or getattr(mod, 'parse_data')
        retry = 1 if hasattr(mod, 'parse_data_raw') else Cfg().network.retry
        th = threading.Thread(target=wrapper, name=name, args=(parser, info, retry), daemon=True)
        th.start()
        threads.append(th)
    timeout = Cfg().network.retry * Cfg().network.timeout.total_seconds()
    for th in threads:
        th.join(timeout=timeout)
        if th.is_alive():
            logger.warning('%s [%s] 等待抓取结果超时', avid, th.name)
    if movie.data_src == 'cid' and movie.dvdid:
        titles = [all_info[i].title for i in Cfg().crawler.selection[movie.data_src]]
        if any(titles):
            movie.dvdid = None
            all_info = {k: v for k, v in all_info.items() if k in Cfg().crawler.selection['cid']}
        else:
            movie.data_src = 'normal'
            movie.cid = None
            all_info = {k: v for k, v in all_info.items() if k not in Cfg().crawler.selection['cid']}
    all_info = {k: v for k, v in all_info.items() if hasattr(v, 'success')}
    for info in all_info.values():
        del info.success
    return all_info


def _info_summary(movie: Movie, all_info: Dict[str, MovieInfo]) -> bool:
    """汇总多个站点的数据（JavSP 原样）。缺必需字段时返回 False。"""
    final_info = MovieInfo(movie)
    if 'javdb' in all_info and all_info['javdb'].genre:
        final_info.genre = all_info['javdb'].genre
        final_info.genre_norm = all_info['javdb'].genre_norm
    if Cfg().summarizer.title.remove_trailing_actor_name:
        for data in all_info.values():
            data.title = remove_trail_actor_in_title(data.title, data.actress)

    attrs = [i for i in dir(final_info) if not i.startswith('_')]
    covers, big_covers = [], []
    for data in all_info.values():
        for attr in attrs:
            incoming = getattr(data, attr)
            current = getattr(final_info, attr)
            if attr == 'cover':
                if incoming and incoming not in covers:
                    covers.append(incoming)
            elif attr == 'big_cover':
                if incoming and incoming not in big_covers:
                    big_covers.append(incoming)
            elif attr == 'uncensored':
                if current is None and incoming is not None:
                    setattr(final_info, attr, incoming)
            elif not current and incoming:
                setattr(final_info, attr, incoming)
    if Cfg().crawler.respect_site_avid:
        id_weight: dict = {}
        for name, data in all_info.items():
            if data.title:
                key = data.dvdid if movie.dvdid else data.cid
                id_weight.setdefault(key, []).append(name)
        if id_weight:
            final_id = max(id_weight.items(), key=lambda x: len(x[1]))[0]
            if movie.dvdid:
                final_info.dvdid = final_id
            else:
                final_info.cid = final_id
    javdb_cover = getattr(all_info.get('javdb'), 'cover', None)
    if javdb_cover is not None and javdb_cover in covers:
        match Cfg().crawler.use_javdb_cover:
            case UseJavDBCover.fallback:
                covers.remove(javdb_cover)
                covers.append(javdb_cover)
            case UseJavDBCover.no:
                covers.remove(javdb_cover)
    setattr(final_info, 'covers', covers)
    setattr(final_info, 'big_covers', big_covers)
    if covers:
        final_info.cover = covers[0]
    if big_covers:
        final_info.big_cover = big_covers[0]
    if final_info.genre is None:
        final_info.genre = []
    for genre_list in [final_info.genre] + ([final_info.genre_norm] if final_info.genre_norm else []):
        if movie.hard_sub:
            genre_list.append('内嵌字幕')
        if movie.uncensored:
            genre_list.append('无码流出/破解')
    if Cfg().crawler.normalize_actress_name and final_info.actress_pics:
        final_info.actress = [_resolve_alias(i) for i in final_info.actress]
        final_info.actress_pics = {_resolve_alias(k): v for k, v in final_info.actress_pics.items()}
    for attr in Cfg().crawler.required_keys:
        if not getattr(final_info, attr, None):
            logger.warning(f"所有站点都没拿到 '{attr.value}'")
            return False
    movie.info = final_info
    return True


def _download_cover(covers, fanart_base: Path, big_covers) -> tuple[str, Path] | None:
    """先试高清封面，再试普通封面；图片坏了换下一个地址（JavSP 原样）。"""
    def path_for(url: str) -> Path:
        ext = url.split('.')[-1].split('?')[0]
        ext = ext if re.fullmatch(r'[A-Za-z]{3,4}', ext) else 'jpg'
        return fanart_base.with_suffix('.' + ext)

    for url in big_covers:
        p = path_for(url)
        for _ in range(Cfg().network.retry):
            try:
                download(url, str(p))
                if valid_pic(str(p)):
                    return url, p
            except requests.exceptions.HTTPError:
                break  # 猜出来的高清地址不存在，不用重试
            except Exception as e:
                logger.debug(e)
    for url in covers:
        p = path_for(url)
        for _ in range(Cfg().network.retry):
            try:
                download(url, str(p))
                if valid_pic(str(p)):
                    return url, p
                break
            except Exception as e:
                logger.debug(e)
    return None


def _short_error(e: Exception) -> str:
    """requests 的报错很长（带整个 urllib3 的异常链），给用户看的只留类型。"""
    if isinstance(e, requests.exceptions.ProxyError):
        return '代理连不上'
    if isinstance(e, requests.exceptions.SSLError):
        return 'SSL 出错'
    if isinstance(e, requests.exceptions.Timeout):
        return '超时'
    if isinstance(e, requests.exceptions.ConnectionError):
        return '连接失败'
    return type(e).__name__


def _asked_sites(movie: Movie) -> List[CrawlerID]:
    sites = list(Cfg().crawler.selection[movie.data_src])
    # 和 _parallel_crawler 一样：按 cid 刮的片也会问普通站点
    if movie.data_src == 'cid' and movie.dvdid:
        sites += Cfg().crawler.selection.normal
    return sites


def _not_found_message(asked: int, unreachable: Dict[str, str]) -> str:
    """一个站点都没抓到时的提示：大半连不上多半是代理的问题，不是番号的问题。
    不要求「全部」连不上：一本道、加勒比这类无码站点看到有码番号直接跳过、不联网，永远算「没找到」。"""
    if not unreachable:
        return f'{asked} 个站点都没找到这部片'
    names = '、'.join(sorted(unreachable))
    if len(unreachable) * 2 >= asked:
        proxy = Cfg().network.proxy_server
        hint = f'请检查代理（现在是 {str(proxy).rstrip("/")}）' if proxy else '可能需要在设置里填代理'
        reasons = '、'.join(sorted(set(unreachable.values())))
        return f'刮削网站大多连不上（{len(unreachable)}/{asked} 个，{reasons}：{names}），{hint}'
    return f'{asked} 个站点都没找到这部片（其中 {len(unreachable)} 个连不上：{names}）'


# ---------------------------------------------------------------- 入口

def to_javsp_code(code: str) -> str:
    """EmbyJav 的番号写法 → JavSP 的写法：FC2 不带 PPV（`FC2-PPV-123` → `FC2-123`）。"""
    m = re.fullmatch(r'FC2-PPV-(\d+)', code, re.I)
    return f'FC2-{m.group(1)}' if m else code


def scrape(code: str, dest: Path, *, versions: tuple[str, ...] = (),
           source_name: str | None = None, subtitle_stem: str | None = None,
           progress: Callable[[str], None] | None = None) -> ScrapeResult:
    """刮一部片，资料放进 [dest]：`movie.nfo`、`fanart.*`、`poster.*`，开了字幕时 `{subtitle_stem}.srt`。

    versions：EmbyJav 认出的版本（`C`、`UC`），JavSP 据此给类型加「内嵌字幕」「无码流出」、不再下字幕。
    source_name：原始文件名，用来认无码片商（一本道、加勒比），也给字幕的「已有中文字幕」判断用。
    subtitle_stem：字幕要和视频同名；不给（多段片）就不下字幕。
    """
    say = progress or (lambda _s: None)
    dest.mkdir(parents=True, exist_ok=True)
    _import_crawlers()

    javsp_code = to_javsp_code(code)
    movie = Movie(javsp_code)
    movie.data_src = guess_av_type(javsp_code)
    movie.studio_hint = get_uncensored_studio(source_name or '') or (
        'carib' if re.fullmatch(r'\d{6}-\d{3}', javsp_code) else None)
    movie.files = [source_name or f'{javsp_code}.mp4']
    # 版本后缀由 EmbyJav 认，不让 JavSP 再从文件名猜一遍
    attr = ('U' if 'UC' in versions else '') + ('C' if {'C', 'UC'} & set(versions) else '')
    movie.__dict__['attr_str'] = f'-{attr}' if attr else ''

    say('抓取资料')
    unreachable: Dict[str, str] = {}
    all_info = _parallel_crawler(movie, unreachable)
    sources = sorted(all_info)
    if not all_info:
        return ScrapeResult(False, code, _not_found_message(len(_asked_sites(movie)), unreachable),
                            sources=sources)
    if not _info_summary(movie, all_info):
        return ScrapeResult(False, code, '资料不全（没有标题或封面）', sources=sources)
    info = movie.info

    if Cfg().translator.engine:
        say('翻译')
        if not translate_movie_info(info):
            logger.warning('翻译失败，保留原文')
    info.nfo_title = Cfg().summarizer.nfo.title_pattern.format(**info.get_info_dic())

    say('下载封面')
    with trace_scrape_requests(f'{javsp_code} [封面]'):
        got = _download_cover(info.covers, dest / 'fanart', info.big_covers if Cfg().summarizer.cover.highres else [])
    if got is None:
        return ScrapeResult(False, code, '封面下载失败', sources=sources)
    info.cover, fanart = got
    poster = fanart.with_name('poster' + fanart.suffix)
    with Image.open(fanart) as img:
        get_cropper().crop(img).save(poster)

    say('写入资料')
    nfo = dest / 'movie.nfo'
    write_nfo(info, str(nfo))

    subtitle = None
    if subtitle_stem and Cfg().summarizer.subtitle.enabled:
        say('下载字幕')
        movie.new_paths = [str(dest / f'{subtitle_stem}.mp4')]
        try:
            with trace_scrape_requests(f'{javsp_code} [字幕]'):
                downloaded = download_subtitle(movie)
            if downloaded:
                found = sorted(dest.glob(f'{subtitle_stem}*.srt'))
                subtitle = found[0] if found else None
        except Exception as e:  # 字幕只是附加的，失败不影响导入
            logger.warning(f'下载字幕失败: {e!r}')

    return ScrapeResult(True, info.dvdid or info.cid or code, nfo=nfo, poster=poster,
                        fanart=fanart, subtitle=subtitle, title=info.title,
                        actors=list(info.actress or []), sources=sources)
