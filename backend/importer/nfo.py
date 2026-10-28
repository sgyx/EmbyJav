"""NFO 处理：拆开拼成一条的标签、把影片 NFO 转成剧集 NFO。

和 tools/series_nfo.py 里 P1 用过的规则相同（那边是给已有多段片补 tvshow.nfo 的一次性脚本）；
这里单独放一份，导入工具打包时不依赖 tools/ 目录。
"""
from __future__ import annotations

import re
import xml.etree.ElementTree as ET
from pathlib import Path

__all__ = ["as_movie", "as_tvshow", "split_joined"]

#: 分集、文件技术信息这类字段不属于剧集层
DROP = {"season", "episode", "displayseason", "displayepisode", "showtitle", "fileinfo", "aired"}


def split_joined(root: ET.Element, tag: str) -> None:
    """有的 NFO 把整个类型列表拼成一条（`a,b,c`），拆回多条并去重。"""
    elements = root.findall(tag)
    if not elements:
        return
    values: list[str] = []
    for el in elements:
        for value in re.split(r"[,，]", el.text or ""):
            value = value.strip()
            if value and value not in values:
                values.append(value)
    position = list(root).index(elements[0])
    for el in elements:
        root.remove(el)
    for offset, value in enumerate(values):
        new = ET.Element(tag)
        new.text = value
        root.insert(position + offset, new)


def _tidy(root: ET.Element) -> bytes:
    split_joined(root, "genre")
    split_joined(root, "tag")
    ET.indent(root)
    return ET.tostring(root, encoding="utf-8", xml_declaration=True)


def as_movie(source: Path) -> bytes:
    """单文件片的 NFO：刮削结果原样，只拆开拼成一条的标签和类型。"""
    return _tidy(ET.parse(source).getroot())


def as_tvshow(source: Path) -> bytes:
    """多段片是 Emby 的剧集，要 tvshow.nfo（P1 发现分段 NFO 读不出资料）。"""
    root = ET.parse(source).getroot()
    root.tag = "tvshow"
    for el in [el for el in root if el.tag in DROP]:
        root.remove(el)
    return _tidy(root)
