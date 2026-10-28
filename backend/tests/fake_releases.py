"""假的新片来源（不联网）：单测、命令行测试、客户端测试用 EMBYJAV_TEST_RELEASES 指向它。"""
NAME = "test"

_ACTORS = {"三上悠亜": "okq", "河北彩伽": "x1"}
_RELEASES = {
    "okq": [
        {"code": "SONE-999", "title": "新作", "date": "2026-10-20", "cover": "https://example.invalid/sone999.jpg",
         "url": "https://example.invalid/SONE-999"},
        {"code": "OFJE-667", "title": "見上げフェラチオ88射精ラッシュ ベスト", "date": "2026-10-09"},
        {"code": "SSIS-001", "title": "已在库里的旧片", "date": "2021-01-01"},
    ],
    "x1": [{"code": "MIDV-001", "title": "x", "date": "2026-10-01"}],
}


def find_actor(name, codes):
    if name == "坏网站":
        raise RuntimeError("网站打不开")
    if name not in _ACTORS:
        raise LookupError("来源网站上找不到这位演员")
    return _ACTORS[name], ""


def releases(source_id, since):
    return _RELEASES.get(source_id, [])
