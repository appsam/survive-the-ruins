"""Check shipped catalogs, including duplicate keys before Luau table evaluation."""
import collections
import json
from pathlib import Path
import re
import subprocess
import unicodedata

ROOT = Path(__file__).resolve().parents[3]
MODULE = ROOT / "src/client/interface/localization"
ENTRY = re.compile(r'^\s*\[("(?:\\.|[^"\\])*")\] = ("(?:\\.|[^"\\])*"),$', re.M)


def entries(path):
    pairs = [(json.loads(k), json.loads(v)) for k, v in ENTRY.findall(path.read_text())]
    assert len(pairs) == len(dict(pairs)), f"duplicate key in {path}"
    assert all(s.strip() and unicodedata.is_normalized("NFC", s) for _, s in pairs)
    return dict(pairs)


def main():
    locales = {p.stem.replace("_", "-"): entries(p) for p in (MODULE / "packs").glob("*.luau")}
    assert set(locales) == set("en ko ja zh-Hans zh-Hant es pt-BR id th vi fr de".split())
    base = locales["en"]
    assert len(base) >= 724
    parameters = re.compile(r"\{(\w+)\}")
    for locale, pack in sorted(locales.items()):
        assert pack.keys() == base.keys(), locale
        for key, text in pack.items():
            assert collections.Counter(parameters.findall(text)) == collections.Counter(parameters.findall(base[key])), (locale,key)
        print(f"{locale}: {len(pack)}/{len(base)}")
    catalog = json.loads((ROOT / "docs/spec/data/content.json").read_text())["definitions"]
    for definition in catalog:
        content_id = definition["id"]
        category = {"BOT": "robot", "FAC": "facility"}.get(content_id.partition("-")[0], "item")
        assert f"{category}.{content_id}.name" in base
    for key in entries(MODULE / "LegacyKeys.luau").values():
        assert key in base, key
    product = (ROOT / "src/client/Bootstrap.client.luau").read_text()
    for key, suffix in re.findall(r'\btx\("([^"]+)"\s*([,)])', product):
        assert key in base, key
        assert suffix == "," or not parameters.search(base[key]), key
    for key, body in re.findall(r'\btx\("([^"]+)",\s*\{([^{}]*)\}\)', product, re.S):
        args = set(re.findall(r'(?:^|,)\s*(\w+)\s*=', body))
        assert args == set(parameters.findall(base[key])), (key, args)
    subprocess.run(["luau", str(Path(__file__).with_name("catalog_spec.luau"))], check=True)


if __name__ == "__main__":
    main()
