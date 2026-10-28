"""假的刮削：不联网，给每部片写 movie.nfo、poster.jpg、fanart.jpg，要字幕时再写一个 .srt。
番号是 NOPE-001 的当作刮不到。单测直接用 scrape；命令行和客户端的测试通过 EMBYJAV_TEST_SCRAPER 指向本文件。"""
from pathlib import Path


class _R:
    def __init__(self, ok, message=""):
        self.ok, self.message = ok, message


def scrape(item, out: Path, say):
    if item.code == "NOPE-001":
        return _R(False, "3 个站点都没找到这部片")
    say(f"{item.code}：抓取资料")
    out.mkdir(parents=True, exist_ok=True)
    (out / "movie.nfo").write_text(
        f"<movie><title>{item.code}</title><uniqueid type='num'>{item.code}</uniqueid>"
        "<actor><name>演员A</name></actor><tag>巨乳,中出</tag><season>1</season></movie>",
        encoding="utf-8")
    (out / "poster.jpg").write_bytes(b"img")
    (out / "fanart.jpg").write_bytes(b"img")
    wants_sub = not item.multi_part and not ({"C", "UC"} & set(item.versions))
    if wants_sub:
        (out / f"{Path(item.files[0].target_name).stem}.srt").write_text("1", encoding="utf-8")
    return _R(True)
