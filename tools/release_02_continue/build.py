"""Apply the v6 display fixes to a separate, unpublished, memory-only place."""
import argparse
import hashlib
import json
import subprocess
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

import ui_fix
import death_patch
import integration
import objects

HERE = Path(__file__).resolve().parent
BASE = '02bcf1e41916f08fd0745248ada9ec189223f8f65242f86a67fc16c85f047a20'
CHANGES = {'Bootstrap','Atlas','DetailRenderer','WorldNative','Runtime','Scene','MotionPose'}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def scripts(root):
    nodes = {}
    for item in root.iter('Item'):
        src = item.find("Properties/*[@name='Source']")
        if src is None:
            continue
        key = item.findtext("Properties/*[@name='Name']")
        if key in nodes or item.findtext("Properties/bool[@name='Disabled']") == 'true':
            raise ValueError(key)
        nodes[key] = src
    if len(nodes) != 118:
        raise ValueError('unexpected script count')
    return nodes


def runtime(text):
    start = text.index('--!strict\n-- Shared district material')
    text = text[:start] + (HERE/'wall.luau').read_text() + '\n' + text[text.index('local function makeVisual'):]
    once = ui_fix.once
    text = once(text, '    if not binding then', '''    local material=wallMaterials[key]
    if material then return checkedWall(template,expected,key,material) end
    if binding and binding.district then return nil end
    if not binding then''')
    text = text[:text.index('        if binding.district then')] + text[text.index('        local ref=game:GetService("ReplicatedStorage").PilotTemplates'):]
    text = once(text,' or (info[id] and info[id].district and loadingWall)','')
    text = once(text,';releaseMaterial()', '')
    text = once(text, '    local function slot(tile:', '''    -- Limit diagnostics to the first binding per approved item and image role.
    local painted: {[string]: boolean} = {}
    local function note(role:string,id:string,uri:string)
        if not painted[role..id] then
            painted[role..id]=true
            print("[R02] image",role,id,uri)
        end
    end
    local function slot(tile:''')
    text = once(text,'tile:SetAttribute("RegisteredSlot",uri)','tile:SetAttribute("RegisteredSlot",uri)\n            note("slot",id,uri)')
    text = once(text,'                paint(uri)\n','                paint(uri)\n                note("detail",id,uri)\n')
    if 'EditableImage' in text or 'loadingWall' in text:
        raise ValueError("wall edit API dependency")
    return text


def world(text):
    patch = (HERE/'Bridge03.patch').read_bytes()
    if sha(patch) != 'b89576442e9ce0a936c69d6cab622fb2bf9e64694d65008a0e2da2f077e5d097':
        raise ValueError('bridge patch')
    body = patch.decode().splitlines(keepends=True)[3:]
    def block(sign):
        return ''.join(line[1:] for line in body if line[0] in (' ',sign))
    text = ui_fix.once(text,block('-'),block('+'))
    if sha(text.encode()) != '01cc9677f0694cff881df11cda92148fd232169e787ce31f35d76ebe6d40f606':
        raise ValueError('bridge output')
    text = ui_fix.once(text,'    local function measure()', '''    local lastTiles=""
    local function measure()''')
    return ui_fix.once(text, '        local prep=if pending then pending.n else 0', '''        if not pending then
            local tiles: {string}={}
            for name,s in resident do
                table.insert(tiles,name.."/"..s.mode)
            end
            table.sort(tiles)
            local signature=table.concat(tiles,",")..(if bridge then "+bridge" else "-bridge")
            if signature~=lastTiles then
                lastTiles=signature
                print("[R02] tiles",game.PlaceVersion,signature,visible,pbr,color,solid)
            end
        end
        local prep=if pending then pending.n else 0''')


def build(base, destination):
    if destination.exists() or destination.with_suffix('.json').exists():
        raise FileExistsError(destination)
    if sha(base.read_bytes()) != BASE:
        raise ValueError("not approved v6")
    doc = ET.parse(base)
    nodes = scripts(doc)
    original = {name:s.text for name,s in nodes.items()}
    after = death_patch.apply(ui_fix.apply(original))
    if sha(after["Bootstrap"].encode()) != '8361911772c5b05808a2deaffe6e781656ad6dcd35aa38693a73642c814bfc52':
        raise ValueError("unexpected recovery overlay")
    after['Runtime'] = runtime(original['Runtime'])
    after['WorldNative'] = world(original['WorldNative'])
    after = integration.apply(after)
    containers = objects.apply(doc.getroot())
    if {k for k,v in after.items() if original[k]!=v} != CHANGES:
        raise ValueError("scope")
    with tempfile.TemporaryDirectory() as tmp:
        for name,source in after.items():
            (Path(tmp)/(name+'.luau')).write_text(source)
            nodes[name].text=source
        subprocess.run(['luau-compile','--null',*sorted(x.name for x in Path(tmp).glob('*.luau'))],cwd=tmp,check=True)
    destination.parent.mkdir(exist_ok=True,parents=True)
    with destination.open('xb') as stream:
        doc.write(stream,encoding='utf-8')
    actual = {k:s.text for k,s in scripts(ET.parse(destination)).items()}
    if actual != after:
        raise ValueError("round trip")
    record = dict(source=BASE,output=sha(destination.read_bytes()),changed=sorted(CHANGES),containers=containers,
                  before={n:sha(original[n].encode()) for n in sorted(CHANGES)},
                  scripts={k:sha(v.encode()) for k,v in sorted(after.items())})
    destination.with_suffix('.json').write_text(json.dumps(record,indent=2)+'\n')
    print(record['output'],record['changed'])


if __name__ == '__main__':
    p = argparse.ArgumentParser()
    p.add_argument('base',type=Path)
    p.add_argument('destination',type=Path)
    args=p.parse_args()
    build(args.base,args.destination)
