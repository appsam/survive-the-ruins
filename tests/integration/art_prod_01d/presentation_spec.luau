--!strict
local Dials=require("@game/StarterPlayer/StarterPlayerScripts/Client/interface/HudDials")
for _,res in {{749,388},{655,300},{1200,650},{1366,768},{1920,1080}} do
	local w,h=res[1],res[2]
	local m=Dials.measure(w,h)
	local trayLeft=if m.compact then (w-m.tray)/2 else m.margin
	local trayRight=trayLeft+m.tray
	assert(m.slot>=44 and m.trayHeight-12>=44)
	assert(trayLeft>=0 and trayRight<=w and 10+4*(m.slot+5)+m.slot==m.tray-10)
	assert(trayRight<=w-14-(if m.compact then 112 else 144))
	assert(m.nav[1]>=44 and m.nav[2]>=44 and m.nav[3]>=44)
	assert(m.stacked or w/2+m.clock/2<=w-m.margin-m.nav[1]-m.nav[2]-m.nav[3]-8)
	print(w,h,"PASS",m.slot,m.tray)
end
for key,paths in Dials.punches do
	assert(#paths>0)
	for _,points in paths do
		assert(#points>=4 and #points%2==0)
		for _,n in points do assert(n>=0 and n<=24) end
	end
end

local Model = require("@game/StarterPlayer/StarterPlayerScripts/Client/interface/EquipmentSheetModel")
local cost = {contentId="MAT-03", required=4, bag=2, storage=3}
assert(Model.stock(cost,false)=="NEARBY" and Model.stock(cost,true)=="SHORT")
assert(Model.stock({contentId="MAT-03",required=4,bag=2,storage=nil},false)=="UNKNOWN")
assert(Model.stock({contentId="MAT-03",required=4,bag=4,storage=nil},true)=="IN_BAG")
assert(Model.stock({contentId="MAT-03",required=4,bag=1,storage=0},false)=="SHORT")
assert(Model.ratio(nil,90)==nil and Model.ratio(20,nil)==nil and Model.ratio(0,0)==nil)
assert(Model.ratio(70,100)==.7 and Model.ratio(0,75)==0 and Model.ratio(100,90)==1)
assert(Model.jobStatus("RUNNING")=="ui.common.crafting" and Model.jobStatus("WAIT_POWER")=="ui.craft.no.power.paused")
assert(Model.jobStatus("READY")=="ui.craft.ready.to.claim" and Model.jobStatus("FUTURE")=="ui.craft.pending")
print("PASS stock provenance, instant bag-only shortage, unknown storage and missing caps, authoritative job states")

local Indicator = require("@game/StarterPlayer/StarterPlayerScripts/Client/presentation/GeneratorIndicator")
local seen: {boolean} = {}
local release = Indicator.bind("oil", function(on) table.insert(seen,on) end)
local Gameplay = require("@game/ReplicatedStorage/Shared/protocols/GameplayView")
local meter: Gameplay.Meter = {facilityId="oil", definitionId="FAC-17", generationStatus="RUNNING"}
Indicator.update({windowStartMs=0,windowEndMs=50,meters={meter}})
Indicator.update({windowStartMs=50,windowEndMs=100,meters={meter}})
Indicator.update(nil)
release()
Indicator.update({windowStartMs=100,windowEndMs=150,meters={meter}})
assert(#seen == 3 and seen[1] == false and seen[2] == true and seen[3] == false)
print("PASS generator pilot handles missing data and repeated readings without repaint")
