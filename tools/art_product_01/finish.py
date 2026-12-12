"""Finalize a separate local-only build after Studio materializes approved templates."""
import argparse
import json
from pathlib import Path
from xml.etree import ElementTree as ET

from build import BOOK, PILOT, HERE, nodes, readsrc, sha, sources

SERVICE = "/ServerScriptService/Server/services/RobotService"
BASE_ROBOT = "9cc2a23778b7e19ba35256e6939917777a96da00f83b149cca399c34cca53474"
EXPECTED = "efbced1ca4c93f6ac46e2a8911b6d2547898bb03980e4ab9e6e4e7ff54abadd0"


def finalize(root, out):
    if not __debug__:
        raise RuntimeError("assertions required")
    base = root/"STR-PRODUCT-01-LOCAL.rbxlx"
    assembly = json.loads((root/"assembly.json").read_text())
    assert assembly["registry"] == BOOK and assembly["scripts"][SERVICE] == BASE_ROBOT
    xml = ET.parse(base)
    index = dict(nodes(xml))
    before = {k:sha(v.encode()) for k,v in sources(xml).items()}
    assert before == assembly["scripts"]
    templates=index["/ReplicatedStorage/PilotTemplates"]
    parts=templates.findall(".//Item[@class='MeshPart']")
    assert len(parts)==18 and len(templates.findall(".//Item[@class='Bone']"))==6
    assert {i.get("class") for i in templates.iter("Item")} == {"Folder","Model","Bone","MeshPart","SurfaceAppearance"}
    registered=readsrc(index[PILOT+"Registry"]).text
    maps=0
    ids=set()
    for part in parts:
        for k in ("CanTouch","CanQuery","CanCollide"):
            assert part.findtext("Properties/bool[@name='"+k+"']")=="false"
        mesh=part.findtext("Properties/Content[@name='MeshContent']/uri")
        assert mesh.startswith("rbxassetid://") and mesh.split("//")[1] in registered
        ids.add(mesh)
        surface,=part.findall("Item[@class='SurfaceAppearance']")
        for channel in ("ColorMap","NormalMap","RoughnessMap","MetalnessMap","EmissiveMask"):
            uri=surface.findtext("Properties/Content[@name='"+channel+"Content']/uri")
            if uri:
                assert uri.startswith("rbxassetid://") and uri.split("//")[1] in registered
                maps+=1
                ids.add(uri)
    assert len(ids)==28 and maps==89
    service=(HERE.parents[1]/"src/server/services/RobotService.luau").read_bytes()
    assert sha(service)==EXPECTED
    # Preserve Studio's serialized properties, including binary payloads and shared strings.
    blob=base.read_bytes()
    old=readsrc(index[SERVICE]).text.encode()
    assert blob.count(old)==1 and b"]]>" not in service
    out.mkdir(parents=True,exist_ok=False)
    dest=out/base.name
    dest.write_bytes(blob.replace(old, service))
    after={k:sha(v.encode()) for k,v in sources(ET.parse(dest)).items()}
    assert after==dict(before,**{SERVICE:EXPECTED})
    record=dict(scripts=after,base=sha(blob),saved=sha(dest.read_bytes()),service=SERVICE,
                meshParts=18,bones=6,channels=maps,distinctMeshAndMaterialIds=len(ids))
    (out/"final.json").write_text(json.dumps(record,indent=2))
    print(dest.name,record["saved"],len(after),"scripts")


if __name__ == "__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("materialized",type=Path)
    p.add_argument("out",type=Path)
    a=p.parse_args()
    finalize(a.materialized,a.out)
