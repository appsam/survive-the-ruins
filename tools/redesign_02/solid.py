"""Install the validated outdoor cores, plus visible substitutes for the missing interior LOD.
Only the client art may hide a substitute. The collision core stays server-owned.
"""
import copy, hashlib, json
from pathlib import Path
import xml.etree.ElementTree as ET
from collision import apply as base, one, name
HERE=Path(__file__).resolve().parent
ITEMS=json.loads((HERE/'furniture.json').read_text())
CONTACTS=json.loads((HERE/'contacts.json').read_text())
def visible():
    for i,row in enumerate(ITEMS):
        if row['overlap']:continue
        yield (row['kind'].title()+f"_{i:02}",row)
def apply(root):
    report=base(root)
    folder=one(root.find(".//Item[@class='Workspace']"),"RD02B_Solids")
    template=one(folder,'Pier_01')
    extras={}
    for key,row in visible():
        node=copy.deepcopy(template)
        p=node.find("Properties")
        node.set("referent","RBX"+hashlib.sha256(('RD02/'+key).encode()).hexdigest()[:32].upper())
        p.find("string[@name='Name']").text=key
        x,y,z=row['nearComponentXYZ']
        w,h,d=row['size']
        # Racks have a continuous set of shelves beneath the top. The cot ends at the mattress.
        top=y+h/2
        height=top-.11
        center=[x,top-height/2,z]
        size=[w-.16,height,d-.14]
        for tag,vals in [('CoordinateFrame',center),('Vector3',size)]:
            field=p.find(tag)
            assert [n.tag for n in field][:3]==list('XYZ')
            for n,value in zip(field,vals):n.text=f'{value:.6f}'
        folder.append(node)
        extras[key]=dict(xyz=center,size=size,source=row['nearSource'])
    assert len(extras)==14
    return dict(**report,extra=extras,total=report['parts']+len(extras),combinedSHA=hashlib.sha256(ET.tostring(folder)).hexdigest())

def patch(src,sub):
    contacts={}
    for mode,surfaces in CONTACTS.items():
        for key,counts in surfaces.items():
            # A vehicle and the asphalt beneath it may overlap; follow its strongest physical match.
            contacts.setdefault(key,[]).append(max(counts,key=counts.get))
    for key,row in visible():contacts[key]=[row['nearSource']]
    assert len(contacts)==49+14
    links="\n".join('        ["'+k+'"]={'+','.join(json.dumps(n) for n in sorted(v))+'},' for k,v in sorted(contacts.items()))
    s=src["WorldNative"]
    s=sub(s,'part:SetAttribute("Layer",r.layer)','part:SetAttribute("Layer",r.layer)\n        part:SetAttribute("RD02Key",r.key)')
    s=sub(s,'local function mount(s:any)',"""local representations:{[string]:{string}}={
"""+links+"""
    }
    local function coverSolids(s:any)
        if s.key~="S01" and s.key~="S02" then return end
        local cores=workspace:FindFirstChild("RD02B_Solids")
        if not cores then return end
        local keys:{[string]:boolean}={}
        for _,nativePart in s.model:GetChildren() do
            local key=nativePart:GetAttribute("RD02Key")
            if key then keys[key]=true end
        end
        for _,core in cores:GetChildren() do
            local candidates=representations[core.Name]
            if not candidates then continue end
            for _,key in candidates do
                if not keys[key] then continue end
                for _,part in core:GetChildren() do
                    if part:IsA("BasePart") then change(s,part,"Transparency",1) end
                end
                break
            end
        end
    end
    local function mount(s:any)
        coverSolids(s)""")
    src["WorldNative"]=s
    s=src["Main"]
    code=(HERE/'SolidCover.luau').read_text()
    src["Main"]=sub(s,'workspace:SetAttribute("ActiveMapName", map.Name)',code+'\nworkspace:SetAttribute("ActiveMapName", map.Name)')
