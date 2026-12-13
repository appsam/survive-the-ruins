"""Generate a non-published owner-only executable candidate. Memory store only."""
from pathlib import Path
import sys, json, subprocess, tempfile
from xml.etree import ElementTree as ET
from build import HERE, children, name, src, digest, value

OWNER=11384580889
UNIVERSE=10785089729
PLACE=134180887388155
TARGET=f'''game.GameId=={UNIVERSE} and game.PlaceId=={PLACE}
    and game.CreatorType==Enum.CreatorType.User and game.CreatorId=={OWNER}'''
SOLO="game:GetService('RunService'):IsStudio() and game.GameId==0 and game.PlaceId==0 and not game:GetService('RunService'):IsRunMode()"

def replace(o,a,b):
    s=src(o)
    assert s.text.count(a)==1,(name(o),a)
    s.text=s.text.replace(a,b)

def stage(normal,output):
    if not __debug__ or output.exists() or not output.name.endswith('-DEV-MEMORY.rbxlx'):
        raise ValueError('New candidate path required')
    assert digest(normal.read_bytes())==json.loads(normal.with_suffix('.json').read_bytes())['output']
    tree=ET.parse(normal)
    m={name(o):o for o in tree.iter('Item')}
    main=m['Main']
    active=[o for o in tree.iter('Item') if o.get('class') in ('LocalScript','Script')]
    assert len(active)==11
    for o in active:
        assert o.findtext('Properties/*[@name="Disabled"]')!='true'
    assert all(b not in src(main).text for b in ['ProgressionRead','GetDataStore(','PostAsync(', 'WorkerChain'])
    assert 'local store = MemoryDataStore(unixMs)' in src(main).text
    replace(main,'Players.CharacterAutoLoads = false\nif not Environment.localStudio(RunService:IsStudio(), RunService:IsRunMode(), game.GameId, game.PlaceId) then\n\treturn\nend',
        f'''local ownerReview = {SOLO}
if not ownerReview and not ({TARGET}) then return end
Players.CharacterAutoLoads=false''')
    marker='local function start(player: Player)'
    replace(main,marker,marker+f'''
    if player.UserId~={OWNER} then
        player:Kick("Private development session")
        return
    end''')
    replace(main,'local prototypeMode = script:GetAttribute("MapProfile") == "PROTO10"','local prototypeMode = false')
    src(main).text=src(main).text.replace('[CORE06][LOCAL_FAKE]', '[A03][MEMORY]').replace('[CONTENT06][LOCAL]', '[A03][MEMORY]')
    # Preserve the strict source + ID + moderation + privacy check from the native pilot.
    entry=children(m['Pilot02'])['Entry']
    replace(entry,'if not run:IsStudio() or not run:IsClient() or game.GameId~=0 or game.PlaceId~=0 then',
        f'local offline = {SOLO}\nif not run:IsClient() or (not offline and not ({TARGET})) then')
    replace(entry,'local context,problem = rules.localReview(book,require("./SourceHashes"))',
        '''local hashes = require("./SourceHashes")
local function resolve()
    if offline then return rules.localReview(book,hashes) end
    return rules.open(book,{creatorType=game.CreatorType.Name,creatorId=game.CreatorId,
        gameId=game.GameId,placeId=game.PlaceId},hashes)
end
local context,problem=resolve()''')
    replace(entry,'script:SetAttribute("Status","LOCAL_OWNER_NATIVE")',
                  'script:SetAttribute("Status",if offline then "SOLO_MEMORY_NATIVE" else "DEV_MEMORY_NATIVE")')
    replace(m['Bootstrap'],'if not RunService:IsStudio() or game.GameId ~= 0 or game.PlaceId ~= 0 then',
            f'if not (({TARGET}) or ({SOLO})) or Players.LocalPlayer.UserId~={OWNER} then')
    # Bind only the exact registered wall. Every other building keeps the authoritative native proxy.
    district=m['Art02Environment']
    district.remove(children(district)['Art02Geometry'])
    src(district).text='''local player=game:GetService("Players").LocalPlayer
local art=player:WaitForChild("PlayerScripts"):WaitForChild("Client"):WaitForChild("art")
local layout=require(art.Pilot02.Layout)
local model=Instance.new("Model")
model.Name="Art02S01"
local anchor=Instance.new("Part")
anchor.Anchored=true
anchor.CanQuery=false
anchor.CanCollide=false
anchor.CanTouch=false
anchor.Transparency=1
anchor.CFrame=CFrame.new(table.unpack(layout.pivot))
anchor:SetAttribute("RegisteredFrontSource",true)
anchor.Parent=model
model.Parent=workspace
script.Destroying:Once(function() model:Destroy() end)
'''
    wear=m['HeroWorkwear']
    for obj in wear.findall('Item'): wear.remove(obj)
    src(wear).text='-- R15 is owned by Pilot02.Runtime and falls back to the original character.\nreturn'
    # Never start a local mesh decoder in this candidate, even in Play Solo.
    mesh=m['MeshLibrary']
    replace(mesh,'local budget = 24','local budget = 0')
    replace(mesh,'local canBuild = not e and (unavailable[cacheKey] or 0) <= now and (count < budget or evictIdle())',
            'local canBuild = false -- registered clone or Catalog fallback only')
    for obj in children(m['HeroSurface04'])['Models'].findall('Item'):
        for data in obj.findall('Item'): obj.remove(data)
    for data in children(m['HeroSurface04'])['Maps'].findall('Item'):
        children(m['HeroSurface04'])['Maps'].remove(data)
    for field in [*m['MeshPackets'].findall('Item'),*m['ProductMeshes'].iter('Item')]:
        if field.get('class')!='StringValue' or not value(field).startswith('{'): continue
        payload=json.loads(value(field))
        if 'geometry' in payload:
            payload['geometry']=''
            field.find('Properties/*[@name="Value"]').text=json.dumps(payload,separators=(',',':'))
    for o in active:
        if o not in [main,m['Bootstrap']]:
            src(o).text=f'''if not (({TARGET}) or ({SOLO})) or game:GetService("Players").LocalPlayer.UserId~={OWNER} then return end
'''+src(o).text
    scripts={}
    for o in tree.iter('Item'):
        if src(o) is None: continue
        data=src(o).text.encode()
        scripts[o.get('referent')]=[name(o),digest(data)]
        with tempfile.NamedTemporaryFile(suffix='.luau') as f:
            f.write(data);f.flush()
            subprocess.run(['luau-compile',f.name],check=True,stdout=subprocess.DEVNULL)
    assert len(scripts)==112
    tree.write(output,encoding='utf-8')
    report=dict(source=digest(normal.read_bytes()),sha=digest(output.read_bytes()),bytes=output.stat().st_size,
                user=OWNER,universe=UNIVERSE,place=PLACE,active=[name(v) for v in active],
                scripts=scripts,storage="memory only, no live data",published=False,purchases=False,
                authorizedForPublish=False,public=False)
    output.with_suffix('.json').write_text(json.dumps(report,indent=2))
    print(report['sha'],report['bytes'])
if __name__=='__main__':
    stage(*map(Path,sys.argv[1:]))
