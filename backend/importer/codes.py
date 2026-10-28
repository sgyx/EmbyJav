"""从下载文件名里认番号、版本和分段。

规则以用户的 `重命名.py` 为主（现有片库就是它整理出来的，命名要和库里一致），
补上 peach `catalog_rules.py` 认得更好的几类：推广域名、HEYZO 官方文件名、Tokyo-Hot、
素人番号的三位数字前缀、KIRARI 的 `MKBD-S`。两边对比见 docs/P2导入设计.md「番号识别」。

只在导入时用。客户端不识别番号，读 Emby 的外部 ID `num`（CLAUDE.md 硬约束 2）。
"""
from __future__ import annotations

import re
import unicodedata
from dataclasses import dataclass, field

# ---------------------------------------------------------------- 噪声

#: 转载站水印（去掉 TLD 后的标签）。形态和番号一样是「字母+数字」，只能靠名单拦（peach 实证名单）。
REPOST_SITE_LABELS = frozenset({
    "18MY", "22SHT", "7MMTV", "7SHT", "91HOME", "98T", "AAVV333", "BBSXV",
    "BEI88", "BIG2048", "FUCKBE", "GC2048", "HHD800", "HJD2048", "HUACHISHE",
    "JAVDAY", "JAVME", "JITUMI", "KFA11", "KFA33", "MADOUBT", "MTFDZ",
    "NYAP2P", "SES23", "SUPJAV", "THZ", "THZU", "U3C3", "YY2048",
})

_DOMAIN = (r"(?:www\.)?[a-z0-9][a-z0-9-]{1,30}\."
           r"(?:com|net|la|xyz|cc|me|top|vip|club|info|org|tv|app|co|pw|gg|cn)")
#: 名字开头的推广标记：`hhd800.com@`、`www.98t.la@`、`[44x.me]`、`bei88@sis001@`。
_PROMO_HEAD = re.compile(
    rf"^(?:\s*(?:[\[【(（]\s*{_DOMAIN}\s*[\]】)）]|{_DOMAIN}\s*@|[a-z0-9]+@))+\s*", re.I)
#: 名字结尾的推广标记：`-fuckbe.com`、`[javday.tv]`。
#: 不带括号的那种，域名标签里不允许连字符：否则 `ABP-762-fuckbe.com` 会把 `-762-fuckbe.com` 整段当成域名吃掉。
_TAIL_DOMAIN = (r"(?:www\.)?[a-z0-9]{2,30}\."
                r"(?:com|net|la|xyz|cc|me|top|vip|club|info|org|tv|app|co|pw|gg|cn)")
_PROMO_TAIL = re.compile(
    rf"(?:\s*(?:[\[【(（]\s*{_DOMAIN}\s*[\]】)）]|[-_.\s]{_TAIL_DOMAIN}))+\s*$", re.I)

#: 画质、编码词：出现在番号位置上时不是番号（`x265-ABP-123`、`HD-abp-758`）。
IGNORED_PREFIXES = frozenset({
    "AVC", "FHD", "H264", "H265", "HD", "HEVC", "UHD", "X264", "X265", "SD",
    "IMG", "VID", "VIDEO", "PART", "NO",
})

#: 素人番号的三位数字前缀，按 peach 账本实证登记（MAKER_NUMBER_PREFIX）。
#: 紧凑写法 `300mium00123` 要保留 `300`；而 DMM 下载名 `13dsvr01627` 的 `13` 是 DMM 内部编号，要去掉。
#: 只有登记过的字母段才保留数字前缀。
AMATEUR_PREFIX = {
    "ARA": "261", "ENE": "550", "FKOS": "762", "GANA": "200", "GYAN": "278",
    "HHH": "451", "INST": "413", "JAC": "390", "JNT": "390", "KAI": "308",
    "KBI": "336", "LUXU": "259", "MAAN": "300", "MFC": "435", "MIUM": "300",
    "MLA": "476", "NTK": "300", "NTR": "348", "ORETD": "230", "OTIM": "393",
    "SIMM": "345", "SUKE": "428",
}

# ---------------------------------------------------------------- 番号形态

_FC2 = re.compile(r"(?<![A-Z0-9])FC2[\s._-]*(?:PPV[\s._-]*)?(\d{5,9})(?!\d)", re.I)
#: HEYZO 官方文件名 `heyzo_hd_1234_full`：中间是画质档，不是番号。
_HEYZO = re.compile(r"(?<![A-Z0-9])HEYZO[\s._-]*(?:HD|LT|SD|FHD)?[\s._-]*(\d{3,5})(?!\d)", re.I)
#: 一本道、加勒比等「MMDDYY + 分隔符 + 序号」。**分隔符是片商标识**：一本道用 `_`、加勒比用 `-`，
#: 同一天同一序号是两部片，所以原样保留，不统一成 `-`（`重命名.py` 会统一，这里改掉）。
_MMDDYY = r"(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])\d{2}"
_DATE = re.compile(rf"(?<!\d)({_MMDDYY})([-_])(\d{{3}})(?!\d)")
#: Tokyo-Hot：`n1234` / `k1234` 本编、`red-123`。只认名字开头，或名字里写了站名。
_TOKYO_HOT_HEAD = re.compile(r"^(?:([nk])(\d{4})|red[-_](\d{3}))(?![0-9])", re.I)
_TOKYO_HOT_SITE = re.compile(r"(?<![a-z0-9])tokyo[-_. ]?hot(?![a-z0-9])", re.I)
_TOKYO_HOT_INLINE = re.compile(r"(?<![a-z0-9])(?:([nk])(\d{3,5})|red[-_]?(\d{2,4}))(?![a-z0-9])", re.I)
#: KIRARI：序号前带 S（`MKBD-S120`、`MKD-S89`）。
_KIRARI = re.compile(r"(?<![A-Z0-9])(MKB?D)[\s._-]*S(\d{2,4})(?!\d)", re.I)
#: DMM 紧凑命名（`mdvr00388_1`、`13dsvr01627.part1`、`ipx00219`、`SSNI520C`）。
#: 后面可以紧跟 VR、版本后缀（C / CH / UC / U），或分隔符、结尾。
_COMPACT = re.compile(
    r"(?<![A-Z])(\d*)([A-Z]{2,10})(\d{2,7})"
    r"(?!\.(?:COM|NET|TV|ORG|CC)\b)"
    r"(?=VR|(?:UC|CH|C|U)(?:$|[\s._-])|[\s._-]|\.|$)",
    re.I,
)
#: 普通番号 `ABP-123`、`300MIUM-123`、`ABP 123`。
_SEPARATED = re.compile(r"(?<![A-Z0-9])([A-Z0-9]{2,12})[\s._-]+(\d{2,8})(?![A-Z0-9])", re.I)


def normalize(name: str) -> str:
    """全角转半角、去掉首尾空白。"""
    return unicodedata.normalize("NFKC", name).strip()


def strip_promo(name: str) -> str:
    """摘掉头尾的推广域名标记，中间一个字不动（中间的方括号可能是正经信息）。"""
    text = name
    while True:
        stripped = _PROMO_TAIL.sub("", _PROMO_HEAD.sub("", text, count=1), count=1)
        if stripped == text:
            return text.strip(" ._-@")
        text = stripped


def _letters_ok(prefix: str) -> bool:
    return (any(c.isalpha() for c in prefix)
            and prefix not in IGNORED_PREFIXES
            and prefix not in REPOST_SITE_LABELS)


#: 手机录像、截图这类名字开头的词：后面的数字串（`VID_20241015_071039_730`）月日也可能成立，只能整体排除。
_STOPWORD_HEAD = re.compile(r"^(?:IMG|VID|VIDEO|DSC|MOV|PXL|SCREENSHOT|录屏)[\s._-]", re.I)


def extract_code(name: str) -> str | None:
    """从文件名主干（或文件夹名）里认出规范番号；认不出返回 None。"""
    text = strip_promo(normalize(name))
    upper = text.upper()
    if _STOPWORD_HEAD.match(text):
        return None

    m = _FC2.search(upper)
    if m:
        return f"FC2-PPV-{m.group(1)}"
    m = _HEYZO.search(upper)
    if m:
        return f"HEYZO-{m.group(1)}"
    m = _TOKYO_HOT_HEAD.match(text)
    if m:
        return _tokyo_hot(m)
    if _TOKYO_HOT_SITE.search(text):
        m = _TOKYO_HOT_INLINE.search(_TOKYO_HOT_SITE.sub(" ", text))
        if m:
            return _tokyo_hot(m)
    m = _KIRARI.search(upper)
    if m:
        return f"{m.group(1)}-S{m.group(2)}"
    m = _DATE.search(upper)
    if m:
        return f"{m.group(1)}{m.group(2)}{m.group(3)}"

    for m in _COMPACT.finditer(upper):
        digits, letters, number = m.group(1), m.group(2), m.group(3)
        if not _letters_ok(letters) or (digits + letters) in REPOST_SITE_LABELS:
            continue
        # 紧凑写法里的补位零不是番号的一部分（DMM 内部编号把序号补到五位）
        number = number.lstrip("0") or "0"
        prefix = digits if AMATEUR_PREFIX.get(letters) == digits else ""
        return f"{prefix}{letters}-{_pad(number)}"

    for m in _SEPARATED.finditer(upper):
        prefix, number = m.group(1), m.group(2)
        if not _letters_ok(prefix):
            continue
        return f"{prefix}-{number}"
    return None


def _pad(number: str) -> str:
    """紧凑写法去零后补回三位：`ipx00219` → `IPX-219`，`abp00007` → `ABP-007`。"""
    return number.zfill(3)


def _tokyo_hot(m: re.Match) -> str:
    # Tokyo-Hot 编号规范写法是小写（javbus 地址就是 /n1234）
    if m.group(1):
        return f"{m.group(1).lower()}{m.group(2)}"
    return f"red-{m.group(3)}"


# ---------------------------------------------------------------- 版本与分段

@dataclass(frozen=True)
class Parsed:
    """一个视频文件名的识别结果。分段和 VR 的最终判断要看同目录里的其他文件，在 plan.py 里做。"""

    code: str
    #: 版本后缀，按命名顺序：`4K`、`UC`、`C`。
    versions: tuple[str, ...] = ()
    #: 番号后面的单字母分段（`DSVR-1760-A`）。
    letter: str | None = None
    #: `.part2`、`_2`、`-cd2` 这类分段序号。
    part: int | None = None
    #: 已经是 `S01E02` 写法时的集号。
    episode: int | None = None
    #: 文件名或番号前缀里带 VR 标记。
    vr_marked: bool = False
    notes: tuple[str, ...] = field(default=())


_EPISODE = re.compile(r"(?<![A-Z0-9])S(\d{1,2})E(\d{1,3})(?![A-Z0-9])", re.I)
_PART = re.compile(r"(?:\.part|[\s._-]cd|[\s._-]part[\s._-]?)(\d{1,2})(?!\d)", re.I)
_VR_TOKEN = re.compile(r"(?<![A-Z0-9])VR(?![A-Z0-9])", re.I)
_RESOLUTION_4K = re.compile(r"(?<![A-Z0-9])(?:4K|2160P)(?![A-Z0-9])", re.I)


def code_variants(code: str) -> list[str]:
    """番号在文件名里可能的写法，用来定位番号后面跟着什么。紧凑写法的补位零也要算上。"""
    head, _, num = code.upper().rpartition("-")
    if not head:
        return [code.upper()]
    out = [f"{head}{sep}{num}" for sep in ("-", "_", " ", ".", "")]
    out += [f"{head}{num.zfill(5)}", f"{head}{num.zfill(4)}"]
    # 素人番号文件名里可能不带数字前缀
    bare = re.sub(r"^\d+", "", head)
    if bare != head:
        out += [f"{bare}{sep}{num}" for sep in ("-", "_", "")]
    return sorted(set(out), key=len, reverse=True)


def _after_code(upper: str, code: str) -> str | None:
    for v in code_variants(code):
        i = upper.find(v)
        if i >= 0:
            return upper[i + len(v):]
    return None


def parse(stem: str, code: str | None = None) -> Parsed | None:
    """解析视频文件名主干。[code] 为空时自己认；文件名里认不出时调用方可以拿文件夹名认出的番号传进来。"""
    text = strip_promo(normalize(stem))
    code = code or extract_code(text)
    if code is None:
        return None
    upper = text.upper()
    rest = _after_code(upper, code)
    tokens = [t for t in re.split(r"[\s._-]+", rest)] if rest is not None else []
    # 紧凑写法 SSNI520C：版本字母直接贴在序号后面
    if rest and re.match(r"^(UC|CH|C|U)(?:$|[\s._-])", rest):
        tokens.insert(0, re.match(r"^(UC|CH|C|U)", rest).group(1))
    tokens = [t for t in tokens if t]

    letter = None
    part = None
    m = _PART.search(text)
    if m:
        part = int(m.group(1))
    elif tokens and re.fullmatch(r"\d{1,2}", tokens[0]):
        # `mdvr00388_1`、`MIAD573_01`：番号后直接跟的一两位数字是分段
        part = int(tokens[0])
    if tokens and re.fullmatch(r"[A-Z]", tokens[0]) and tokens[0] not in ("C", "U"):
        letter = tokens[0]

    versions: list[str] = []
    if _RESOLUTION_4K.search(rest or "") or "4K" in tokens:
        versions.append("4K")
    if "UC" in tokens or "U" in tokens:
        versions.append("UC")
    elif "C" in tokens or "CH" in tokens or "中文字幕" in text:
        versions.append("C")

    ep = _EPISODE.search(text)
    head = code.split("-", 1)[0]
    return Parsed(
        code=code,
        versions=tuple(versions),
        letter=letter,
        part=part,
        episode=int(ep.group(2)) if ep else None,
        vr_marked=bool(_VR_TOKEN.search(text) or ep or "VR" in head),
    )
