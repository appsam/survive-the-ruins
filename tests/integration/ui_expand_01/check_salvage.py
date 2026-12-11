"""Run the product salvage UI against the original headless Roblox object and event doubles.
No simulated server success or Studio claims. Run from the repository root.
"""
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess
import sys

root = Path(sys.argv[1]) if len(sys.argv)>1 else Path.cwd()
source = (Path(sys.argv[2]) if len(sys.argv)>2 else root/"src/client/Bootstrap.client.luau").read_text()
bench = (root/"tests/integration/ui_design_05/check_bench.py").read_text()
stub = bench.split("source = [r'''",1)[1].split("local EquipmentSheetModel=(function()",1)[0]
model = (root/"src/client/interface/EquipmentSheetModel.luau").read_text()
def section(a,b):
    return source[source.index(a):source.index(b,source.index(a))]
script = stub + "\nlocal EquipmentSheetModel=(function()\n"+model+"\nend)()\n"
script += section("local FieldKit = ","local function itemCard(")+section("local FieldSheets = ","local workSelection = ")
script += r"""
local list
local requests={log={}}
function requests.send(cmd,payload)
 table.insert(requests.log,{cmd=cmd,payload=payload})
end
Instrument.punch=function()end
Instrument.chassis=function()end
local itemTitle=function(x)return x.contentId end
local selectContext=function()end
local workSelection={loot="",quantity=1,source=""}
page="Loot"
palette.red="danger"
"""
script += section("local function lootPage(","local FieldPrint =")
script += r"""
local function find(name)return assert(list:FindFirstChild(name,true),name)end
local function press(name) find(name).Activated:Fire() end
local function bounds(node)
 local w,h=node.AbsoluteSize.X,node.AbsoluteSize.Y
 local x,y=0,0
 while node.Parent do
  x+=node.Position.X.Scale*node.Parent.AbsoluteSize.X+node.Position.X.Offset
  y+=node.Position.Y.Scale*node.Parent.AbsoluteSize.Y+node.Position.Y.Offset
  node=node.Parent
 end
 return {x,y,x+w,y+h}
end
for _,size in {{856,464},{701,244},{546,202},{435,181}} do
 local data={bagCapacity=1,items={{id="inventory",contentId="MAT-03",quantity=3}}}
 local function draw()
  list=Instance.new("ScrollingFrame")
  list.Size=UDim2.fromOffset(size[1],size[2])
  lootPage(data,draw)
 end
 draw()
 assert(find("Empty").Text=="ui.common.no.open.loot.source" and not list:FindFirstChild("Take",true))
 data.loot={kind="SITE",siteId="S01-BL04-CONTAINER-01",id="private-source",name="S01-BL04-CONTAINER-01",items={}}
 draw()
 assert(find("Empty").Text=="ui.common.no.items.remain")
 assert(find("SourceName").Text=="ui.loot.salvage")
 local stack={id="private-instance",contentId="MAT-03",quantity=8}
 local gear={id="tool-instance",contentId="TOOL-07",quantity=1,durability=32}
 data.loot.items={stack,gear}
 data.durabilityCaps={["tool-instance"]=80}
 workSelection.source=""
 draw()
 assert(find("BagCapacity").TextColor3==palette.red)
 assert(find("SelectedName").Text=="MAT-03" and portrait=="MAT-03")
 assert(find("LootQuantity"):FindFirstChild("Quantity").Text=="8 / 8")
 assert(not find("More").Selectable)
 local buttons={}
 for _,name in {"Take","TakeAll","Less","More"} do
  local b=bounds(find(name));assert(b[1]>=0 and b[2]>=0 and b[3]<=size[1] and b[4]<=size[2])
  assert(b[3]-b[1]>=44 and b[4]-b[2]>=44)
  for _,p in buttons do assert(b[1]>=p[3] or b[3]<=p[1] or b[2]>=p[4] or b[4]<=p[2])end
  table.insert(buttons,b)
 end
 find("SalvageSlots").CanvasPosition=pair(0,61)
 press("Less");assert(find("LootQuantity"):FindFirstChild("Quantity").Text=="7 / 8" and find("SalvageSlots").CanvasPosition.Y==61)
 press("More");press("Less")
 press("Take")
 local sent=requests.log[#requests.log]
 assert(sent.cmd=="Loot.Take" and sent.payload.itemId==stack.id and sent.payload.sourceContainerId==data.loot.id and sent.payload.quantity==7)
 assert(data.loot.items[1].quantity==8 and data.items[1].quantity==3)
 stack.quantity=2;draw()
 assert(find("LootQuantity"):FindFirstChild("Quantity").Text=="2 / 2")
 for _,tile in find("ItemTray"):GetChildren() do
  if tile:GetAttribute("ItemId")==gear.id then tile.Activated:Fire() break end
 end
 assert(find("SelectedName").Text=="TOOL-07" and portrait=="TOOL-07")
 assert(not find("Less").Selectable and not find("More").Selectable)
 assert(string.find(find("Stack").Text,"32/80"))
 press("TakeAll")
 local all=requests.log[#requests.log];assert(all.cmd=="Loot.TakeAll" and all.payload.sourceContainerId=="private-source")
 print("PASS",size[1],size[2],"source / no source / full bag / quantity / partial update / detail / fixed controls / payloads")
end
"""
with TemporaryDirectory() as td:
    p=Path(td)/"spec.luau"
    p.write_text(script)
    subprocess.run(["luau",str(p)],check=True)
