"""Generate the opt-in LOCAL candidate for the pinned ART04 geometry and environment script."""
import argparse, hashlib, json
from pathlib import Path
from packets import lods

def generate(source, packet):
    if hashlib.sha256(source.read_bytes()).hexdigest()!='562d0bc4bd5aa1351126a338813af85f6072221cc946996dce5df93138e6c34c':
        raise ValueError('Unexpected Art02Environment revision')
    if hashlib.sha256(packet.read_bytes()).hexdigest()!='91dbad3fa9170196b1e5beb7e9a7301cdb24a2e5ebeb8ac0064147748eacbaf8':
        raise ValueError('Unexpected geometry input')
    modes={}
    for mode, rows, _ in lods(packet):
        keys=[(r['owner'],r['layer'],r['mat'],tuple(r['center']),r['geometrySHA256']) for r in rows]
        if len(set(keys))!=len(keys):raise ValueError('Ambiguous reusable group')
        modes[mode]=keys
    common=sorted(set(modes['Optimized']) & set(modes['Distant']))
    indices={m:{i:common.index(k)+1 for i,k in enumerate(keys,1) if k in common} for m,keys in modes.items()}
    tables=',\n'.join(m+'={'+','.join('[%d]=%d'%pair for pair in by_row.items())+'}' for m,by_row in indices.items())
    text=source.read_text()
    def patch(old,new):
        nonlocal text
        if text.count(old)!=1:raise ValueError('Assembly anchor changed')
        text=text.replace(old,new)
    patch('local function build(mode)', 'local sharedRows={\n'+tables+'\n}\nlocal function build(mode)')
    patch('local total=0','''local total=0
 local reusable,keep={},{}
 if active then
  for _,part in active:GetChildren() do
   local key=part:GetAttribute("PilotRow")
   if key then reusable[key]=part end
  end
 end''')
    patch('local mesh=assert', '''local key=sharedRows[mode][index]
   if key and reusable[key] then
    table.insert(keep,reusable[key]);total+=r.nf
    continue
   end
   local mesh=assert''')
    patch('part.Anchored=true','part.Parent=model\n   if key then part:SetAttribute("PilotRow",key) end\n   part.Anchored=true')
    patch('return model\nend','return model,keep\nend')
    patch('local buildings=map:WaitForChild("Buildings");local nodes=map:WaitForChild("ResourceNodes")',
          'local buildings=assert(map:FindFirstChild("Buildings"));local nodes=assert(map:FindFirstChild("ResourceNodes"))')
    patch('local nextModel=if mode~="Original" then build(mode) else nil\n  restore()\n  if nextModel then show(nextModel) end',
          '''if mode=="Original" then
   restore()
  else
   local nextModel,keep=build(mode)
   local old,oldSignals,oldValues=active,connections,originals
   local opacity={}
   connections={};originals={}
   local shown,reason=pcall(function()
    for _,part in keep do
     opacity[part]=part.LocalTransparencyModifier;part.Parent=nextModel
    end
    show(nextModel)
   end)
   if not shown then
    for _,signal in connections do signal:Disconnect() end
    for part,value in originals do if part.Parent then part.Transparency=value end end
    for part,value in opacity do part.Parent=old;part.LocalTransparencyModifier=value end
    nextModel:Destroy()
    active=old;connections=oldSignals;originals=oldValues
    error(reason)
   end
   for _,signal in oldSignals do signal:Disconnect() end
   for part,value in oldValues do
    if originals[part]~=nil then originals[part]=value
    elseif part.Parent then part.Transparency=value end
   end
   if old then old:Destroy() end
  end''')
    return text,{'near':len(modes['Optimized']),'far':len(modes['Distant']),'shared':len(common),'maxUnique':len(set.union(*[set(v)for v in modes.values()])),'identity':'world center, owner, layer, material and SHA-256 of vertex/normal/UV/index bytes'}
if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--kit',type=Path,required=True);p.add_argument('--out',type=Path,required=True);a=p.parse_args()
    text,stats=generate(next((a.kit/'normal/scripts').rglob('Art02Environment.client.luau')),a.kit/'normal/models/Art02Environment.rbxmx')
    a.out.write_text(text);print(json.dumps(stats))
