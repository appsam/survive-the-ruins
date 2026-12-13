"""Prepared supplies in a separate, unpublished Studio file. Never a free-progression run."""
from pathlib import Path
import sys,subprocess
from xml.etree import ElementTree as ET
from build import src,name
if not __debug__: raise RuntimeError("Assertions required")
source,target=map(Path,sys.argv[1:])
assert target.name.endswith("-FIXTURE.rbxlx") and not target.exists()
worker=target.with_suffix('.worker-FIXTURE.rbxlx')
subprocess.run([sys.executable,'-B','tools/art_product_01/worker.py',source,worker],check=True)
subprocess.run([sys.executable,'-B','tests/integration/content06/build_progression.py',worker,target],check=True)
tree=ET.parse(target)
main,=[src(i) for i in tree.iter('Item') if name(i)=='Main' and i.get('class')=='Script']
def change(k,v):
    assert main.text.count(k)==1
    main.text=main.text.replace(k,k+v)
change('local w=e.controller.world();local seq=80','''
        if #Building.ids(w)>0 then log("retained","skip seed");return end''')
change('log("configured","HARVEST","MAT-01")','''
        task.spawn(function()
            for _,k in {"TOOL-07","MELEE-08","RANGED-03"} do
                grant(k,1)
                local status=cmd("Inventory.SetQuickslot",{index=1,itemId=assert(item(k))})
                local selected=cmd("Inventory.SelectQuickslot",{index=1})
                log("equipment",k,status,selected)
                task.wait(5)
            end
        end)''')
change('log("resumed",r.activity,"E",energy,"battery",powerService.readBattery(w,battery.id)/powerService.unitsPerE)','''
                grant("MAT-03",36);grant("MEC-01",4);grant("ELE-02",2);grant("ELE-03",1)
                at(station.x-2,station.z)
                log("next-job",cmd("Craft.Start",{stationId=station.id,recipeId="RECIPE-BOT-01"}))''')
tree.write(target,encoding='utf-8')
