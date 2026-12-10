"""Check the client presentation contracts and public catalog against the approved map data."""
import json
import re
import shutil
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[3]
CLIENT = ROOT / "src/client"
TEST = Path(__file__).with_name("ui_spec.luau")


def main():
    words = (CLIENT / "interface/English.luau").read_text()
    names = (CLIENT / "interface/ItemNames.luau").read_text()
    catalog = json.loads((ROOT / "docs/spec/data/content.json").read_text())["definitions"]
    declared_names = set(re.findall(r'\["([^"]+)"\] = \{ id = "([^"]+)"', names))
    assert declared_names == {(r["nameKo"], r["id"]) for r in catalog}, "content catalog drift"
    keys = set(re.findall(r'\["([^"]+)"\]', words + names))
    bootstrap = (CLIENT / "Bootstrap.client.luau").read_text()
    labels = set(re.findall(r'"([^"\n]*[가-힣][^"\n]*)"', bootstrap)) - {"한국어"}
    assert not labels - keys, sorted(labels - keys)
    milestones = json.loads((ROOT / "docs/spec/data/achievements.json").read_text())["achievements"]
    public = (CLIENT / "interface/Journal.luau").read_text()
    actual = re.findall(r'id = "([^"]+)", metric = "([^"]+)", threshold = (\d+)(?:, targetId = "([^"]+)")?', public)
    expected = [(r["id"], r["metric"], str(r["threshold"]), r.get("targetId", "")) for r in milestones]
    assert actual == expected, "milestone catalog drift"
    with TemporaryDirectory() as folder:
        mirror = Path(folder)
        interface = mirror / "StarterPlayer/StarterPlayerScripts/Client/interface"
        shutil.copytree(CLIENT / "interface", interface)
        definitions = mirror / "ReplicatedStorage/Shared/definitions"
        definitions.mkdir(parents=True)
        shutil.copyfile(ROOT / "src/shared/definitions/ContentDisplay.luau", definitions / "ContentDisplay.luau")
        shutil.copyfile(TEST, mirror / TEST.name)
        files = [str(p.relative_to(mirror)) for p in mirror.rglob("*.luau")]
        subprocess.run(["luau-compile", str(CLIENT / "Bootstrap.client.luau")], check=True, stdout=subprocess.DEVNULL)
        subprocess.run(["luau-analyze", *files], cwd=mirror, check=True)
        subprocess.run(["luau", TEST.name], cwd=mirror, check=True)
    print(f"[D05 UI] {len(labels)} visible Korean strings covered; 30 definitions match the approved data")


if __name__ == "__main__":
    main()
