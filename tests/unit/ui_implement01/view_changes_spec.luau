--!strict
local ViewChanges = require("@game/StarterPlayer/StarterPlayerScripts/Client/ViewChanges")
local GameplayView = require("@game/ReplicatedStorage/Shared/protocols/GameplayView")
type View = GameplayView.View

local function view(): View
	return { version=1, runId="run", sessionNonce="session", viewRevision=1, items={}, equipped={}, quickslots={}, bagCapacity=3 }
end
local function robot(data: View, id: string, energy: number, stage: string?)
	data.robot = {id=id, definitionId="BOT-01", name=id, hp=100, energy=energy, status="IDLE", mode="HARVEST", chargeStage=stage, chargeStationId="charger"}
end
local function power(data: View, from: number, through: number, gen: number, consumed: number)
	data.power = {windowStartMs=from, windowEndMs=through, meters={
		{facilityId="solar",definitionId="FAC-18",generatedE=gen,gridId="east"},
		{facilityId="charger",definitionId="FAC-20",consumedE=consumed,gridId="east"},
	}}
end
local function job(data: View, seconds: number, count: number)
	data.jobProgress = {stationId="s",jobId="j",status="RUNNING",remainingSeconds=seconds,cancelReturn={{quantity=count,contentId="MAT-01",destination="bag"}}}
end
local a,b = view(),view()
robot(a,"worker",55,nil)
robot(b,"worker",54,"DOCKED")
for _, page in {"Shop","Destination","Collect"} do
	assert(not ViewChanges.changed(page,"All",a,b),page)
end
assert(ViewChanges.changed("Facilities","Robot",a,b))
robot(b,"replacement",54,nil)
assert(ViewChanges.changed("Shop","All",a,b))
robot(b,"worker",55,nil)
a.collectOptions={enabled=true,storages={},producers={}}
b.collectOptions={enabled=true,storages={},producers={{definitionId="FAC-12",outputs={"MAT-03"}}}}
assert(ViewChanges.changed("Collect","All",a,b))
assert(not ViewChanges.changed("Destination","All",a,b))
assert(b.collectOptions).storages={{id="s1",name="Box"}}
assert(ViewChanges.changed("Destination","All",a,b))
a,b=view(),view()
job(a,6.5,2); job(b,6.01,2)
assert(not ViewChanges.changed("Facilities","Craft",a,b))
job(b,6,2)
assert(ViewChanges.changed("Facilities","Craft",a,b))
job(b,6.2,3)
assert(ViewChanges.changed("Facilities","Craft",a,b))
assert(not ViewChanges.changed("Recipes","All",a,b))
b.build={recipeId="r",name="Lamp",gridStuds=2,width=2,depth=2}
assert(ViewChanges.changed("Recipes","All",a,b))
a,b=view(),view()
power(a,10,210,1,.5); power(b,210,410,1,.5)
assert(not ViewChanges.changed("Facilities","Power",a,b))
power(b,210,610,1,.5)
assert(ViewChanges.changed("Facilities","Power",a,b))
assert(not ViewChanges.changed("Facilities","Robot",a,b))
robot(a,"worker",5,"DOCKED"); robot(b,"worker",5,"DOCKED")
power(b,210,410,2,.5)
assert(not ViewChanges.changed("Facilities","Robot",a,b))
power(b,210,410,2,0)
assert(ViewChanges.changed("Facilities","Robot",a,b))
b.runId="new"
assert(ViewChanges.changed("Collect","All",a,b))
print("[UI] visible panel dependencies, revision scopes, charge meter, recipe fallback and visible timer passed")
