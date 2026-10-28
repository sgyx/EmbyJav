"""刮削的设置。

EmbyJav：JavSP 原来从 config.yml、命令行、环境变量三处读设置；这里只留一处——程序传进来的设置
（客户端「设置 → 导入与刮削」），没传的项用 DEFAULTS。各抓取器照旧用 `Cfg()` 读，不用改。
DEFAULTS 按用户 2026-10-28 给的 JavSP config.yml 定（数据源顺序、高清封面、字幕、统一女优艺名）。
"""
import copy
from enum import Enum
from typing import Dict, List, Literal, TypeAlias, Union

from confz import BaseConfig, DataSource
from pydantic import Field, NonNegativeInt, PositiveInt
from pydantic_core import Url
from pydantic_extra_types.pendulum_dt import Duration


class Scanner(BaseConfig):
    ignored_id_pattern: List[str]


class CrawlerID(str, Enum):
    airav = 'airav'
    avsox = 'avsox'
    dl_getchu = 'dl_getchu'
    fanza = 'fanza'
    fc2 = 'fc2'
    gyutto = 'gyutto'
    jav321 = 'jav321'
    javbus = 'javbus'
    javdb = 'javdb'
    javmenu = 'javmenu'
    mgstage = 'mgstage'
    prestige = 'prestige'
    d2pass = 'd2pass'
    carib = 'carib'
    heyzo = 'heyzo'


class Network(BaseConfig):
    proxy_server: Url | None
    retry: NonNegativeInt = 3
    timeout: Duration
    proxy_free: Dict[CrawlerID, Url]
    max_requests_per_host: PositiveInt = 4


class CrawlerSelect(BaseConfig):
    def items(self) -> List[tuple[str, list[CrawlerID]]]:
        return [
            ('normal', self.normal),
            ('fc2', self.fc2),
            ('cid', self.cid),
            ('getchu', self.getchu),
            ('gyutto', self.gyutto),
        ]

    def __getitem__(self, index) -> list[CrawlerID]:
        match index:
            case 'normal':
                return self.normal
            case 'fc2':
                return self.fc2
            case 'cid':
                return self.cid
            case 'getchu':
                return self.getchu
            case 'gyutto':
                return self.gyutto
        raise Exception("Unknown crawler type")

    normal: list[CrawlerID]
    fc2: list[CrawlerID]
    cid: list[CrawlerID]
    getchu: list[CrawlerID]
    gyutto: list[CrawlerID]


class MovieInfoField(str, Enum):
    dvdid = 'dvdid'
    cid = 'cid'
    url = 'url'
    plot = 'plot'
    cover = 'cover'
    big_cover = 'big_cover'
    genre = 'genre'
    genre_id = 'genre_id'
    genre_norm = 'genre_norm'
    score = 'score'
    title = 'title'
    ori_title = 'ori_title'
    magnet = 'magnet'
    serial = 'serial'
    actress = 'actress'
    actress_pics = 'actress_pics'
    director = 'director'
    duration = 'duration'
    producer = 'producer'
    publisher = 'publisher'
    uncensored = 'uncensored'
    publish_date = 'publish_date'
    preview_pics = 'preview_pics'
    preview_video = 'preview_video'


class UseJavDBCover(str, Enum):
    yes = "yes"
    no = "no"
    fallback = "fallback"


class Crawler(BaseConfig):
    selection: CrawlerSelect
    required_keys: list[MovieInfoField]
    hardworking: bool
    respect_site_avid: bool
    use_javdb_cover: UseJavDBCover
    normalize_actress_name: bool


class MovieDefault(BaseConfig):
    title: str
    actress: str
    series: str
    director: str
    producer: str
    publisher: str


class TitleSummarize(BaseConfig):
    remove_trailing_actor_name: bool


class NFOSummarize(BaseConfig):
    title_pattern: str
    custom_genres_fields: list[str]
    custom_tags_fields: list[str]


class CoverSummarize(BaseConfig):
    highres: bool


class SubtitleProviderID(str, Enum):
    subtitlecat = 'subtitlecat'


class SubtitleSummarize(BaseConfig):
    enabled: bool = False
    providers: list[SubtitleProviderID] = [SubtitleProviderID.subtitlecat]
    languages: list[str] = ['zh-CN', 'zh-TW']
    skip_hard_sub: bool = True
    skip_if_exists: bool = True
    filename_suffix: str = ''


class Summarizer(BaseConfig):
    default: MovieDefault
    censor_options_representation: list[str]
    title: TitleSummarize
    nfo: NFOSummarize
    cover: CoverSummarize
    subtitle: SubtitleSummarize = Field(default_factory=SubtitleSummarize)


class BaiduTranslateEngine(BaseConfig):
    name: Literal['baidu']
    app_id: str
    api_key: str


class BingTranslateEngine(BaseConfig):
    name: Literal['bing']
    api_key: str


class ClaudeTranslateEngine(BaseConfig):
    name: Literal['claude']
    api_key: str
    model: str = 'claude-haiku-4-5'


class OpenAITranslateEngine(BaseConfig):
    name: Literal['openai']
    url: Url
    api_key: str
    model: str


class GoogleTranslateEngine(BaseConfig):
    name: Literal['google']


TranslateEngine: TypeAlias = Union[
        BaiduTranslateEngine,
        BingTranslateEngine,
        ClaudeTranslateEngine,
        OpenAITranslateEngine,
        GoogleTranslateEngine,
        None]


class TranslateField(BaseConfig):
    title: bool
    plot: bool


class Translator(BaseConfig):
    engine: TranslateEngine = Field(..., discriminator='name')
    fields: TranslateField


DEFAULTS: dict = {
    'scanner': {
        # 认番号前忽略的部分（JavSP 原样）；导入时番号由 EmbyJav 自己认，这里只给字幕搜索兜底用
        'ignored_id_pattern': [
            r'(144|240|360|480|720|1080)[Pp]', r'[24][Kk]', r'\w+2048\.com',
            r'Carib(beancom)?', r'[^a-z\d](f?hd|lt)[^a-z\d]',
        ],
    },
    'network': {
        'proxy_server': None,
        'proxy_free': {
            'avsox': 'https://avsox.click',
            'javbus': 'https://www.seedmm.help',
            'javdb': 'https://javdb368.com',
        },
        'retry': 3,
        'timeout': 'PT10S',
        'max_requests_per_host': 4,
    },
    'crawler': {
        'selection': {
            'normal': ['d2pass', 'carib', 'heyzo', 'airav', 'avsox', 'javbus', 'javdb',
                       'jav321', 'mgstage', 'prestige'],
            'fc2': ['fc2', 'avsox', 'javdb', 'javmenu'],
            'cid': ['fanza'],
            'getchu': ['dl_getchu'],
            'gyutto': ['gyutto'],
        },
        'required_keys': ['cover', 'title'],
        'hardworking': True,
        'respect_site_avid': True,
        'use_javdb_cover': 'fallback',
        'normalize_actress_name': True,
    },
    'summarizer': {
        'default': {
            'title': '#未知标题', 'actress': '#未知女优', 'series': '#未知系列',
            'director': '#未知导演', 'producer': '#未知制作商', 'publisher': '#未知发行商',
        },
        'censor_options_representation': ['无码', '有码', '打码情况未知'],
        'title': {'remove_trailing_actor_name': True},
        # 标签不再把整个类型列表拼成一条（脏标签的来源，方案第 13 节）；类型照常写进 <genre>
        'nfo': {'title_pattern': '{num}', 'custom_genres_fields': ['{censor}'],
                'custom_tags_fields': []},
        'cover': {'highres': True},
        'subtitle': {'enabled': True, 'providers': ['subtitlecat'],
                     'languages': ['zh-CN', 'zh-TW'], 'skip_hard_sub': True,
                     'skip_if_exists': True, 'filename_suffix': ''},
    },
    'translator': {
        'engine': None,
        'fields': {'title': True, 'plot': True},
    },
}

#: 当前生效的设置。DataSource 拿的是这个 dict 的引用，configure() 原地改它。
_DATA: dict = copy.deepcopy(DEFAULTS)


def _merge(base: dict, extra: dict) -> dict:
    for k, v in extra.items():
        if isinstance(v, dict) and isinstance(base.get(k), dict) and v:
            _merge(base[k], v)
        else:
            base[k] = v
    return base


def configure(overrides: dict | None = None) -> None:
    """用程序传入的设置覆盖默认值。必须在第一次调用 Cfg() 之前调用（各抓取器导入时就会读）。"""
    _DATA.clear()
    _DATA.update(_merge(copy.deepcopy(DEFAULTS), copy.deepcopy(overrides or {})))
    # confz 会缓存第一次读到的结果（confz_instance）；重新配置时清掉
    Cfg.confz_instance = None


class Cfg(BaseConfig):
    scanner: Scanner
    network: Network
    crawler: Crawler
    summarizer: Summarizer
    translator: Translator
    CONFIG_SOURCES = DataSource(data=_DATA)
