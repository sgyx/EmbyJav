"""摸底脚本共用：读取 .env、从名称里找番号、判断文件名形态。"""
from __future__ import annotations

import os
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SURVEY_DIR = ROOT / "_survey"
ENV_KEYS = ("EMBY_URL", "EMBY_USER", "EMBY_PASSWORD", "NAS_ROOTS")

# 只用于摸底统计的宽松规则：找出名称里「像番号」的部分，判断目录和文件的命名形态。
# 正式导入用的识别规则在 P2 合并你的重命名脚本和 peach 的规则后另写。
CODE_RE = re.compile(
    r"(?<![A-Z0-9])("
    r"FC2-PPV-\d{5,9}"
    r"|HEYZO-\d{3,5}"
    r"|\d{6}[-_]\d{2,3}"
    r"|\d{0,4}[A-Z]{2,10}-\d{2,6}"
    r")(?![0-9])",
    re.I,
)
EPISODE_RE = re.compile(r"(?<![A-Z0-9])S\d{1,2}E\d{1,3}(?![0-9])", re.I)
PART_RE = re.compile(r"(?:^|[-_ .])(?:CD|PART|PT|DISC|DISK)\s?\d{1,2}$", re.I)


def load_env() -> dict[str, str]:
    """读取项目根目录的 .env（KEY=VALUE，# 开头为注释），环境变量优先。"""
    values: dict[str, str] = {}
    # Windows 记事本可能存成 `.env.txt`，或带 BOM、GBK 编码，都兼容。
    env_file = next((p for p in (ROOT / ".env", ROOT / ".env.txt") if p.exists()), None)
    if env_file:
        raw = env_file.read_bytes()
        try:
            text = raw.decode("utf-8-sig")
        except UnicodeDecodeError:
            text = raw.decode("gbk")
        for line in text.splitlines():
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, value = line.split("=", 1)
            values[key.strip()] = value.strip().strip('"').strip("'")
    for key in {*values, *ENV_KEYS}:
        if key in os.environ:
            values[key] = os.environ[key]
    return values


def find_code(name: str) -> str | None:
    match = CODE_RE.search(name.upper())
    return match.group(1) if match else None


def folder_shape(name: str) -> str:
    """文件夹名相对于番号的形态，例如「[{番号}] {标题}」。"""
    code = find_code(name)
    if not code:
        return "（不含番号）"
    upper = name.upper()
    if upper == code:
        return "{番号}"
    if upper.startswith(f"[{code}]"):
        return "[{番号}] {标题}" if len(upper) > len(code) + 2 else "[{番号}]"
    if upper.startswith(code):
        return "{番号} {其他}"
    return "{其他} {番号} {其他}"


def file_shape(stem: str) -> str:
    """文件名（不含扩展名）相对于番号的形态。"""
    code = find_code(stem)
    if not code:
        return "（不含番号）"
    upper = stem.upper()
    rest = upper[upper.find(code) + len(code):]
    prefix = upper[: upper.find(code)]
    if prefix:
        return "{其他}{番号}…"
    if not rest:
        return "{番号}"
    if EPISODE_RE.search(rest):
        return "{番号} SxxEyy"
    if PART_RE.search(rest):
        return "{番号}-CDn / partN"
    if re.fullmatch(r"[-_ ]?C", rest):
        return "{番号}-C"
    if re.fullmatch(r"[-_ ]?C[-_ ]?(?:CD|PART|PT)\s?\d{1,2}", rest):
        return "{番号}-C-CDn"
    if re.fullmatch(r"[-_ ]?(?:UC|U)", rest):
        return "{番号}-UC"
    if rest.startswith(" - "):
        return "{番号} - {版本}"
    if re.fullmatch(r"[-_ ][A-H]", rest):
        return "{番号}-A/B/C"
    return "{番号}{其他后缀}"
