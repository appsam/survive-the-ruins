"""Run product bag and fabrication render functions with headless GUI primitives.
This checks grouping, callbacks and the public values passed to the view. The
fixture does not measure Studio typography, memory, physical touch or pixels.
"""
import argparse
from pathlib import Path
import subprocess
import tempfile

parser = argparse.ArgumentParser()
parser.add_argument("--bootstrap", type=Path, default=Path("src/client/Bootstrap.client.luau"))
parser.add_argument("--model", type=Path, default=Path("src/client/interface/EquipmentSheetModel.luau"))
args = parser.parse_args()
product = args.bootstrap.read_text()
source = [r'''
local function pair(a,b) return {X=a,Y=b} end
local UDim={new=function(s,o)return {Scale=s or 0,Offset=o or 0} end}
local UDim2={}
function UDim2.new(a,b,c,d)
	if type(a)=="table" then return pair(a,b) end
	return pair(UDim.new(a,b),UDim.new(c,d))
end
function UDim2.fromOffset(x,y) return UDim2.new(0,x,0,y) end
function UDim2.fromScale(x,y) return UDim2.new(x,0,y,0) end
local Vector2={new=pair,zero=pair(0,0)}
local Color3={fromRGB=function(r,g,b)return {r,g,b} end}
local Enum=setmetatable({}, {__index=function(_,t)
	return setmetatable({}, {__index=function(_,v)return t.."."..v end})
end})
local function event()
	local e={handlers={}}
	function e:Connect(cb) table.insert(self.handlers,cb) end
	function e:Fire() for _,cb in self.handlers do cb() end end
	return e
end
local methods={}
function methods:GetChildren() return table.clone(self.children) end
function methods:IsA(class)
	return self.ClassName==class or (class=="GuiObject" and table.find({"TextLabel","TextButton","Frame","ScrollingFrame"},self.ClassName)~=nil)
end
function methods:FindFirstChild(name,deep)
	for _,c in self.children do
		if c.Name==name then return c end
		if deep then local found=c:FindFirstChild(name,true); if found then return found end end
	end
end
function methods:GetPropertyChangedSignal(_) return event() end
function methods:SetAttribute(k,v)self.attrs[k]=v end
function methods:GetAttribute(k)return self.attrs[k] end
local Instance={}
function Instance.new(class)
	return setmetatable({children={},attrs={},ClassName=class,Activated=event(),ZIndex=1,
		Size=UDim2.fromOffset(0,0),AbsoluteContentSize=pair(0,0)},{
		__newindex=function(o,k,v)
			if k=="Parent" then
				if o.owner then table.remove(o.owner.children,table.find(o.owner.children,o)) end
				rawset(o,"owner",v)
				if v then table.insert(v.children,o) end
			else rawset(o,k,v) end
		end,
		__index=function(o,k)
			if k=="AbsoluteSize" then
				local p=if o.owner then o.owner.AbsoluteSize else pair(0,0)
				return pair(p.X*o.Size.X.Scale+o.Size.X.Offset,p.Y*o.Size.Y.Scale+o.Size.Y.Offset)
			elseif k=="Parent" then return o.owner else return methods[k] end
		end,
	})
end
local function box(p,n,s,pos)
	local o=Instance.new("Frame")
	o.Name,o.Size,o.Position,o.Parent=n,s,pos,p
	return o
end
local function label(p,n,text,s,pos)
	local o=Instance.new("TextLabel");o.Name,o.Size,o.Position,o.Text,o.Parent=n,s,pos,text,p;return o
end
local function button(p,n,text,s,pos)
	local o=Instance.new("TextButton");o.Name,o.Size,o.Position,o.Text,o.Parent=n,s,pos,text,p;return o
end
local function text(key) return key end
local function art(p,id) p:SetAttribute("FixtureArt",id);return true end
local artIn=art
local portrait
local DetailPortrait={bind=function(p,id) portrait=id end}
local Instrument={keycap=function()end}
local page="Bag"
local tx=text
local gui={AbsoluteSize=pair(749,330)}
local palette={paper=Color3.fromRGB(255,255,255),muted=Color3.fromRGB(100,100,100)}
local owner={runId="run",sessionNonce="n",fullSnapshot={selectedSlot=2}}
local ClientState={read=function()return owner end}
local Projection={itemContentId=function(item)return item.contentId end}
local tr=text
local formatNumber=tostring
local publicContentName=text
local EquipmentSheetModel=(function()
''', args.model.read_text(), '\nend)()\n',
          product[product.index("local FieldKit = "):product.index("local function itemCard(")],
          product[product.index("local FieldSheets = "):product.index("local workSelection = ")],
          product[product.index("local FieldPrint = "):product.index("local RecoverySheet = ")],
r'''
local function child(p,name)
	local obj=p:FindFirstChild(name,true)
	assert(obj,name); return obj
end
local function children(p,name)
	local found={}
	for _,c in p:GetChildren() do if c.Name==name then table.insert(found,c) end end
	return found
end
for _,spec in {{822,456,true},{698,241,false}} do
	local list=Instance.new("ScrollingFrame");list.Size=UDim2.fromOffset(spec[1],spec[2])
	for _,name in {"Section","WornSlots","PackCapacity","ItemTray"} do box(list,name,UDim2.fromScale(1,1),UDim2.fromOffset(0,0)) end
	if spec[3] then box(list,"Item",UDim2.fromOffset(50,50),UDim2.fromOffset(0,0)) end
	FieldSheets.arrange(list)
	assert(child(list,"WornSlots").Parent.Name=="LoadoutDock")
	assert(child(list,"PackCapacity").Parent.Name=="Tray")
	assert(child(list,"ItemTray").Parent.AbsoluteSize.X>200)
	if spec[3] then
		assert(child(list,"Item").Parent.Name=="Details")
		assert(child(list,"Details").AbsoluteSize.X>320)
	else assert(not list:FindFirstChild("Details",true)) end
end
-- The pack belt is a read-only projection of the five authoritative assignments.
do
	local host=Instance.new("ScrollingFrame");host.Size=UDim2.fromOffset(693,244)
	local gear={id="private-key",contentId="ARMOR-01",quantity=1,equipSlot="ARMOR",name="Vest"}
	local scrap={id="stack-key",contentId="MAT-03",quantity=12,name="Scrap"}
	local data={runId="run",sessionNonce="n",items={scrap},equipped={gear},quickslots={[1]=scrap.id,[2]=gear.id}}
	local selected
	FieldSheets.worn(host,data,gear.id,function(id) selected=id end,function(i)return i.name end)
	local armor=child(host,"WornARMOR")
	assert(child(armor,"SlotLabel").Text=="Vest")
	assert(child(armor,"EquipmentSocket"):GetAttribute("FixtureArt")=="ARMOR-01")
	assert(child(host,"WornSHOE"):GetAttribute("Occupied")==false)
	assert(child(host,"WornSHOE"):FindFirstChild("Vacancy",true))
	armor.Activated:Fire();assert(selected=="private-key")
	FieldSheets.belt(host,data)
	local belt=child(host,"QuickslotBelt")
	local cells=children(belt,"AssignedSlot")
	assert(#cells==5 and cells[2]:FindFirstChild("SelectionLip") and not cells[1]:FindFirstChild("SelectionLip"))
	assert(cells[1]:GetAttribute("FixtureArt")=="MAT-03" and cells[2]:GetAttribute("FixtureArt")=="ARMOR-01")
	assert(cells[5]:GetAttribute("FixtureArt")==nil and not cells[1]:IsA("TextButton"))
	owner.sessionNonce="old"
	local other=Instance.new("ScrollingFrame");other.Size=host.Size
	FieldSheets.belt(other,data)
	assert(not child(other,"QuickslotBelt"):FindFirstChild("SelectionLip",true))
	owner.sessionNonce="n"
	FieldSheets.summary(host,scrap,function() selected=scrap.id end)
	child(host,"InspectItem").Activated:Fire();assert(selected=="stack-key")
end
-- Fractional widths used to wrap the fourth button beneath the independent detail portrait.
for _,spec in {{702,4,1},{259,6,3},{750,6,2}} do
	local host=Instance.new("ScrollingFrame");host.Size=UDim2.fromOffset(spec[1],250)
	local action=FieldSheets.actionRail(host,true)
	local invoked=0
	for i=1,spec[2] do action("Action","Key"..i,"bag",function() invoked=i end) end
	local rail=child(host,"BagActionRail")
	assert(rail.AbsoluteSize.Y==spec[3]*54-6)
	local last=0
	for i=1,spec[2] do
		local key=child(rail,"Key"..i)
		local x,y=key.Position.X.Offset,key.Position.Y.Offset
		local right=x+key.AbsoluteSize.X
		assert(right<=rail.AbsoluteSize.X and key.AbsoluteSize.X>=44 and y+48<=rail.AbsoluteSize.Y)
		assert(x==0 or x>=last+6)
		last=right
		key.Activated:Fire();assert(invoked==i)
	end
end
local function testBench(w,h,job,reason)
	local parent=Instance.new("ScrollingFrame");parent.Size=UDim2.fromOffset(w,h)
	local calls={}
	local current={id="instance-recipe",outputId="TOOL-07",ingredients={
		{contentId="MAT-03",bag=1,storage=1,required=4},
		{contentId="MAT-01",bag=5,required=2},
		{contentId="MAT-04",bag=1,required=2}}}
	local m={offerState={["instance-recipe"]="SHORT"},categories={"tool","armor"},category=1,choices={current},current=current,page=1,pages=2,columns=3,
		scroll={x=0,y=0,detail=0},tx=text,content=text,num=tostring,time=tostring,art=art,instant=false,inset=53,
		verb="ui.craft.start",selectCategory=function(i) calls.category=i end,selectRecipe=function(id) calls.recipe=id end,
		turn=function(d) calls.turn=d end,act=function() calls.start=true end,reason=reason,job=job}
	Fabrication.draw(parent,m)
	assert(child(parent,"RecipeCategories").Parent.Name=="ToolIndex")
	assert(child(parent,"RecipeCategory").AbsoluteSize.Y>=44 and child(parent,"RecipeCategory").AbsoluteSize.X>=44)
	assert(portrait==current.outputId)
	assert(child(parent,"OfferState"):GetAttribute("Offer")=="SHORT")
	assert(child(parent,"ProofMount"):FindFirstChild("Gauge",true))
	assert(child(parent,"WorkOrder"):FindFirstChild("DraftGrid"))
	child(parent,"SelectRecipe").Activated:Fire()
	child(parent,"NextRecipes").Activated:Fire()
	children(child(parent,"RecipeCategories"),"RecipeCategory")[2].Activated:Fire()
	assert(calls.recipe=="instance-recipe" and calls.category==2 and calls.turn==1)
	local rows=children(child(parent,"MaterialLedger"),"MaterialLine")
	assert(#rows==2)
	local a,b=table.unpack(children(rows[1],"Ingredient"))
	assert(a:GetAttribute("Stock")=="SHORT" and child(a,"AvailableRequired").Text=="2 / 4")
	assert(b:GetAttribute("Stock")=="IN_BAG" and child(b,"AvailableRequired").Text=="5 / 2")
	local unknown=child(rows[2],"Ingredient")
	assert(unknown.AbsoluteSize.X==rows[2].AbsoluteSize.X-1)
	assert(unknown:GetAttribute("Stock")=="UNKNOWN" and child(unknown,"AvailableRequired").Text=="— / 2")
	assert(not unknown:FindFirstChild("InStock",true))
	if reason then assert(not parent:FindFirstChild("RunRecipe",true)) else
		child(parent,"RunRecipe").Activated:Fire();assert(calls.start)
	end
	if job then
		assert(child(parent,"Claim").Text=="ui.craft.claim.remainder")
		child(parent,"Claim").Activated:Fire(); assert(job.claimed)
	end
end
testBench(822,456,nil,nil)
local job={status="READY",partial=true,remainingSeconds=0}
job.claim=function()job.claimed=true end
testBench(698,241,job,"insufficient materials")
print("PASS pack dock / compact overview / selected product preview / callback IDs / material sources / unavailable start / partial claim")
''']
with tempfile.TemporaryDirectory() as d:
    program = Path(d) / "bench.luau"
    program.write_text("\n".join(source))
    subprocess.run(["luau", str(program)], check=True)
