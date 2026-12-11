#!/usr/bin/env python3
"""Adapter for one original runner invocation of luau-analyze. Never edits its mirror."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory

from compare_inputs import HERO, analysis_view, check, digest

def main(args):
    expected = json.loads(Path(os.environ["HERO_INPUT_MANIFEST"]).read_text())
    modules = expected["modules"]
    check(len(modules) == 84, "expected 84 frozen ModuleScripts")
    check(len(set(args)) == len(args) and set(args) == set(modules) | set(expected["runnerInputs"]),
          "input set differs from the original suite")
    mirror = Path.cwd()
    def hashes():
        return {name: digest((mirror / name).read_bytes()) for name in args}
    before = hashes()
    check(before == modules | expected["runnerInputs"], "input digest mismatch")

    # Compile the actual extracted code, including HeroSurface04, before adding analysis-only types.
    subprocess.run([os.environ["HERO_REAL_COMPILE"], "--null", *args], check=True)
    with TemporaryDirectory(prefix="hero-analysis-") as tmp:
        shadow = Path(tmp) / "mirror"
        shutil.copytree(mirror, shadow)
        target = shadow / HERO
        view = analysis_view(target.read_bytes())
        target.write_bytes(view)
        for name in args:
            if name != HERO:
                check(digest((shadow / name).read_bytes()) == before[name], name)
        print(f"Real luau-analyze: {len(modules)} ModuleScripts + {len(args)-len(modules)} runner files", flush=True)
        result = subprocess.run([os.environ["HERO_REAL_ANALYZER"], *args], cwd=shadow)
    check(before == hashes(), "runner mirror changed")
    receipt = {"originalModules": len(modules), "compiledUnmodified": args, "analyzed": args,
               "mirrorHashes": before, "analysisViewSha256": digest(view),
               "analyzerExit": result.returncode}
    Path(os.environ["HERO_RECEIPT"]).write_text(json.dumps(receipt, indent=2))
    return result.returncode

if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
