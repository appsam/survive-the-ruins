"""Prepare D runtime assets from the twelve C02 game models and C's transparent renders."""
import argparse
import hashlib
import json
from pathlib import Path
import runpy


def checksum(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def build(source, destination):
    here = Path(__file__).resolve().parent
    repo = here.parents[3]
    tools = repo / "assets/source/art-prod-01/ui"
    manifest = {}
    previous = json.loads((tools / "render-manifest.json").read_text())
    for content_id in sorted(previous):
        small = content_id in ("MAT-01", "MAT-03", "TOOL-07")
        image = ("icons" if small else "model-renders") + "/" + content_id + ".png"
        entry = {}
        for field, digest, rel in [
            ("render", "sha256", image),
            ("blender", "blenderSha256", f"source/{content_id}.blend"),
            ("mesh", "meshSha256", f"game/LOD0/{content_id}.glb"),
            ("lod1", "lod1Sha256", f"game/LOD1/{content_id}.glb"),
        ]:
            entry[field], entry[digest] = rel, checksum(source / rel)
        manifest[content_id] = entry
    destination.mkdir(parents=True, exist_ok=True)
    runpy.run_path(str(tools / "package_icons.py"))["pack"](manifest, source, destination / "ProductIcons.rbxmx")
    runpy.run_path(str(tools / "package_product_meshes.py"))["build"](source, repo, destination)
    ledger = destination / "product-meshes.json"
    data = json.loads(ledger.read_text())
    data["source"] = "ART-PROD-02C (project-owned authored assets)"
    ledger.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n")
    (destination / "render-manifest.json").write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    build(args.source, args.destination)
