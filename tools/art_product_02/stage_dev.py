"""Create an inert, offline DEV review file. No network, credentials, or release switch."""
from pathlib import Path
import sys
from xml.etree import ElementTree as ET
import json
import subprocess

from assemble import src, name, children, digest

HERE=Path(__file__).resolve().parent
NORMAL="3df69bbb8237f33352428956f2d074226f7fd4fb314f3d9e974171639e90851a"
OWNER=11384580889
UNIVERSE=10785089729
PLACE=134180887388155

def stage(normal,dest):
    if not __debug__ or dest.exists() or not dest.name.endswith("-DEV-HOLD.rbxlx"):
        raise ValueError("Fresh HOLD file and validation required")
    assert digest(normal.read_bytes())==NORMAL
    tree=ET.parse(normal)
    main,=[i for i in tree.iter("Item") if name(i)=="Main" and i.get('class')=='Script']
    pilot,=[i for i in tree.iter("Item") if name(i)=="Pilot02"]
    entry=children(pilot)["Entry"]
    assert 'LOCAL_OWNER_NATIVE' in src(entry).text
    src(entry).text=(HERE.parent/"art_pilot_02/runtime/Entry.luau").read_text()
    block='if not Environment.localStudio(RunService:IsStudio(), RunService:IsRunMode(), game.GameId, game.PlaceId) then'
    text=src(main).text
    assert text.count(block)==1 and "local store = MemoryDataStore(unixMs)" in text
    assert all(s not in text for s in ["ProgressionRead","WorkerChain","HttpService:PostAsync","GetDataStore("])
    text=text.replace(block, f"""-- Approval is pending. Never activate by setting a Place attribute.
local approvedForPrivateReview = false
if not approvedForPrivateReview or game.GameId ~= {UNIVERSE} or game.PlaceId ~= {PLACE}
    or game.CreatorType ~= Enum.CreatorType.User or game.CreatorId ~= {OWNER} then""")
    marker="local function start(player: Player)"
    assert text.count(marker)==1
    src(main).text=text.replace(marker,marker+f"\n\tif player.UserId ~= {OWNER} then return end")
    # A HOLD staging copy has no runnable script. Only explicitly reviewed sources
    # may be re-enabled by a subsequent, separately approved release build.
    enabled=[]
    for obj in tree.iter("Item"):
        if obj.get('class') not in ('Script','LocalScript'):
            continue
        props=obj.find("Properties")
        tag=props.find('bool[@name="Disabled"]')
        if tag is None:
            tag=ET.SubElement(props,'bool',name="Disabled")
        if tag.text!="true":
            enabled.append([obj.attrib['referent'],name(obj)])
        tag.text="true"
        en=props.find('bool[@name="Enabled"]')
        if en is not None:
            en.text="false"
    assert enabled and len(children(pilot))>5
    for s in (main,entry):
        from tempfile import NamedTemporaryFile
        with NamedTemporaryFile(suffix=".luau") as f:
            f.write(src(s).text.encode())
            f.flush()
            subprocess.run(["luau-compile",f.name],stdout=subprocess.DEVNULL,check=True)
    tree.write(dest,encoding="utf-8")
    result=dict(target=dict(user=OWNER,universe=UNIVERSE,place=PLACE,preserveVersion=4),input=NORMAL,
                staged=digest(dest.read_bytes()),scriptsDisabled=True,formerlyEnabled=enabled,
                published=False,cloudSave=False,assetUpload=False,releaseApproved=False,
                constraints=["check private access again","native-only review of every dependency",
                             "replace LOCAL adapters after approval","review platform limits and rollback"])
    dest.with_suffix(".json").write_text(json.dumps(result,indent=2))
    print("HOLD",result["staged"],len(enabled))
if __name__=="__main__":
    stage(*map(Path,sys.argv[1:]))
