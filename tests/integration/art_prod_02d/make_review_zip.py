"""Export tracked D code and review evidence, including an offline bundle based on A's frozen SHA."""
import argparse
import hashlib
import io
import json
from pathlib import Path
import subprocess
import tempfile
import zipfile

BASE = "563438cb2bb3571139d1497c34b85fc125af7a0c"
D01 = "c7567b6af1f24847300c62c7199c8e2fc8c11c5e"
D02_PRODUCT = "d0272a1070a4bb1c3faf8671b7cd41bc3da80fa0"
ROOT = Path(__file__).resolve().parents[3]
PATHS = ["src/client", "assets/source/art-prod-01/ui", "assets/source/art-prod-02/ui",
         "docs/evidence/ART-PROD-01D", "docs/evidence/ART-PROD-02D",
         "tests/integration/art_prod_01d", "tests/integration/art_prod_02d"]


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT)


def export(product, overlay, scene, output):
    head = git("rev-parse", "HEAD").decode().strip()
    git("merge-base", "--is-ancestor", D02_PRODUCT, head)
    assert not git("diff", D02_PRODUCT, head, "--", "src/client"), "supply the reviewed D02 product SHA"
    report = json.loads(git("show", head + ":docs/evidence/ART-PROD-02D/regression.json"))
    assert hashlib.sha256(product.read_bytes()).hexdigest() == report["place_sha256"]
    folder = head + ":docs/evidence/ART-PROD-02D/world/revision/"
    source = json.loads(git("show", folder + "intake.json"))
    fixture = json.loads(git("show", folder + "D-World.assembly.json"))
    assert source["sha256"] == fixture["overlayRevision"]
    assert hashlib.sha256(scene.read_bytes()).hexdigest() == fixture["fixtureSha256"]
    assert source["sha256"].encode() in overlay.read_bytes()
    recorded = io.BytesIO(git("archive","--format=zip",head,*PATHS))
    entries = {}
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
        target = Path(tmp)/output.name
        bundle = Path(tmp)/"D-development.bundle"
        git("bundle","create",str(bundle),"HEAD","^"+BASE)
        with zipfile.ZipFile(target,"w",zipfile.ZIP_DEFLATED,compresslevel=6) as out:
            def add(name,data):
                out.writestr(name,data)
                entries[name] = hashlib.sha256(data).hexdigest()
            with zipfile.ZipFile(recorded) as code:
                for item in code.infolist():
                    if not item.is_dir():
                        add(item.filename,code.read(item))
            add("D-development.bundle",bundle.read_bytes())
            add("places/Product.rbxlx",product.read_bytes())
            add("places/S01-Review.rbxlx",overlay.read_bytes())
            add("places/S01-Light-Robot-LOCAL.rbxlx",scene.read_bytes())
            add("START.html",b'<!doctype html><meta charset="utf-8"><meta http-equiv="refresh" content="0;url=docs/evidence/ART-PROD-02D/design-review.html"><a href="docs/evidence/ART-PROD-02D/design-review.html">Studio review</a>')
            manifest = {"base":BASE,"preservedD01":D01,"product":D02_PRODUCT,"evidence":head,"sha256":entries}
            out.writestr("manifest.json", json.dumps(manifest,indent=2,sort_keys=True)+"\n")
        with zipfile.ZipFile(target) as read:
            assert read.testzip() is None
            for name, expected in entries.items():
                assert hashlib.sha256(read.read(name)).hexdigest() == expected, name
        target.replace(output)
    print(output,head,len(entries),hashlib.sha256(output.read_bytes()).hexdigest())


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    for name in ("product","overlay","scene","output"):
        cli.add_argument(name,type=Path)
    args=cli.parse_args()
    export(args.product,args.overlay,args.scene,args.output)
