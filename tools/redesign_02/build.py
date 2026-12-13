"""Build a new, local-only Studio candidate from the immutable Route 08 place."""
from pathlib import Path
import hashlib, sys, json, subprocess, tempfile, re
import xml.etree.ElementTree as ET
import pursuit, ground, ux

HERE=Path(__file__).resolve().parent
BASE='c5a30a7f6f8e74b5cdcc4ec607c90c23ec497adff736387c1c6375d940dc2076'
def sha(x):return hashlib.sha256(x).hexdigest()
def sources(root):
    out={}
    for node in root.iter("Item"):
        source=node.find("Properties/*[@name='Source']")
        if source is None:continue
        key=node.findtext("Properties/string[@name='Name']")
        if key in out:raise ValueError(key)
        out[key]=(node,source)
    return out
def add(root,anchor,key,source):
    node=sources(root)[anchor][0]
    parent=next(el for el in root.iter() if node in el)
    item=ET.SubElement(parent,'Item',{'class':'ModuleScript','referent':'RBX'+sha(('rd02/'+key).encode())[:32].upper()})
    props=ET.SubElement(item,'Properties')
    ET.SubElement(props,'string',name='Name').text=key
    ET.SubElement(props,'ProtectedString',name='Source').text=source
def change(s,a,b):
    if s.count(a)!=1:raise ValueError(('expected one anchor',a[:112],s.count(a)))
    return s.replace(a,b)
def run(place,out):
    if sha(place.read_bytes())!=BASE or out.exists() or out.with_suffix('.json').exists():
        raise ValueError("Use frozen input and fresh destination")
    root=ET.parse(place).getroot()
    nodes=sources(root)
    src={k:s.text for k,(_,s) in nodes.items()}
    assert len(src)==125
    old=src.copy()
    pursuit.apply(src,change)
    # Keep the world revision and the independent draft reads distinct.
    vw=src["VerticalWorld"]
    i=vw.index('\t\tstations = function(read)')
    j=vw.index('\n\t\tbarrier = function(_, id)',i)
    assert vw[i:j].count('definitions[source.definitionId].connectionRangeStuds')==1
    vw=vw[:i]+'\t\tstations = stationList(world),'+vw[j:]
    helper=Path(__file__).with_name('stations.luau').read_text().split('\n',1)[1]
    src["VerticalWorld"]=change(vw,'function VerticalWorld.new(',helper+'\nfunction VerticalWorld.new(')
    import charging
    charging.apply(src,change)
    ground.apply(src,change)
    # The server stores the occupied cells in world axes. Scene fits each model
    # to the marker's local axes, so restore them before applying the saved turn.
    main=change(src['Main'],'size: Vector3, color: Color3, collides: boolean): Part',
                'size: Vector3, color: Color3, collides: boolean, turn: number?): Part')
    main=change(main,'part.Size, part.Position = size, vector(at)', '''if turn and turn ~= 0 then
                local quarter = turn == 90 or turn == 270
                part.Size = if quarter then Vector3.new(size.Z, size.Y, size.X) else size
                local right = if turn == 90 then -Vector3.zAxis elseif turn == 180 then -Vector3.xAxis else Vector3.zAxis
                part.CFrame = CFrame.fromMatrix(vector(at), right, Vector3.yAxis)
            else
                part.Size, part.Position = size, vector(at)
            end''')
    src['Main']=change(main,'Color3.fromRGB(108, 118, 100), true)',
                       'Color3.fromRGB(108, 118, 100), true, f.rotation)')
    ux.apply(src,change)
    import solid as blockers
    blockers.patch(src,change)
    assert 'if not ownerReview then return end' in src['Main']
    assert 'local store = MemoryDataStore(unixMs)' in src['Main']
    for name in ['RuntimeData','MonetizationService','MemoryDataStore','InventoryService','CraftingService','CombatService','Registry','Protocol','CommandSchema']:
        assert src[name]==old[name]
    for key,code in src.items():
        if key in old:nodes[key][1].text=code
        else:add(root,'Bootstrap',key,code)
    collision=blockers.apply(root)
    refs=[i.get("referent") for i in root.iter("Item")]
    assert len(refs)==len(set(refs))
    with tempfile.TemporaryDirectory() as t:
        tmp=Path(t)
        for k,s in src.items():(tmp/(k+'.luau')).write_text(s)
        subprocess.run(['luau-compile','--null',*sorted(p.name for p in tmp.glob('*.luau'))],cwd=tmp,check=True)
    out.parent.mkdir(parents=True,exist_ok=True)
    with out.open("xb") as f:ET.ElementTree(root).write(f,encoding="utf-8")
    assert {k:n.text for k,(_,n) in sources(ET.parse(out).getroot()).items()}==src
    report=dict(base=BASE,sha256=sha(out.read_bytes()),scripts={k:sha(v.encode()) for k,v in sorted(src.items())},
        changes=sorted(k for k,s in src.items() if old.get(k)!=s),collision=collision)
    out.with_suffix('.json').write_text(json.dumps(report,indent=2,ensure_ascii=False))
    print(report["sha256"],len(src),report["changes"])
if __name__=="__main__":run(*map(Path,sys.argv[1:]))
