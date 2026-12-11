#!/usr/bin/env python3
"""Build the frozen normal and HERO Places from Rojo sources and named art inputs."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
from xml.etree import ElementTree as XML


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def verify(path, expected):
    actual = digest(path)
    if actual != expected:
        raise ValueError(f"SHA-256 mismatch for {path.name}: {actual}")


def name(node):
    if node.tag != "Item":
        return "@" + node.tag
    return node.findtext("Properties/string[@name='Name']")


def target(root, path):
    node = root
    for part in filter(None, path.split("/")):
        matches = [child for child in node if name(child) == part]
        if len(matches) != 1:
            raise ValueError(f"Expected one {part} in {path}, found {len(matches)}")
        node = matches[0]
    return node


def apply_recipe(root, kit, profile):
    recipe = json.loads((kit / profile / "recipe.json").read_text())
    for row in recipe["models"]:
        parent_path, _, child_name = row["target"].rpartition("/")
        parent = target(root, parent_path)
        model = XML.parse(kit / row["file"]).getroot().find("Item")
        if model is None or name(model) != child_name:
            raise ValueError(f"Invalid model input for {row['target']}")
        model.tail = row["tail"]
        if row["replace"]:
            old = target(root, row["target"])
            index = list(parent).index(old)
            parent.remove(old)
            parent.insert(index, model)
        else:
            if any(name(child) == child_name for child in parent):
                raise ValueError(f"Duplicate model {row['target']}")
            parent.append(model)
    for row in recipe["sources"]:
        prop = target(root, row["target"]).find("Properties/*[@name='Source']")
        prior = hashlib.sha256((prop.text or "").encode()).hexdigest()
        if row["replacesSHA256"] is not None and prior != row["replacesSHA256"]:
            raise ValueError(f"Unexpected source at {row['target']}")
        prop.text = (kit / row["file"]).read_text()
    for path, attrs in recipe["attributes"].items():
        target(root, path).attrib = attrs.copy()
    for path, tail in recipe["tails"].items():
        target(root, path).tail = tail
    # Retain the legacy reference numbers and child order for byte-for-byte compatibility.
    for path, order in recipe["order"].items():
        node = target(root, path)
        children = {name(child): child for child in node if child.tag != "Properties"}
        if set(children) != set(order) or len(order) != len(children):
            raise ValueError(f"Invalid child order at {path}")
        props = [child for child in node if child.tag == "Properties"]
        node[:] = props + [children[key] for key in order]


def build(kit, output, rojo, profile):
    lock = json.loads((kit / "lock.json").read_text())
    required = {k: v for k, v in lock["files"].items() if profile != "normal" or not k.startswith("hero/")}
    for file, sha in required.items():
        verify(kit / file, sha)
    version = subprocess.check_output([rojo, "--version"], text=True).strip()
    if version != "Rojo " + lock["rojoVersion"]:
        raise ValueError(f"Unsupported Rojo version: {version}")
    output.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=output) as work:
        work = Path(work)
        base = work / "base.rbxlx"
        subprocess.run([rojo, "build", str(kit / "base/default.project.json"), "-o", str(base)], check=True)
        verify(base, lock["baseSHA256"])
        tree = XML.parse(base)
        pending = []
        for mode in ["normal", "hero"]:
            if mode == "hero" and profile == "normal":
                break
            apply_recipe(tree.getroot(), kit, mode)
            if profile in ("both", mode):
                filename = "S01-ART04-" + ("LOCAL" if mode == "normal" else "HERO") + ".rbxlx"
                candidate = work / filename
                tree.write(candidate, encoding="utf-8")
                verify(candidate, lock["outputs"][mode])
                pending.append(candidate)
        for candidate in pending:
            destination = output / candidate.name
            if destination.exists():
                verify(destination, digest(candidate))
        for candidate in pending:
            print(digest(candidate), candidate.name)
            os.replace(candidate, output / candidate.name)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--rojo", default=shutil.which("rojo"))
    parser.add_argument("--kit", type=Path, default=Path(__file__).resolve().parent)
    parser.add_argument("--profile", choices=["normal", "hero", "both"], default="both")
    args = parser.parse_args()
    if not args.rojo:
        parser.error("supply the path to Rojo 7.7.0 with --rojo")
    build(args.kit.resolve(), args.out.resolve(), args.rojo, args.profile)
