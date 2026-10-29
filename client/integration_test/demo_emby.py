#!/usr/bin/env python3
"""演示用假 Emby：给 Flutter 客户端截图用，只用标准库。

    python3 client/integration_test/demo_emby.py [端口，默认 8798]

界面巡检（run_tour.sh）会自动起它；任何令牌、用户 ID 都认，所以已登录的 App 只改地址就能连上。

登录页里服务器地址填 http://127.0.0.1:8798，用户名密码随便填。
数据全是虚构的（番号、标题、演员、厂牌），海报 / 横版封面 / 头像由代码画成抽象的电影海报风格 PNG，
同一个番号（含它的各个版本）画出来的图一样，每次启动结果一样。
"""
import json
import math
import random
import re
import struct
import sys
import threading
import zlib
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, unquote, urlparse

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8798

SERVER_ID = "d3m0e3b5e7f14a2c9b1c0a5f6e7d8c9b"
USER_ID = "demo0000user0000demo0000user0000"
VIEW_ID = "1"
TOKEN = "demo-token"
TICKS_PER_MIN = 600_000_000

NOW = datetime.now(timezone.utc).replace(microsecond=0)
rng = random.Random(20261028)


def iso(dt):
    """Emby 的时间写法：7 位小数 + Z。"""
    return dt.strftime("%Y-%m-%dT%H:%M:%S.0000000Z")


# ---------------------------------------------------------------- 数据

# 虚构的演员名（刻意避开真实演员）。前 10 位有头像，后 4 位没有，用来看头像缺失时的退回样式。
ACTOR_NAMES = [
    "月城 しのぶ", "白鳥 凛花", "星野 まどか", "水無月 澪", "朝霧 小夜",
    "柊 あかり", "七瀬 ひなた", "神楽坂 美緒", "橘 ゆずは", "宵待 雫",
    "久遠 志織", "氷室 蛍", "浅葱 みやび", "如月 はづき",
]
ACTORS = [
    {"Id": str(6001 + i), "Name": n, "Tag": ("a%02d" % (i + 1)) if i < 10 else None}
    for i, n in enumerate(ACTOR_NAMES)
]
# 出场权重：前面的人作品多，演员页有高有低
ACTOR_WEIGHTS = [9, 8, 7, 6, 5, 5, 4, 4, 3, 3, 3, 2, 2, 2]

STUDIOS = [
    "夜桜プロダクション", "月華ピクチャーズ", "蒼穹エンタテインメント", "黒猫ワークス",
    "白椿スタジオ", "灯火メディア", "朧月レーベル",
]

TAG_POOL = ["巨乳", "剧情", "单体作品", "美少女", "人妻", "职场OL", "熟女", "制服", "旅行", "恋爱", "偶像", "温泉"]

# (番号前缀, 厂牌序号)
PREFIXES = [
    ("HKRS", 0), ("SAKU", 0), ("MIRA", 1), ("TSUK", 1), ("KANO", 2), ("AOIR", 2), ("SORA", 2),
    ("NAGI", 3), ("KURO", 3), ("YUZU", 4), ("MOMO", 4), ("RIKO", 5), ("HOTA", 5), ("HIME", 6), ("UTSU", 6),
]

REGULAR_TITLES = [
    "閉館後の図書館で待っていたのは、秘密を抱えた君だった",
    "雨上がりの駅、傘を忘れた二人の夜",
    "隣の部屋の静かな人妻と過ごした三日間",
    "新入社員の私が、憧れの先輩に誘われた出張の夜",
    "夏祭りの帰り道、浴衣の彼女がそっと手を握った",
    "終電を逃した金曜日、上司の家で",
    "海辺の民宿、潮騒が止むまで",
    "うたた寝の隙に忍び寄る甘い誘惑",
    "私だけを見てほしい 嫉妬深い元恋人の本音",
    "温泉旅行で偶然出会った美しすぎる女将",
    "週末だけの秘密のルームシェア",
    "転職先の教育係は、昔の憧れの人だった",
    "雪の夜、閉ざされた山荘で",
    "禁断の関係 義姉との甘い同居生活",
    "真夜中のコンビニ、いつも来る彼女",
    "とある地方都市のスナックママの昼と夜",
    "女上司の本当の顔 〜残業が終わらない夜〜",
    "ひと夏の恋、潮風の中で",
    "ホテルの一室、午前二時の告白",
    "元カノと再会した同窓会の夜に",
    "看護師さんの優しい夜勤",
    "憧れのCA、その素顔は",
    "月明かりの下で、もう一度",
    "朝までずっと、そばにいて",
    "引っ越し初日、隣人の彼女が訪ねてきて",
    "テニスサークルの美人OGと夏合宿",
    "お嬢様と執事の秘密の契約",
    "静かな書店のカバーを外した夜",
    "酔った彼女を介抱したら、帰してくれなくなった",
    "社内イベントの準備でふたりきりになった夜",
    "ロングヘアの彼女が髪を切った日",
    "美容室の個室で囁かれた甘い言葉",
    "桜並木の下で交わした約束",
    "旅先の夜行バス、隣の席の彼女",
    "深夜のオフィス、ふたりだけの残業",
    "姉の友人が泊まりに来た週末",
]
SERIES_TITLES = [
    ("長編ドラマ 夜明け前の約束 完全版", 3),
    ("二人の季節 春夏秋冬スペシャル", 4),
    ("密着ドキュメント 一日中ふたりきり", 2),
    ("連続ドラマ 夫の出張中に… 前編・後編", 2),
    ("特別編 総集編BEST 8時間", 4),
    ("ロングバージョン 朧月夜の恋物語", 3),
]
# (前缀, 标题, 段数)；段数 0 = 单文件
VR_WORKS = [
    ("DSVR", "【VR】至近距離で囁かれる添い寝の夜", 0),
    ("VRKM", "【VR】憧れの先輩とふたりきりの旅館", 0),
    ("KAVR", "【VR】再会した旧友との休日 目の前で微笑む彼女", 0),
    ("DSVR", "【VR】主観で体験する同棲生活 完全版", 3),
    ("VRKM", "【VR】密室エレベーターで…", 2),
    ("SIVR", "【VR】お姉さんのマンションで過ごす雨の日", 3),
]

VIDEO_ROOT = "/volume1/Videos/视频"

# ---- 全部条目都放这里：id -> JSON dict
ITEMS = {}
WORKS = []  # {"code","items":[movie/series ids],"kind"}
_next = {"m": 2001, "s": 3001, "e": 4001, "b": 5001}


def new_id(kind):
    v = _next[kind]
    _next[kind] += 1
    return str(v)


def user_data(played=False, pos=0, plays=0, last=None):
    d = {
        "PlaybackPositionTicks": pos,
        "PlayCount": plays,
        "IsFavorite": False,
        "Played": played,
    }
    if last:
        d["LastPlayedDate"] = iso(last)
    return d


def media_sources(item_id, path, runtime, height=1080, size_gb=None):
    size = int((size_gb or runtime / TICKS_PER_MIN * 0.035) * 1024 ** 3)
    return [{
        "Id": "ms" + item_id,
        "Path": path,
        "Container": "mp4",
        "Size": size,
        "RunTimeTicks": runtime,
        "MediaStreams": [
            {"Type": "Video", "Index": 0, "Codec": "hevc", "Height": height, "Width": height * 16 // 9},
            {"Type": "Audio", "Index": 1, "Codec": "aac", "Language": "jpn"},
        ],
    }]


def pick_actors(n):
    chosen = []
    while len(chosen) < n:
        a = rng.choices(range(len(ACTORS)), ACTOR_WEIGHTS)[0]
        if a not in chosen:
            chosen.append(a)
    return chosen


def people_of(idxs):
    out = []
    for i in idxs:
        a = ACTORS[i]
        p = {"Id": a["Id"], "Name": a["Name"], "Type": "Actor", "Role": ""}
        if a["Tag"]:
            p["PrimaryImageTag"] = a["Tag"]
        out.append(p)
    return out


def rand_premiere():
    start = datetime(2019, 1, 1, tzinfo=timezone.utc)
    end = datetime(2026, 9, 20, tzinfo=timezone.utc)
    return start + timedelta(days=rng.randrange((end - start).days))


def rand_created():
    return NOW - timedelta(days=rng.randrange(1, 360), hours=rng.randrange(24), minutes=rng.randrange(60))


def base_item(iid, typ, name, code, title, studio, idxs, tags, premiere, created, path, runtime):
    return {
        "Id": iid,
        "ServerId": SERVER_ID,
        "Name": name,
        "Type": typ,
        "OriginalTitle": title,
        "ProviderIds": {"num": code},
        "People": people_of(idxs),
        "Studios": [{"Name": studio, "Id": str(7001 + STUDIOS.index(studio))}],
        "TagItems": [{"Name": t} for t in tags],
        "Genres": [],
        "ImageTags": {"Primary": "p" + format(zlib.crc32(code.encode()) & 0xFFFFFF, "06x")},
        "BackdropImageTags": ["b" + format(zlib.crc32(code.encode()) & 0xFFFFFF, "06x")],
        "PremiereDate": iso(premiere),
        "ProductionYear": premiere.year,
        "DateCreated": iso(created),
        "Path": path,
        "RunTimeTicks": runtime,
        "IsFolder": typ == "Series",
        "MediaType": "Video" if typ != "Series" else None,
    }


def code_for(prefix, used):
    while True:
        n = rng.randrange(1, 999)
        c = "%s-%03d" % (prefix, n)
        if c not in used:
            used.add(c)
            return c


def build():
    used = set()
    played_idx = {0, 3, 4, 8, 12, 16, 20, 24, 28, 33}
    progress_idx = {1: (0.35, 2), 6: (0.62, 5), 11: (0.12, 9)}  # 序号 -> (进度, 几天前看的)
    c_versions = {2, 7, 13, 19, 25, 30}
    k4_versions = {9}

    # ---- 普通单文件片
    for i, title in enumerate(REGULAR_TITLES):
        prefix, studio_i = PREFIXES[i % len(PREFIXES)]
        code = code_for(prefix, used)
        studio = STUDIOS[studio_i]
        idxs = pick_actors(rng.choice([1, 1, 1, 2, 2, 3]))
        tags = rng.sample(TAG_POOL, rng.randint(2, 4))
        if "单体作品" in tags and len(idxs) > 1:
            tags.remove("单体作品")
        premiere = rand_premiere()
        created = rand_created()
        runtime = rng.randrange(95, 185) * TICKS_PER_MIN
        suffixes = [""]
        if i in c_versions:
            suffixes.append("-C")
        if i in k4_versions:
            suffixes.append("-4K")
            tags = tags + ["4K"]
        ids = []
        for n, suf in enumerate(suffixes):
            iid = new_id("m")
            folder = code + suf
            path = "%s/%s/%s.mp4" % (VIDEO_ROOT, folder, folder)
            vtags = tags + (["中文字幕"] if suf == "-C" else [])
            it = base_item(iid, "Movie", code, code, title, studio, idxs, vtags, premiere,
                           created + timedelta(days=3 * n), path, runtime)
            it["MediaSources"] = media_sources(iid, path, runtime, 2160 if suf == "-4K" else 1080)
            ud = user_data()
            if n == 0 and i in played_idx:
                ud = user_data(True, 0, rng.randint(1, 3), NOW - timedelta(days=rng.randint(3, 90), hours=rng.randrange(24)))
            elif n == 0 and i in progress_idx:
                frac, days = progress_idx[i]
                ud = user_data(False, int(runtime * frac), 0, NOW - timedelta(days=days, hours=rng.randrange(10)))
            it["UserData"] = ud
            ITEMS[iid] = it
            ids.append(iid)
        WORKS.append({"code": code, "ids": ids, "kind": "movie", "vr": False})

    # ---- 非 VR 多段片
    series_state = {
        0: {"played": [1, 2, 3]},
        1: {"played": [1, 2]},
        3: {"played": [1], "progress": (2, 0.45, 1)},
    }
    for si, (title, parts) in enumerate(SERIES_TITLES):
        prefix, studio_i = PREFIXES[(si * 2 + 3) % len(PREFIXES)]
        make_series(code_for(prefix, used), title, STUDIOS[studio_i], parts, series_state.get(si, {}), False, used)

    # ---- VR
    vr_state = {
        1: {"movie_played": True},
        3: {"played": [1], "progress": (2, 0.4, 3)},
        5: {"played": [1, 2, 3]},
    }
    for vi, (prefix, title, parts) in enumerate(VR_WORKS):
        studio = STUDIOS[[2, 3, 0, 0, 3, 2][vi]]
        code = code_for(prefix, used)
        st = vr_state.get(vi, {})
        if parts:
            make_series(code, title, studio, parts, st, True, used)
        else:
            make_vr_movie(code, title, studio, st)

    make_boxsets()


def make_vr_movie(code, title, studio, st):
    iid = new_id("m")
    runtime = rng.randrange(100, 160) * TICKS_PER_MIN
    path = "%s/%s/%s.mp4" % (VIDEO_ROOT, code, code)
    it = base_item(iid, "Movie", code, code, title, studio, pick_actors(1),
                   ["VR", "单体作品", "美少女"], rand_premiere(), rand_created(), path, runtime)
    it["MediaSources"] = media_sources(iid, path, runtime, 3840)
    it["UserData"] = (user_data(True, 0, 1, NOW - timedelta(days=12)) if st.get("movie_played") else user_data())
    ITEMS[iid] = it
    WORKS.append({"code": code, "ids": [iid], "kind": "movie", "vr": True})


def make_series(code, title, studio, parts, st, vr, used):
    sid = new_id("s")
    idxs = pick_actors(1 if vr else rng.choice([1, 2, 2, 3]))
    tags = (["VR", "剧情"] if vr else rng.sample(TAG_POOL, 3) + ["剧情"])
    tags = list(dict.fromkeys(tags))
    premiere, created = rand_premiere(), rand_created()
    folder = "%s/%s" % (VIDEO_ROOT, code)
    series = base_item(sid, "Series", code, code, title, studio, idxs, tags, premiere, created, folder, 0)
    series["RecursiveItemCount"] = parts
    series["ChildCount"] = parts
    ITEMS[sid] = series
    played = set(st.get("played", []))
    prog = st.get("progress")
    last = None
    for n in range(1, parts + 1):
        eid = new_id("e")
        rt = rng.randrange(38, 75) * TICKS_PER_MIN
        epath = "%s/%s S01E%02d.mp4" % (folder, code, n)
        ep = {
            "Id": eid, "ServerId": SERVER_ID, "Name": "%s S01E%02d" % (code, n), "Type": "Episode",
            "IndexNumber": n, "ParentIndexNumber": 1, "SeriesId": sid, "SeriesName": code,
            "ProviderIds": {}, "People": [], "Studios": [], "TagItems": [],
            "ImageTags": dict(series["ImageTags"]), "BackdropImageTags": [],
            "DateCreated": iso(created), "Path": epath, "RunTimeTicks": rt,
            "MediaType": "Video", "IsFolder": False,
            "MediaSources": media_sources(eid, epath, rt, 3840 if vr else 1080),
        }
        ud = user_data()
        if n in played:
            when = NOW - timedelta(days=8 - n, hours=n)
            ud = user_data(True, 0, 1, when)
            last = when
        elif prog and prog[0] == n:
            when = NOW - timedelta(days=prog[2], hours=3)
            ud = user_data(False, int(rt * prog[1]), 0, when)
            last = when
        ep["UserData"] = ud
        ITEMS[eid] = ep
    refresh_series(sid)
    WORKS.append({"code": code, "ids": [sid], "kind": "series", "vr": vr})


def episodes_of(sid):
    return sorted((i for i in ITEMS.values() if i.get("SeriesId") == sid), key=lambda e: e["IndexNumber"])


def refresh_series(sid):
    eps = episodes_of(sid)
    unplayed = sum(1 for e in eps if not e["UserData"]["Played"])
    lasts = [e["UserData"]["LastPlayedDate"] for e in eps if e["UserData"].get("LastPlayedDate")]
    ud = {"UnplayedItemCount": unplayed, "Played": unplayed == 0, "PlaybackPositionTicks": 0,
          "PlayCount": 0, "IsFavorite": False}
    if lasts:
        ud["LastPlayedDate"] = max(lasts)
    s = ITEMS[sid]
    s["UserData"] = ud
    s["RunTimeTicks"] = sum(e["RunTimeTicks"] for e in eps) // max(len(eps), 1)


BOXSETS = {}  # id -> {"item":..., "members":[ids]}


def make_boxsets():
    def ids_of(works):
        return [i for w in works for i in w["ids"]]

    regular = [w for w in WORKS if not w["vr"] and w["kind"] == "movie"]
    series = [w for w in WORKS if not w["vr"] and w["kind"] == "series"]
    vr = [w for w in WORKS if w["vr"]]
    defs = [
        ("夜桜プロダクション 春の特選", ids_of(regular[0:8])),
        ("傑作ドラマ選", ids_of(series[:4] + regular[10:13])),
        ("VR 厳選コレクション", ids_of(vr)),
    ]
    for name, members in defs:
        bid = new_id("b")
        BOXSETS[bid] = {"members": members, "item": {
            "Id": bid, "ServerId": SERVER_ID, "Name": name, "Type": "BoxSet", "IsFolder": True,
            "ChildCount": len(members), "ProviderIds": {},
            "ImageTags": {"Primary": "p" + format(zlib.crc32(name.encode()) & 0xFFFFFF, "06x")},
            "BackdropImageTags": [], "UserData": {"Played": False, "PlaybackPositionTicks": 0},
            "DateCreated": iso(NOW - timedelta(days=40)),
        }}


VIEW = {
    "Id": VIEW_ID, "ServerId": SERVER_ID, "Name": "视频", "Type": "CollectionFolder",
    "CollectionType": "movies", "IsFolder": True, "ImageTags": {}, "BackdropImageTags": [],
}
DISPLAY_PREFS = {}  # (id, client) -> dict
PREFS_LOCK = threading.Lock()
LIBRARY_SCANS = [0]  # 收到过几次 Library/Refresh；/ScheduledTasks 的上次结束时间跟着变

# ---------------------------------------------------------------- 图片

PALETTES = [
    ((26, 34, 62), (68, 84, 130), (196, 150, 142), (244, 196, 166)),   # 暮色蓝
    ((10, 38, 44), (26, 84, 92), (176, 138, 96), (228, 190, 126)),     # 深青
    ((42, 22, 50), (102, 52, 96), (214, 148, 140), (250, 204, 174)),   # 梅紫
    ((50, 28, 20), (148, 84, 46), (232, 184, 122), (255, 232, 184)),   # 琥珀
    ((66, 38, 42), (172, 110, 104), (238, 198, 176), (255, 238, 216)), # 肤色玫瑰
    ((30, 32, 44), (86, 80, 106), (188, 158, 168), (236, 208, 206)),   # 灰藕紫
    ((14, 30, 28), (46, 74, 64), (166, 168, 130), (232, 226, 176)),    # 夜林
    ((40, 14, 24), (118, 38, 56), (226, 140, 110), (252, 196, 150)),   # 绯红黄昏
    ((18, 20, 46), (50, 54, 118), (222, 168, 110), (255, 220, 160)),   # 靛蓝与金
    ((36, 40, 34), (108, 116, 94), (224, 206, 176), (250, 240, 214)),  # 鼠尾草与沙
]


def _lerp(a, b, t):
    return a + (b - a) * t


def _mix(c1, c2, t):
    return (_lerp(c1[0], c2[0], t), _lerp(c1[1], c2[1], t), _lerp(c1[2], c2[2], t))


def _smooth(e0, e1, x):
    if e0 == e1:
        return 0.0 if x < e0 else 1.0
    t = min(1.0, max(0.0, (x - e0) / (e1 - e0)))
    return t * t * (3 - 2 * t)


def _png(w, h, rows):
    raw = b"".join(rows)

    def chunk(tag, data):
        c = struct.pack(">I", len(data)) + tag + data
        return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 4))
            + chunk(b"IEND", b""))


def render_art(seed, w, h, kind):
    """kind: poster / backdrop / person。同一个 seed 画出来是同一张图，只是尺寸不同。"""
    r = random.Random(seed)
    c0, c1, c2, accent = r.choice(PALETTES)
    # 竖向渐变带一点倾斜
    ang = r.uniform(-0.5, 0.5)
    ca, sa = math.cos(ang), math.sin(ang)
    lut = []
    for i in range(256):
        t = i / 255
        lut.append(_mix(c0, c1, t / 0.55) if t < 0.55 else _mix(c1, c2, (t - 0.55) / 0.45))
    aspect = w / h
    # 大圆（月亮 / 夕阳）和一个小一点的光斑
    cx, cy = r.uniform(0.25, 0.75), r.uniform(0.18, 0.5)
    rad = r.uniform(0.16, 0.30)
    cx2, cy2 = r.uniform(0.1, 0.9), r.uniform(0.3, 0.8)
    rad2 = r.uniform(0.35, 0.6)
    disc_alpha = r.uniform(0.10, 0.28)
    glow_alpha = r.uniform(0.12, 0.30)
    radial = r.random() < 0.35 and kind != "person"
    rows = []
    person = kind == "person"
    inv_w, inv_h = 1.0 / w, 1.0 / h
    for y in range(h):
        v = y * inv_h
        row = bytearray(1 + 3 * w)
        o = 1
        for x in range(w):
            u = x * inv_w
            if radial:
                t = min(1.0, math.hypot((u - 0.5) * aspect, v - 0.4) * 1.5)
                t = 1 - t * 0.9
            else:
                t = ((u - 0.5) * sa + (v - 0.5) * ca) * 0.9 + 0.5
            br, bg, bb = lut[int(min(1.0, max(0.0, t)) * 255)]
            # 柔光斑
            d2 = ((u - cx2) * aspect) ** 2 + (v - cy2) ** 2
            g = math.exp(-d2 / (2 * (rad2 * 0.5) ** 2)) * glow_alpha * 0.6
            # 大圆
            d = math.sqrt(((u - cx) * aspect) ** 2 + (v - cy) ** 2)
            disc = (1 - _smooth(rad * 0.92, rad * 1.0, d)) * disc_alpha
            halo = math.exp(-(d / (rad * 2.2)) ** 2) * glow_alpha
            a = min(0.85, g + disc + halo)
            R = br + (accent[0] - br) * a
            G = bg + (accent[1] - bg) * a
            B = bb + (accent[2] - bb) * a
            if person:
                # 头像：半身剪影
                hd = math.hypot((u - 0.5) * aspect, v - 0.40)
                head = 1 - _smooth(0.17 - 0.012, 0.17 + 0.012, hd)
                sd = math.hypot((u - 0.5) / 0.46, (v - 1.05) / 0.36)
                body = 1 - _smooth(1.0 - 0.035, 1.0 + 0.035, sd)
                nk = (1 - _smooth(0.07, 0.085, abs(u - 0.5) * aspect)) * _smooth(0.5, 0.55, v) * (1 - _smooth(0.66, 0.72, v))
                m = max(head, body, nk * 0.9) * 0.82
                sil = _mix(c0, (8, 8, 12), 0.45)
                R += (sil[0] - R) * m
                G += (sil[1] - G) * m
                B += (sil[2] - B) * m
            # 暗角
            vg = 1 - 0.55 * ((u - 0.5) ** 2 + (v - 0.5) ** 2) * 2.0
            if kind == "poster":
                vg *= 1 - 0.45 * _smooth(0.62, 1.0, v)
            elif kind == "backdrop":
                vg *= 1 - 0.35 * _smooth(0.7, 1.0, v)
            # 颗粒
            hh = (x * 374761393 + y * 668265263 + seed) & 0xFFFFFFFF
            hh = ((hh ^ (hh >> 13)) * 1274126177) & 0xFFFFFFFF
            n = ((hh >> 24) & 7) - 3.5
            row[o] = min(255, max(0, int(R * vg + n)))
            row[o + 1] = min(255, max(0, int(G * vg + n)))
            row[o + 2] = min(255, max(0, int(B * vg + n)))
            o += 3
        rows.append(bytes(row))
    return _png(w, h, rows)


IMG_CACHE = {}
IMG_LOCK = threading.Lock()
BUCKETS = {"poster": (160, 240, 320), "backdrop": (320, 640, 800), "person": (120, 200, 300)}
RATIO = {"poster": 1.5, "backdrop": 0.625, "person": 4 / 3}


def image_bytes(kind, seed_key, max_width):
    buckets = BUCKETS[kind]
    want = max_width or buckets[-1]
    w = next((b for b in buckets if b >= want), buckets[-1])
    key = (kind, seed_key, w)
    with IMG_LOCK:
        hit = IMG_CACHE.get(key)
    if hit:
        return hit
    seed = zlib.crc32(seed_key.encode()) & 0x7FFFFFFF
    data = render_art(seed, w, int(w * RATIO[kind]), kind)
    with IMG_LOCK:
        IMG_CACHE[key] = data
    return data


def code_of(item_id):
    it = ITEMS.get(item_id) or {}
    return it.get("ProviderIds", {}).get("num") or ""


def seed_for_item(item_id):
    """同一番号（各版本）、同一部多段片的各段，图一样。"""
    it = ITEMS.get(item_id)
    if it:
        if it["Type"] == "Episode":
            return code_of(it["SeriesId"])
        return code_of(item_id) or item_id
    if item_id in BOXSETS:
        return "boxset:" + BOXSETS[item_id]["item"]["Name"]
    for a in ACTORS:
        if a["Id"] == item_id:
            return "person:" + a["Id"]
    return "other:" + item_id


# ---------------------------------------------------------------- HTTP

def clean(it):
    return {k: v for k, v in it.items() if v is not None}


def listing(items, start=0, limit=None):
    total = len(items)
    page = items[start:] if limit is None else items[start:start + limit]
    return {"Items": [clean(i) for i in page], "TotalRecordCount": total, "StartIndex": start}


def work_items(types):
    out = []
    for w in WORKS:
        for iid in w["ids"]:
            it = ITEMS[iid]
            if not types or it["Type"] in types:
                out.append(it)
    return out


def resume_items(limit):
    rs = [i for i in ITEMS.values()
          if i["Type"] in ("Movie", "Episode") and i["UserData"].get("PlaybackPositionTicks", 0) > 0
          and not i["UserData"]["Played"]]
    rs.sort(key=lambda i: i["UserData"].get("LastPlayedDate", ""), reverse=True)
    return rs[:limit]


def mark_played(item_id):
    it = ITEMS.get(item_id)
    if not it:
        return None
    targets = episodes_of(item_id) if it["Type"] == "Series" else [it]
    for t in targets:
        t["UserData"].update({"Played": True, "PlaybackPositionTicks": 0,
                              "PlayCount": max(1, t["UserData"].get("PlayCount", 0)),
                              "LastPlayedDate": iso(datetime.now(timezone.utc))})
    if it["Type"] == "Series":
        refresh_series(item_id)
    elif it["Type"] == "Episode":
        refresh_series(it["SeriesId"])
    return it["UserData"]


USER = {
    "Id": USER_ID, "Name": "demo", "ServerId": SERVER_ID, "HasPassword": True,
    "Policy": {"IsAdministrator": True},
}


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    # --- 输出
    def _send(self, body, code=200, ctype="application/json; charset=utf-8", extra=None):
        data = body if isinstance(body, bytes) else json.dumps(body, ensure_ascii=False).encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(data)

    def _empty(self, code=204):
        self.send_response(code)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def _notfound(self):
        self._send({"error": "not found", "path": self.path}, 404)

    # --- 解析
    def _parse(self):
        url = urlparse(self.path)
        path = unquote(url.path)
        if path.startswith("/emby"):
            path = path[5:]
        q = {k.lower(): v[0] for k, v in parse_qs(url.query).items()}
        return path.rstrip("/") or "/", q

    def _body(self):
        n = int(self.headers.get("Content-Length") or 0)
        return self.rfile.read(n) if n else b""

    # --- 方法
    def do_GET(self):
        try:
            self._get()
        except (BrokenPipeError, ConnectionResetError):
            pass

    def do_POST(self):
        try:
            self._post()
        except (BrokenPipeError, ConnectionResetError):
            pass

    def do_DELETE(self):
        self._body()
        self._empty()

    def _get(self):
        path, q = self._parse()
        parts = [p for p in path.split("/") if p]

        if path in ("/System/Info/Public", "/System/Info"):
            return self._send({"ServerName": "演示 Emby", "Version": "4.9.5.0", "Id": SERVER_ID,
                               "OperatingSystem": "Linux"})
        if path == "/Users/Public":
            return self._send([])
        if path == "/ScheduledTasks":
            # 导入后客户端等「扫描媒体库」跑完再读片库：假 Emby 收到 Library/Refresh 就算立刻扫完
            return self._send([{"Name": "Scan media library", "Key": "RefreshLibrary", "State": "Idle",
                                "LastExecutionResult": {"EndTimeUtc": f"scan-{LIBRARY_SCANS[0]}"}}])

        # /Users/<id>...
        if parts[:1] == ["Users"] and len(parts) >= 2:
            if len(parts) == 2:
                return self._send(dict(USER, Id=parts[1]))
            sub = parts[2]
            if sub == "Views" and len(parts) == 3:
                return self._send({"Items": [VIEW], "TotalRecordCount": 1})
            if sub == "Items":
                if len(parts) == 3:
                    return self._items(q)
                if parts[3] == "Resume":
                    items = resume_items(int(q.get("limit", 40)))
                    return self._send(listing(items))
                if len(parts) == 4:
                    iid = parts[3]
                    it = ITEMS.get(iid) or (BOXSETS.get(iid) or {}).get("item") or (VIEW if iid == VIEW_ID else None)
                    return self._send(clean(it)) if it else self._notfound()

        if parts[:1] == ["Shows"] and len(parts) == 3 and parts[2] == "Episodes":
            eps = episodes_of(parts[1])
            return self._send(listing(eps))

        if parts[:1] == ["Items"] and len(parts) >= 3 and parts[2] == "Images":
            return self._image(parts, q)

        if parts[:1] == ["DisplayPreferences"] and len(parts) == 2:
            with PREFS_LOCK:
                prefs = DISPLAY_PREFS.get((parts[1], q.get("client", "")))
            return self._send(prefs or {"Id": parts[1], "CustomPrefs": {}})

        if parts[:1] == ["Videos"]:
            return self._notfound()
        self._notfound()

    def _items(self, q):
        types = {t for t in q.get("includeitemtypes", "").split(",") if t}
        start = int(q.get("startindex", 0) or 0)
        limit = int(q["limit"]) if q.get("limit") else None
        parent = q.get("parentid")
        if "BoxSet" in types:
            items = [b["item"] for b in BOXSETS.values()]
            items.sort(key=lambda i: i["Name"])
            return self._send(listing(items, start, limit))
        if parent in BOXSETS:
            items = [ITEMS[i] for i in BOXSETS[parent]["members"]]
            return self._send(listing(items, start, limit))
        if parent in ITEMS and ITEMS[parent]["Type"] == "Series":
            return self._send(listing(episodes_of(parent), start, limit))
        if parent in (VIEW_ID, None, ""):
            return self._send(listing(work_items(types), start, limit))
        self._send(listing([]))

    def _image(self, parts, q):
        # /Items/<id>/Images[/<Type>[/<n>]]
        iid = parts[1]
        known = iid in ITEMS or iid in BOXSETS or any(a["Id"] == iid for a in ACTORS) or iid == VIEW_ID
        if not known:
            return self._notfound()
        if len(parts) == 3:
            return self._send([{"ImageType": "Primary", "ImageIndex": 0, "Path": "/demo/%s.jpg" % iid}])
        typ = parts[3]
        mw = int(q["maxwidth"]) if q.get("maxwidth", "").isdigit() else 0
        is_person = any(a["Id"] == iid for a in ACTORS)
        if typ == "Primary":
            kind = "person" if is_person else "poster"
        elif typ == "Backdrop":
            kind = "backdrop"
        else:
            return self._notfound()
        if is_person and not next(a for a in ACTORS if a["Id"] == iid)["Tag"]:
            return self._notfound()
        data = image_bytes(kind, seed_for_item(iid), mw)
        self._send(data, 200, "image/png", {"Cache-Control": "public, max-age=86400"})

    def _post(self):
        path, q = self._parse()
        raw = self._body()
        parts = [p for p in path.split("/") if p]

        if path == "/Users/AuthenticateByName":
            return self._send({"AccessToken": TOKEN, "ServerId": SERVER_ID,
                               "User": dict(USER)})
        if parts[:1] == ["DisplayPreferences"] and len(parts) == 2:
            try:
                body = json.loads(raw or b"{}")
            except ValueError:
                body = {}
            body.setdefault("Id", parts[1])
            with PREFS_LOCK:
                DISPLAY_PREFS[(parts[1], q.get("client", ""))] = body
            return self._empty()
        if parts[:1] == ["Items"] and len(parts) == 3 and parts[2] == "PlaybackInfo":
            it = ITEMS.get(parts[1])
            if not it:
                return self._notfound()
            return self._send({"MediaSources": it.get("MediaSources") or [], "PlaySessionId": "demo-session"})
        if parts[:1] == ["Users"] and len(parts) == 4 and parts[2] == "PlayedItems":
            ud = mark_played(parts[3])
            return self._send(ud) if ud else self._notfound()
        if parts[:1] == ["Items"] and len(parts) >= 3 and parts[2] == "Images":
            return self._empty()
        if path == "/Library/Refresh":
            LIBRARY_SCANS[0] += 1
            return self._empty()
        # Sessions/*、Sessions/Logout 等
        return self._empty()


class Server(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def handle_error(self, request, client_address):
        pass


build()

if __name__ == "__main__":
    print("演示 Emby：http://127.0.0.1:%d  （%d 部作品，%d 个条目）" % (PORT, len(WORKS), len(ITEMS)), flush=True)
    Server(("127.0.0.1", PORT), Handler).serve_forever()
