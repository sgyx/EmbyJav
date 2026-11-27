"""网络请求的统一接口"""
import os
import sys
import time
import shutil
import threading
import logging
import requests
import contextlib
from contextvars import ContextVar
from urllib.parse import urlsplit
import cloudscraper
import lxml.html
from lxml import etree
from lxml.html.clean import Cleaner
from requests.models import Response


from javsp.config import Cfg
from javsp.web.exceptions import *


__all__ = ['Request', 'get_html', 'post_html', 'request_get', 'resp2html', 'is_connectable', 'download', 'get_resp_text', 'read_proxy', 'xpath_first']


headers = {'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/115.0.0.0 Safari/537.36'}

logger = logging.getLogger(__name__)
# 删除js脚本相关的tag，避免网页检测到没有js运行环境时强行跳转，影响调试
cleaner = Cleaner(kill_tags=['script', 'noscript'])

# 按站点（主机名）限制同时进行的请求数。并行整理多部影片时，各抓取器、封面和剧照下载都会同时发起请求，
# 不加限制时对单个站点的请求会成倍增加，容易触发反爬机制。
# 所有requests的请求（包括cloudscraper）最终都经过Session.request，因此在这里统一加以限制
_host_semaphores = {}
_host_semaphores_lock = threading.Lock()
_held_hosts = threading.local()


def _get_host_semaphore(host: str) -> threading.BoundedSemaphore:
    with _host_semaphores_lock:
        sem = _host_semaphores.get(host)
        if sem is None:
            sem = threading.BoundedSemaphore(Cfg().network.max_requests_per_host)
            _host_semaphores[host] = sem
        return sem


@contextlib.contextmanager
def host_slot(url: str):
    """占用对指定站点发起请求的名额，名额用尽时等待其他请求完成"""
    host = urlsplit(url).hostname or ''
    held = getattr(_held_hosts, 'hosts', None)
    if held is None:
        held = _held_hosts.hosts = set()
    # 同一线程内的嵌套请求（如cloudscraper处理验证时发起的请求）不重复占用名额，否则可能死锁
    if host in held:
        yield
        return
    with _get_host_semaphore(host):
        held.add(host)
        try:
            yield
        finally:
            held.discard(host)


_original_session_request = requests.Session.request
_request_trace = ContextVar('scrape_request_trace', default=None)
_request_logger = logging.getLogger('javsp.scrape.http')


@contextlib.contextmanager
def trace_scrape_requests(label: str):
    """给同一个抓取任务的请求加上番号和站点，避开翻译等无关请求。"""
    token = _request_trace.set(label)
    try:
        yield
    finally:
        _request_trace.reset(token)


def _limited_session_request(self, method, url, *args, **kwargs):
    with host_slot(url):
        label = _request_trace.get()
        if label is None or not _request_logger.isEnabledFor(logging.DEBUG):
            return _original_session_request(self, method, url, *args, **kwargs)
        verb = method.upper()
        _request_logger.debug('%s 请求 %s %s', label, verb, url)
        try:
            response = _original_session_request(self, method, url, *args, **kwargs)
        except Exception as e:
            _request_logger.debug('%s 请求失败 %s %s：%r', label, verb, url, e)
            raise
        statuses = ' → '.join(f'{r.status_code} {r.url}' for r in (*response.history, response))
        _request_logger.debug('%s 响应 %s：%s', label, verb, statuses)
        return response


requests.Session.request = _limited_session_request


def read_proxy():
    if Cfg().network.proxy_server is None:
        return {}
    else:
        proxy = str(Cfg().network.proxy_server)
        return {'http': proxy, 'https': proxy}

# 与网络请求相关的功能汇总到一个模块中以方便处理，但是不同站点的抓取器又有自己的需求（针对不同网站
# 需要使用不同的UA、语言等）。每次都传递参数很麻烦，而且会面临函数参数越加越多的问题。因此添加这个
# 处理网络请求的类，它带有默认的属性，但是也可以在各个抓取器模块里进行进行定制
class Request():
    """作为网络请求出口并支持各个模块定制功能"""
    def __init__(self, use_scraper=False) -> None:
        # 必须使用copy()，否则各个模块对headers的修改都将会指向本模块中定义的headers变量，导致只有最后一个对headers的修改生效
        self.headers = headers.copy()
        self.cookies = {}

        self.proxies = read_proxy()
        self.timeout = Cfg().network.timeout.total_seconds()
        if not use_scraper:
            self.scraper = None
            self.__get = requests.get
            self.__post = requests.post
            self.__head = requests.head
        else:
            self.scraper = cloudscraper.create_scraper()
            self.__get = self._scraper_monitor(self.scraper.get)
            self.__post = self._scraper_monitor(self.scraper.post)
            self.__head = self._scraper_monitor(self.scraper.head)

    def _scraper_monitor(self, func):
        """监控cloudscraper的工作状态，遇到不支持的Challenge时尝试退回常规的requests请求"""
        def wrapper(*args, **kw):
            try:
                return func(*args, **kw)
            except Exception as e:
                logger.debug(f"无法通过CloudFlare检测: '{e}', 尝试退回常规的requests请求")
                if func == self.scraper.get:
                    return requests.get(*args, **kw)
                else:
                    return requests.post(*args, **kw)
        return wrapper

    def get(self, url, delay_raise=False):
        r = self.__get(url,
                      headers=self.headers,
                      proxies=self.proxies,
                      cookies=self.cookies,
                      timeout=self.timeout)
        if not delay_raise:
            r.raise_for_status()
        return r

    def post(self, url, data, delay_raise=False):
        r = self.__post(url,
                      data=data,
                      headers=self.headers,
                      proxies=self.proxies,
                      cookies=self.cookies,
                      timeout=self.timeout)
        if not delay_raise:
            r.raise_for_status()
        return r

    def head(self, url, delay_raise=True):
        r = self.__head(url,
                      headers=self.headers,
                      proxies=self.proxies,
                      cookies=self.cookies,
                      timeout=self.timeout)
        if not delay_raise:
            r.raise_for_status()
        return r

    def get_html(self, url):
        r = self.get(url)
        html = resp2html(r)
        return html


def request_get(url, cookies={}, timeout=None, delay_raise=False):
    """获取指定url的原始请求"""
    if timeout is None:
        timeout = Cfg().network.timeout.seconds
    
    r = requests.get(url, headers=headers, proxies=read_proxy(), cookies=cookies, timeout=timeout)
    if not delay_raise:
        if r.status_code == 403 and b'>Just a moment...<' in r.content:
            raise SiteBlocked(f"403 Forbidden: 无法通过CloudFlare检测: {url}")
        else:
            r.raise_for_status()
    return r


def request_post(url, data, cookies={}, timeout=None, delay_raise=False):
    """向指定url发送post请求"""
    if timeout is None:
        timeout = Cfg().network.timeout.seconds
    r = requests.post(url, data=data, headers=headers, proxies=read_proxy(), cookies=cookies, timeout=timeout)
    if not delay_raise:
        r.raise_for_status()
    return r


def xpath_first(node, path, default=None):
    """返回xpath匹配到的第一个结果，没有匹配时返回default（用于可选字段，避免页面缺少某个字段时抛出IndexError）"""
    result = node.xpath(path)
    return result[0] if result else default


def get_resp_text(resp: Response, encoding=None):
    """提取Response的文本"""
    if encoding:
        resp.encoding = encoding
    else:
        resp.encoding = resp.apparent_encoding
    return resp.text


def get_html(url, encoding='utf-8'):
    """使用get方法访问指定网页并返回经lxml解析后的document"""
    resp = request_get(url)
    text = get_resp_text(resp, encoding=encoding)
    html = lxml.html.fromstring(text)
    html.make_links_absolute(url, resolve_base_href=True)
    # 清理功能仅应在需要的时候用来调试网页（如prestige），否则可能反过来影响调试（如JavBus）
    # html = cleaner.clean_html(html)
    if hasattr(sys, 'javsp_debug_mode'):
        lxml.html.open_in_browser(html, encoding=encoding)  # for develop and debug
    return html


def resp2html(resp, encoding='utf-8') -> lxml.html.HtmlComment:
    """将request返回的response转换为经lxml解析后的document"""
    text = get_resp_text(resp, encoding=encoding)
    html = lxml.html.fromstring(text)
    html.make_links_absolute(resp.url, resolve_base_href=True)
    # html = cleaner.clean_html(html)
    if hasattr(sys, 'javsp_debug_mode'):
        lxml.html.open_in_browser(html, encoding=encoding)  # for develop and debug
    return html


def post_html(url, data, encoding='utf-8', cookies={}):
    """使用post方法访问指定网页并返回经lxml解析后的document"""
    resp = request_post(url, data, cookies=cookies)
    text = get_resp_text(resp, encoding=encoding)
    html = lxml.html.fromstring(text)
    # jav321提供ed2k形式的资源链接，其中的非ASCII字符可能导致转换失败，因此要先进行处理
    ed2k_tags = html.xpath("//a[starts-with(@href,'ed2k://')]")
    for tag in ed2k_tags:
        tag.attrib['ed2k'], tag.attrib['href'] = tag.attrib['href'], ''
    html.make_links_absolute(url, resolve_base_href=True)
    for tag in ed2k_tags:
        tag.attrib['href'] = tag.attrib['ed2k']
        tag.attrib.pop('ed2k')
    # html = cleaner.clean_html(html)
    # lxml.html.open_in_browser(html, encoding=encoding)  # for develop and debug
    return html


def dump_xpath_node(node, filename=None):
    """将xpath节点dump到文件"""
    if not filename:
        filename = node.tag + '.html'
    with open(filename, 'wt', encoding='utf-8') as f:
        content = etree.tostring(node, pretty_print=True).decode('utf-8')
        f.write(content)


def is_connectable(url, timeout=3):
    """测试与指定url的连接"""
    try:
        r = requests.get(url, headers=headers, timeout=timeout)
        return True
    except requests.exceptions.RequestException as e:
        logger.debug(f"Not connectable: {url}\n" + repr(e))
        return False


def urlretrieve(url, filename=None, reporthook=None, headers=None):
    if "arzon" in url:
        headers["Referer"] = "https://www.arzon.jp/"
    """使用requests实现urlretrieve"""
    # https://blog.csdn.net/qq_38282706/article/details/80253447
    with contextlib.closing(requests.get(url, headers=headers, proxies=read_proxy(), stream=True,
                                         timeout=Cfg().network.timeout.total_seconds())) as r:
        header = r.headers
        with open(filename, 'wb+') as fp:
            bs = 1024
            size = -1
            blocknum = 0
            if "content-length" in header:
                size = int(header["Content-Length"])    # 文件总大小（理论值）
            if reporthook:                              # 写入前运行一次回调函数
                reporthook(blocknum, bs, size)
            for chunk in r.iter_content(chunk_size=1024):
                if chunk:
                    fp.write(chunk)
                    fp.flush()
                    blocknum += 1
                    if reporthook:
                        reporthook(blocknum, bs, size)  # 每写入一次运行一次回调函数


def download(url, output_path, desc=None, show_progress=False):
    """下载指定url的资源。EmbyJav：没有命令行进度条（进度由导入页显示），只返回大小和耗时"""
    referrer = headers.copy()
    referrer['referer'] = url[:url.find('/', 8)+1]  # 提取base_url部分
    start_time = time.time()
    urlretrieve(url, filename=output_path, headers=referrer)
    filesize = os.path.getsize(output_path)
    elapsed = time.time() - start_time
    return {'total': filesize, 'elapsed': elapsed, 'rate': filesize/elapsed if elapsed > 0 else 0}
