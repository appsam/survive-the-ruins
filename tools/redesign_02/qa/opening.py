"""Create only a guarded QA copy with an eight-panel ring. Never alter the deliverable."""
from pathlib import Path
import hashlib,sys,xml.etree.ElementTree as ET
source,gate,output=map(Path,sys.argv[1:4])
assert output.parent==source.parent and output.name.startswith('QA-') and not output.exists()
assert hashlib.sha256(source.read_bytes()).hexdigest()=='fd29742e1f8230b51d012af91819b00f00841972082041d2e7d072345b14d207'
base=gate.read_text()
a=base.index('        at(-63,-48)')
b=base.index('        for _,k in Building.ids(w) do',a)
trial=base[:a]+'''        supply(24)
        for _,pair in {{-17,-13},{-17,-15},{-16,-13},{-16,-15},{-18,-13},{-18,-15}} do
            wall(pair[1],pair[2])
        end
        local opposite=wall(-16,-14)
        assert(#Building.ids(w)==8)
        mark("ring")
        task.wait(1.35)
        moveUnit(-82,-54)
        observe("sealed",9)
        assert(hp()==100 and fenceHp()<200,"no hit on the sealed gate")
        local pending=tell("Build.BeginDemolish",{facilityId=opposite})
        mark("dismantle "..tostring(pending))
        assert(pending=="OK","cannot remove opposite panel")
        local due=os.clock()+5.5
        while Building.read(w,opposite) and os.clock()<due do
            local row=Enemy.read(w,id)
            local p=row.position
            local u=w.read("player","state")
            local to=Vector3.new(table.unpack(u.position))
            local v=Vector3.new(p.x,p.y,p.z)
            local near=Vector3.new(math.clamp(p.x,-72,-68),3,math.clamp(p.z,-56,-52))
            table.insert(result.samples,{"dismantle",w.context().activeTimeMs,p.x,p.y,p.z,u.hp,fenceHp(),(v-to).Magnitude,(v-near).Magnitude,row.nextAttackAt,u.position[1],u.position[3]})
            task.wait(.08)
        end
        assert(not Building.read(w,opposite) and #Building.ids(w)==7 and hp()==100,"no real opening")
        local checkpoint=fenceHp()
        result.wallAtOpening=checkpoint
        observe("opening",15)
        assert(fenceHp()==checkpoint and hp()<100,"not a clean transition")
        moveUnit(0,0,true)
'''+base[b:]
needle='gridX=gx,gridZ=gz,rotation=0'
assert trial.count(needle)==1
trial=trial.replace(needle,'gridX=gx,gridZ=gz,rotation=if gz==-14 then 90 else 0')
root=ET.parse(source)
def scripts(tree):
    return {i.findtext("Properties/string[@name='Name']"):i.find("Properties/*[@name='Source']") for i in tree.iter('Item') if i.find("Properties/*[@name='Source']") is not None}
nodes=scripts(root)
assert len(nodes)==132 and 'local store = MemoryDataStore(unixMs)' in nodes['Main'].text
before={k:p.text for k,p in nodes.items()}
nodes['Main'].text+='\nif game.GameId==0 and game.PlaceId==0 and RunService:IsStudio() then\n'+trial+'\nend\n'
with output.open('xb') as f:root.write(f,encoding='utf-8')
assert [n for n,p in scripts(ET.parse(output)).items() if before[n]!=p.text]==['Main']
print(hashlib.sha256(output.read_bytes()).hexdigest(),'only Main extended for this offline study')
