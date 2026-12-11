--!strict
local Changes = require("@game/StarterPlayer/StarterPlayerScripts/Client/ViewChanges")
local Public = require("@game/ReplicatedStorage/Shared/protocols/GameplayView")
local function view(station: string, job: string, left: number): Public.View
	return { version=1, runId="r", sessionNonce="n", viewRevision=1, items={}, equipped={}, quickslots={}, bagCapacity=2,
		station={id="bench", name="Workbench", light=false, recipeId="timber", recipeName="Timber", jobId="active", ready=false},
		jobProgress={stationId=station, jobId=job, status="RUNNING", remainingSeconds=left},
	}
end
local function changes(a: Public.View, b: Public.View): boolean
	return Changes.changed("Recipes","Craft",a,b)
end
local a = view("bench","active",3.6)
assert(not changes(a,view("bench","active",3.1)))
assert(changes(a,view("bench","active",2.9)))
assert(changes(a,view("another","active",3.6)))
assert(changes(view("bench","old",3.6),a))
assert(not changes(view("bench","old",2.5),view("bench","other",1.3)))
local paid = view("bench","active",0)
assert(paid.jobProgress).status="READY"
assert(paid.station).ready=true
assert(changes(a,paid))
print("Recipe progress passes same-job, precision, readiness, expiry and replacement checks")
