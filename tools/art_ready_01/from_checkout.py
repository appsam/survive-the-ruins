#!/usr/bin/env python3
"""Assemble a fresh source kit from the pinned Git revision and an offline model-input store."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

import build


def materialize(repo, models, output, tooling):
    lock = json.loads((tooling / "lock.json").read_text())
    revision = lock["inputCommits"]["D"]
    if output.exists():
        raise FileExistsError(f"Choose a new kit directory: {output}")
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as scratch:
        staged = Path(scratch) / "kit"
        for relative, expected in lock["files"].items():
            destination = staged / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            if relative == "base/src/client/visuals/init.meta.json":
                destination.write_bytes(b"{}\n")
            elif relative.startswith("base/"):
                git_path = relative.removeprefix("base/")
                with destination.open("wb") as stream:
                    subprocess.run(["git", "-C", repo, "cat-file", "blob",
                                    f"{revision}:{git_path}"], stdout=stream, check=True)
            else:
                source_root = models if "/models/" in relative else tooling
                shutil.copyfile(source_root / relative, destination)
            build.verify(destination, expected)
        for script in ("build.py", "from_checkout.py", "lock.json"):
            shutil.copyfile(tooling / script, staged / script)
        staged.rename(output)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", required=True, type=Path)
    parser.add_argument("--models", required=True, type=Path, help="Root containing normal/models and hero/models")
    parser.add_argument("--out", required=True, type=Path)
    args = parser.parse_args()
    materialize(args.repo.resolve(), args.models.resolve(), args.out.resolve(), Path(__file__).resolve().parent)
