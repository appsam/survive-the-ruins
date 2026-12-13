"""Patch UI labels by key. Preserve all runtime tokens, catalog keys and item identities."""
from collections import Counter
from pathlib import Path
import re

TABLE = Path(__file__).with_name("korean.tsv")
ROW = re.compile(r'^(\s*\["([^"]+)"\]\s*=\s*")([^"\n]*)(",)$', re.MULTILINE)
TOKEN = re.compile(r"\{[^}]+\}")


def apply(source: str) -> str:
    pending = {}
    for line in TABLE.read_text(encoding="utf-8").splitlines():
        if not line or line.startswith("#"):
            continue
        key, text = line.split("\t")
        if key in pending or not text.strip() or '"' in text or "\\" in text or key.startswith("item."):
            raise ValueError(("invalid label", key))
        pending[key] = text

    def replace(match):
        before, key, old, end = match.groups()
        text = pending.pop(key, old)
        if Counter(TOKEN.findall(old)) != Counter(TOKEN.findall(text)):
            raise ValueError(("format changed", key))
        return before + text + end

    result = ROW.sub(replace, source)
    if pending:
        raise ValueError(("unknown labels", sorted(pending)))
    return result
