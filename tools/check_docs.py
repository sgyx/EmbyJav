#!/usr/bin/env python3
"""知识库自检（在 Mac 上运行，不放进给 Windows 的工具包）。

用法：python3 tools/check_docs.py

检查三件事：
  1. docs/index.json 的 doc_count 与实际 .md 数一致
  2. 每个 _index.json 列出的 file 都存在，且没有 .md 被漏收
  3. 文档和 CLAUDE.md / AGENTS.md 里出现的代码路径都能打开（路径写错比不写更糟）

第 3 项对下列内容不报错：含 < > 或 ... / … 的模板占位、网址（含 ://，如测试流程里的 deovr:// 示例）、docs/ 下的文档互链、
只写了文件名没写目录的裸引用（那是行文提及，不是路径），以及以 _ 开头的本机目录（不提交）。
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs"
# 文档里常省略的前缀：client/lib 下的 dart 文件常写成 emby/xxx.dart
BASES = (ROOT, ROOT / "client", ROOT / "client" / "lib")
EXT = r"(?:dart|py|bat|yaml|json|xml|plist|kts|entitlements|md)"

failures: list[str] = []


def check_indexes() -> None:
    root = json.loads((DOCS / "index.json").read_text(encoding="utf-8"))
    for cat in root["categories"]:
        key = cat["key"]
        idx_path = ROOT / cat["path"]
        if not idx_path.exists():
            failures.append(f"缺失分类索引 {cat['path']}")
            continue
        idx = json.loads(idx_path.read_text(encoding="utf-8"))
        listed = {d["file"] for d in idx["documents"]}
        actual = {p.name for p in (DOCS / key).glob("*.md")}
        for f in sorted(listed - actual):
            failures.append(f"{key}/_index.json 列了不存在的文件：{f}")
        for f in sorted(actual - listed):
            failures.append(f"{key}：{f} 没有被 _index.json 收录")
        if cat["doc_count"] != len(actual):
            failures.append(f"{key}：index.json doc_count={cat['doc_count']}，实际有 {len(actual)} 篇")
    for extra in ("design_doc", "qa_pending"):
        if extra in root and not (ROOT / root[extra]).exists():
            failures.append(f"index.json 的 {extra} 指向不存在的文件：{root[extra]}")


def check_code_paths() -> None:
    targets = sorted(DOCS.rglob("*.md")) + [ROOT / "CLAUDE.md", ROOT / "AGENTS.md"]
    for md in targets:
        for m in re.finditer(rf"`([^`\s]+\.{EXT})`", md.read_text(encoding="utf-8")):
            raw = m.group(1)
            # 模板占位、通配符、不含目录的裸文件名，以及 _survey/ 这类运行时才生成、不提交的目录一律跳过
            if any(c in raw for c in "<>*…") or "..." in raw or "://" in raw or "/" not in raw or raw.startswith("_"):
                continue
            if raw.startswith("docs/") and (ROOT / raw).exists():
                continue
            if any((base / raw).exists() for base in BASES) or (DOCS / raw).exists():
                continue
            failures.append(f"{md.relative_to(ROOT)}：路径不存在 {raw}")


check_indexes()
check_code_paths()

if failures:
    print("知识库自检未通过：")
    for f in failures:
        print(f"  ✗ {f}")
    sys.exit(1)
print("✓ 知识库自检通过")
