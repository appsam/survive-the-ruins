"""Run both unmodified archive checks, compile the original sources, and test the typed view."""
import argparse
import json
import os
from pathlib import Path
import runpy
import shlex
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
from xml.etree import ElementTree

from compare_inputs import HERE, HERO, HERO_SHA, PLACE_SHA, analysis_view, check, digest

CORE = "tests/unit/core02/check_place.py"
HOST = "tests/integration/content06/check_host.py"
BASE_TESTS = ["tests/unit/core02/FakePorts.luau", "tests/unit/core02/run.luau"]
HOST_TESTS = ["tests/unit/proto06/robot_spec.luau", "tests/integration/content03/repair_overlay.luau",
              "tests/integration/content06/account.luau"]

def record(cmd, log, env, cwd):
    with log.open("wb") as output:
        status = subprocess.run(cmd, env=env, cwd=cwd, stdout=output, stderr=subprocess.STDOUT).returncode
    return status, log.read_text()

def regressions(repo, place, dest, modules, tools):
    env = dict(os.environ, PYTHONDONTWRITEBYTECODE="1")
    env.pop("PYTHONOPTIMIZE", None)
    outcomes = {}
    with TemporaryDirectory(prefix="hero-cli-") as tmp:
        shim = Path(tmp) / "luau-analyze"
        launcher = shlex.join([sys.executable, str(HERE / "analyze_view.py")])
        shim.write_text('#!/bin/sh\nexec ' + launcher + ' "$@"\n')
        shim.chmod(0o755)
        for label, entry, tests in [("core02", CORE, BASE_TESTS), ("content06", HOST, BASE_TESTS + HOST_TESTS)]:
            cmd = [sys.executable, str(repo / entry), str(place)]
            before, stdout = record(cmd, dest/(label+"-before.log"), env, repo)
            check(before != 0 and "HeroSurface04.luau" in stdout and "Unknown global 'game'" in stdout,
                  "expected original bare analyzer failure")
            manifest = dest/(label+"-inputs.json")
            manifest.write_text(json.dumps({"modules": modules, "runnerInputs": {
                Path(name).name: digest((repo/name).read_bytes()) for name in tests}}, indent=2))
            receipt = dest/(label+"-receipt.json")
            adapted = dict(env, PATH=os.pathsep.join((tmp, env["PATH"])),
                           HERO_REAL_ANALYZER=tools["luau-analyze"], HERO_REAL_COMPILE=tools["luau-compile"],
                           HERO_RECEIPT=str(receipt), HERO_INPUT_MANIFEST=str(manifest))
            after, stdout = record(cmd, dest/(label+"-after.log"), adapted, repo)
            check(after == 0 and json.loads(receipt.read_text())["analyzerExit"] == 0, stdout[-2500:])
            check("84 ModuleScripts, 0 unresolved edges, 0 cycles" in stdout, "graph assertion missing")
            outcomes[label] = {"beforeExit":before,"afterExit":after,"entry":entry,
                               "runtimeTests":[Path(t).name for t in tests if not t.endswith("FakePorts.luau")]}
    return outcomes

def negative_tests(original, dest, tools):
    view = analysis_view(original).decode()
    cases = [
        ("mesh-method", "mesh:SetFaceUVs(face,", "mesh:SetFaceUVZ(face,", "SetFaceUVZ"),
        ("service-return", "return Encoding:Base64Decode(buffer.fromstring(table.concat(chunks)))",
         "local bad: string = Encoding:Base64Decode(buffer.fromstring(table.concat(chunks)))\n    return buffer.fromstring(bad)",
         "buffer"),
        ("mesh-return", "part=p", "local _bad: EditableMesh = p; part=p", "EditableMesh"),
        ("image-argument", "im:WritePixelsBuffer(Vector2.zero,im.Size,unpackFolder(v))",
         'im:WritePixelsBuffer(Vector2.zero,im.Size,"wrong")', "buffer"),
    ]
    env = dict(os.environ)
    results = {}
    with TemporaryDirectory(prefix="hero-type-oracle-") as tmp:
        home = Path(tmp)
        source = home/"probe.luau"
        source.write_text(view)
        check(record([tools["luau-analyze"], source.name], dest/"typed-control.log", env, home)[0] == 0,
              "positive control failed")
        for label, old, new, needle in cases:
            check(view.count(old) == 1, label+" mutation anchor")
            source.write_text(view.replace(old, new))
            line = view[:view.index(old)].count("\n")+1
            subprocess.run([tools["luau-compile"], "--null", source.name], cwd=home, check=True)
            rc, text = record([tools["luau-analyze"],source.name],dest/(label+"-negative.log"),env,home)
            check(rc != 0 and f"probe.luau({line}," in text and "TypeError:" in text and needle in text,
                  label+" failed to detect mutation on its line: "+text)
            results[label]={"lineInView":line,"compileExit":0,"analyzerExit":rc,"mutation":[old,new]}
        source.write_text(view)
        rc, text = record([tools["luau"],source.name],dest/"bare-boundary.log",env,home)
        check(rc != 0 and "HeroSurface04 requires the Roblox engine" in text,"unexpected engine execution")
    return results

if __name__ == "__main__":
    ap=argparse.ArgumentParser()
    ap.add_argument("--repo",required=True,type=Path);ap.add_argument("--place",required=True,type=Path)
    ap.add_argument("--out",required=True,type=Path)
    args=ap.parse_args();repo=args.repo.resolve();place=args.place.resolve();out=args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    check(digest(place.read_bytes())==PLACE_SHA,"different frozen LOCAL place")
    check(sys.flags.optimize == 0, "run with Python assertions enabled")
    for path, pinned in json.loads((HERE/"runner-pins.json").read_text()).items():
        check(digest((repo/path).read_bytes()) == pinned, path)
    sys.dont_write_bytecode=True
    sources=runpy.run_path(str(repo/CORE))["read_modules"](ElementTree.parse(place).getroot())
    modules={k+".luau":digest(v.encode()) for k,v in sources.items()}
    check(len(modules)==84 and modules[HERO]==HERO_SHA,"different ModuleScripts")
    tools={n:str(Path(shutil.which(n)).resolve()) for n in ("luau","luau-analyze","luau-compile")}
    report={"placeSha256":PLACE_SHA,"moduleSha256":HERO_SHA,
            "tools":{k:{"path":v,"sha256":digest(Path(v).read_bytes())} for k,v in tools.items()}}
    report["suites"]=regressions(repo,place,out,modules,tools)
    report["negative"]=negative_tests(sources[HERO[:-5]].encode(),out,tools)
    check(digest(place.read_bytes())==PLACE_SHA,"place changed")
    (out/"result.json").write_text(json.dumps(report,indent=2))
    print(json.dumps(report["suites"],indent=2));print("4/4 negative type oracles passed")
