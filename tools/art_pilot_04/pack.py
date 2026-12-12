"""Build the isolated Studio pilot. The normal gameplay candidate remains disabled."""
from pathlib import Path
import argparse
import hashlib
import json
import re
import subprocess

from receipts import DEV, load, resources, scoped

HERE = Path(__file__).resolve().parent


def literal(v):
    if isinstance(v, dict):
        return "{" + ",".join("[" + json.dumps(k) + "]=" + literal(v[k]) for k in sorted(v)) + "}"
    return json.dumps(v, ensure_ascii=False)


def block(src):
    if "]====]" in src:
        raise ValueError("Unexpected long bracket")
    return "[====[" + src + "]====]"


def build(root, dest):
    ev = root / "evidence"
    book = scoped(resources(root), load(ev / "privacy.json"), load(ev / "preload.json"))
    owner, place = load(ev / "owner-scope.json")
    if (owner["visibility"] != "PRIVATE" or owner["user"] != "users/" + DEV["ownerId"]
            or owner["path"] != "universes/" + DEV["universeId"]
            or owner["rootPlace"] != owner["path"] + "/places/" + DEV["placeId"]
            or place["path"] != owner["rootPlace"] or not place["root"]):
        raise ValueError("Not the approved private DEV")
    folder = root / "build/ui/linked"
    modules = {}
    for f in sorted(folder.glob("*.luau")):
        if f.name.endswith(".client.luau"):
            continue
        src = f.read_text()
        if f.stem == "Registry":
            if "enabled=false" not in src:
                raise ValueError("Do not replace an active registry")
            src = "return table.freeze(" + literal(book) + ")\n"
        modules[f.stem] = re.sub(r'require\("\./(\w+)"\)', r'require(script.Parent.\1)', src)
    if len(modules) != 15:
        raise ValueError("Module inventory changed")
    # Bind every key to the immutable generated input hashes, including all limbs.
    for key, row in book["rows"].items():
        if f'["{key}"]="{row["fileSHA256"]}"' not in modules["SourceHashes"]:
            raise ValueError(key)
    module_source = ",\n".join("[" + json.dumps(k) + "]=" + block(v) for k, v in modules.items())
    dest.mkdir(parents=True, exist_ok=False)
    scripts = {
        "prepare.luau": (HERE / "Prepare.luau").read_text()
                        .replace("--@SOURCES", module_source)
                        .replace("--@IMPORT", (HERE / "Templates.luau").read_text()),
        "display.luau": (HERE / "Display.luau").read_text(),
        "draft.luau": (HERE / "Draft.luau").read_text()
                      .replace("--@SOURCES", module_source)
                      .replace("--@IMPORT", (HERE / "Templates.luau").read_text())
                      .replace('"--@CLIENT"', block((HERE / "PrivatePilot.client.luau").read_text())),
    }
    for f, source in scripts.items():
        p = dest / f
        p.write_text(source)
        subprocess.run(["luau-compile", str(p)], check=True, stdout=subprocess.DEVNULL)
    digests = {k: hashlib.sha256(v.encode()).hexdigest() for k, v in {**scripts, **modules}.items()}
    (dest / "source-hashes.json").write_text(json.dumps(digests, indent=2) + "\n")
    print("Studio pilot compiled", len(modules), "modules", len(book["rows"]), "scoped native IDs")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("root", type=Path)
    parser.add_argument("dest", type=Path)
    args = parser.parse_args()
    build(args.root, args.dest)
