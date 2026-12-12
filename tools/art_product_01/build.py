"""Assemble an owner-only local review with the approved pilot IDs and the normal D client.
No network, cloud save or production activation. Run materialize in a fresh local Studio edit.
"""
from pathlib import Path
import argparse
import json
import subprocess
import sys
import xml.etree.ElementTree as ET

HERE = Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent))
from art_pilot_02.build import ART, nodes, patch, readsrc, sha, sources, table

NORMAL = "f67b936e2ef4a978500253460465707ad970b84b49a755e98ee1ae06c6f6de0e"
BOOK = "a3e3ff04fa8fd1eac52985b5a2f5a41395a664abae4fce02fa5b54f9555ed05b"
PILOT = ART+"Pilot02/"
ROOT = "/StarterPlayer/StarterPlayerScripts/"
SCOPE = """
-- Validate the signed-off source ledger separately from the target identity.
-- This path can only be used for offline Studio preview. Scope.open is unchanged.
local function localReview(book: any, hashes: {read [string]: string}): (any?, string?)
    local run = game:GetService("RunService")
    if not run:IsStudio() or game.GameId~=0 or game.PlaceId~=0 then return nil,"NOT_LOCAL" end
    if type(book)~="table" or book.profile~="REGISTERED_PILOT" or book.enabled~=true
        or type(book.target)~="table" or book.target.ownerType~="User" or book.target.ownerId~="11384580889"
        or book.target.universeId~="10785089729" or book.target.placeId~="134180887388155" then
        return nil,"WRONG_ORIGIN"
    end
    return validate(book,book.target,hashes)
end
return table.freeze({open=open,expected=expected,localReview=localReview})
"""
WALL = """
        -- Replace only the material group that produced this GLB. Never hide
        -- native collision or the second FrontWall material. Follow LOS fades.
        local area=workspace:FindFirstChild("Art02S01")
        if building~=area or (wall and not wall.Parent) then clearWall() end
        if area and not wall then
            local front=prepare("S01-BL04.FrontWall")
            if not front then return end
            for _,part in area:GetChildren() do
                if part:IsA("MeshPart") and part:GetAttribute("RegisteredFrontSource")
                    and (part.Position-Vector3.new(table.unpack(Layout.pivot))).Magnitude<0.05 then
                    local proposed=front:Clone()
                    proposed:PivotTo(part.CFrame)
                    proposed:SetAttribute("RegisteredPilot",true)
                    proposed.Parent=container
                    wall=proposed
                    building=area
                    original[part]=part.Transparency
                    part.Transparency=1
                    break
                end
            end
        end
    end
"""
PIVOT = """
        -- The importer scales around the mesh centre, whereas Scene pivots
        -- about the GLB origin on the floor. Preserve both offsets in studs.
        local part=assert(model:FindFirstChildWhichIsA("MeshPart",true))
        local units=model:GetScale()
        part.CFrame=CFrame.new(part.Position*units)*part.CFrame.Rotation
        model.WorldPivot=CFrame.identity
        model:ScaleTo(units*scale)"""


def link(old, book):
    scope = old[PILOT+"Scope"]
    start = scope.index("    if book.scopeApproved")
    end = scope.index("\nend",start)
    validate = ("local function validate(book: any, target: any, sourceHashes: {read [string]: string}): (any?, string?)\n"
                +scope[start:end]+"\nend\n")
    scope = scope[:start]+"    return validate(book,target,sourceHashes)"+scope[end:]
    scope = patch(scope,"local function open(",validate+"local function open(")
    scope = patch(scope,"return table.freeze({open=open, expected=expected})",SCOPE)
    runtime = patch(old[PILOT+"Runtime"],"        model:ScaleTo(scale)",PIVOT)
    runtime = runtime[:runtime.index("        local buildings=district")] + WALL + runtime[runtime.index("    local function step()"):]
    runtime = patch(runtime,"shell.Parent=container",'shell:SetAttribute("RegisteredPilot",true)\n                    shell.Parent=container')
    # Let the frozen LOCAL renderer handle unsupported or unavailable mesh IDs.
    mesh = old[ART+"MeshLibrary"]
    mesh = mesh[:mesh.index("        -- No network wait")]+"    end\n"+mesh[mesh.index("    local cacheKey = if lod"):]
    outfit = patch(old[ROOT+"HeroWorkwear"],"if not hum or themed then",
                   'if not hum or themed or (hum.RigType==Enum.HumanoidRigType.R15 and require(script.Parent.Client.art.Pilot02.Entry).enabled) then')
    env = patch(old[ROOT+"Art02Environment"],'part:SetAttribute("Layer",r.layer)',
                '''if r.owner=="S01-BL04" and r.layer=="FrontWall" and r.mat=="HERO • Market Street" then
    part:SetAttribute("RegisteredFrontSource",true)
   end
   part:SetAttribute("Layer",r.layer)''')
    return {PILOT+"Entry":(HERE/"LocalEntry.luau").read_text(), PILOT+"Registry":"return table.freeze("+table(book)+")\n",
            PILOT+"Scope":scope,PILOT+"Runtime":runtime,ART+"MeshLibrary":mesh,
            ROOT+"Art02Environment":env,ROOT+"HeroWorkwear":outfit}


def build(root, out):
    if not __debug__: raise RuntimeError("assertions required")
    source = root/"build/ui/S01-PILOT02-DISABLED.rbxlx"
    book = (root/"evidence/dev-scope.json").read_bytes()
    assert sha(source.read_bytes()) == NORMAL and sha(book) == BOOK
    xml = ET.parse(source)
    index = dict(nodes(xml))
    before = sources(xml)
    updates = link(before,json.loads(book))
    assert all(k.startswith(ROOT) for k in updates)
    assert "/ReplicatedStorage/PilotTemplates" not in index
    for name,text in updates.items():
        readsrc(index[name]).text=text
    script = patch((HERE/"materialize.luau").read_text(),"-- INSERT_TEMPLATE_FILTER",
                   (HERE.parent/"art_pilot_04/Templates.luau").read_text())
    out.mkdir(exist_ok=False,parents=True)
    (out/"materialize.luau").write_text(script)
    for name,text in updates.items():
        (out/(name.split("/")[-1]+".luau")).write_text(text)
    subprocess.run(["luau-compile","--null",*sorted(out.glob("*.luau"))],check=True)
    dest=out/"STR-PRODUCT-01-LOCAL.rbxlx"
    xml.write(dest,encoding="utf-8")
    after=sources(ET.parse(dest))
    assert after=={**before,**updates}
    report={"baseline":NORMAL,"registry":BOOK,"draft":sha(dest.read_bytes()),"updates":sorted(updates),
            "scripts":{k:sha(v.encode()) for k,v in after.items()},"changedServerOrShared":0}
    (out/"assembly.json").write_text(json.dumps(report,indent=2))
    print(dest,len(before),len(updates),report['draft'])


if __name__ == "__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pilot",type=Path)
    parser.add_argument("out",type=Path)
    args=parser.parse_args()
    build(args.pilot,args.out)
