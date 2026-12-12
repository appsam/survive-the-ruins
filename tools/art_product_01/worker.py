"""Separate, seeded server scenario. No change to the normal game or approved rules."""
import argparse
from pathlib import Path
import sys
from xml.etree import ElementTree as ET

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from art_pilot_02.build import patch, readsrc, nodes

parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument("normal",type=Path)
parser.add_argument("dest",type=Path)
args=parser.parse_args()
if not __debug__ or args.dest.exists() or "FIXTURE" not in args.dest.name:
    parser.error("Use a fresh FIXTURE file")
tree=ET.parse(args.normal)
index=dict(nodes(tree))
assert "/ReplicatedStorage/PilotTemplates" in index
main,=[readsrc(item) for k,item in index.items() if k.endswith("/Main") and item.get("class")=="Script"]
assert "Environment.localStudio" in main.text and "MemoryDataStore(unixMs)" in main.text
worker=Path("tests/integration/content06/worker_chain.luau").read_text()
worker=patch(worker,'"FAC-05","FAC-18","FAC-20"','"FAC-05","FAC-17","FAC-20"')
worker=patch(worker,'put("FAC-18",-40,-16);', '''local generator=put("FAC-17",-40,-16)
        grant("FUEL-01",1)
        at(generator.x-2,generator.z)
        assert(cmd("Facility.TransferFuel",{facilityId=generator.id,direction="DEPOSIT",quantity=1})=="OK")
        log("FAC-17","fuel",1)
        ''')
main.text+="\n"+worker
tree.write(args.dest,encoding="utf-8")
