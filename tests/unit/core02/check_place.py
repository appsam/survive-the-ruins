# /// script
# requires-python = ">=3.12"
# dependencies = []
# ///
# How to run: python3 tests/unit/core02/check_place.py build/core-02.rbxlx
"""Run the real Rojo ModuleScripts in standalone Luau with the Roblox path mapping."""

import json
import posixpath
import re
import shutil
import subprocess
import sys
from graphlib import TopologicalSorter
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import Final
from xml.etree import ElementTree

type Modules = dict[str, str]

REQUIRE: Final = re.compile(r'\brequire\(\s*"([^"]+)"\s*\)')
REQUIRE_CALL: Final = re.compile(r"\brequire\s*\(")
SAFE_NAME: Final = re.compile(r"[A-Za-z0-9_]+")


def read_modules(root: ElementTree.Element, parent: str = "") -> Modules:
    modules: Modules = {}
    for element in root.findall("./Item"):
        name = element.findtext("Properties/string[@name='Name']")
        if name is None:
            continue
        location = f"{parent}{name}"
        if element.get("class") == "ModuleScript":
            source = element.find("Properties/ProtectedString[@name='Source']")
            if source is None:
                source = element.find("Properties/string[@name='Source']")
            assert source is not None, location
            assert all(SAFE_NAME.fullmatch(part) for part in location.split("/")), location
            assert location not in modules, location
            modules[location] = source.text or ""
        else:
            descendants = read_modules(element, f"{location}/")
            assert not modules.keys() & descendants.keys(), location
            modules.update(descendants)
    return modules


def assert_acyclic(modules: Modules) -> None:
    graph: dict[str, set[str]] = {}
    for name, source in modules.items():
        graph[name] = set()
        imports = REQUIRE.findall(source)
        assert len(imports) == len(REQUIRE_CALL.findall(source)), (name, "non-literal require")
        for require in imports:
            if require.startswith("@game/"):
                resolved = require.removeprefix("@game/")
            else:
                assert require.startswith(("./", "../")), (name, require)
                resolved = posixpath.normpath(posixpath.join(posixpath.dirname(name), require))
            assert resolved in modules, (name, resolved)
            if name.startswith("ReplicatedStorage/"):
                assert resolved.startswith("ReplicatedStorage/"), (name, resolved)
            graph[name].add(resolved)
    TopologicalSorter(graph).prepare()
    print(f"Require graph: {len(graph)} ModuleScripts, 0 unresolved edges, 0 cycles.", flush=True)


def main(place: Path, extra_test: Path | None = None) -> None:
    modules = read_modules(ElementTree.parse(place).getroot())
    assert "ReplicatedStorage/Shared/protocols/Protocol" in modules
    assert "ServerScriptService/Server/state/Coordinator" in modules
    assert "ServerScriptService/Server/state/ServerState" in modules
    assert not any(name.startswith("ReplicatedStorage/") and name.endswith("/ServerState") for name in modules)
    assert "ServerScriptService/Server/network/CommandRouter" in modules
    assert_acyclic(modules)
    with TemporaryDirectory() as folder:
        mirror = Path(folder)
        (mirror / ".luaurc").write_text(json.dumps({"aliases": {"game": "./"}}), encoding="utf-8")
        sources: list[str] = []
        for qualified, source in modules.items():
            path = mirror / f"{qualified}.luau"
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(source, encoding="utf-8")
            sources.append(str(path.relative_to(mirror)))
        test = Path(__file__).with_name("run.luau")
        fake = Path(__file__).with_name("FakePorts.luau")
        shutil.copyfile(test, mirror / test.name)
        shutil.copyfile(fake, mirror / fake.name)
        tests = [test.name]
        if extra_test is not None:
            shutil.copyfile(extra_test, mirror / extra_test.name)
            tests.append(extra_test.name)
        subprocess.run(["luau-analyze", *sources, fake.name, *tests], cwd=mirror, check=True)
        for name in tests:
            subprocess.run(["luau", name], cwd=mirror, check=True)


if __name__ == "__main__":
    assert len(sys.argv) == 2, "usage: python3 tests/unit/core02/check_place.py build/core-02.rbxlx"
    main(Path(sys.argv[1]))
