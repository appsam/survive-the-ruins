--!strict
local ClientState = require("@game/StarterPlayer/StarterPlayerScripts/Client/ClientState")
local Views = require("@game/StarterPlayer/StarterPlayerScripts/Client/ViewChanges")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Gameplay = require("@game/ReplicatedStorage/Shared/protocols/GameplayView")
type View = Gameplay.View

local state = ClientState.new()
local function full(run: string, nonce: string, revision: number, time: number): Protocol.FullSync
	return Protocol.fullSync(nonce, run, revision, {
		activeTimeMs = time, day = 1, status = "ACTIVE",
		player = {hp = 100, hunger = 100, selectedSlot = 1},
	}, nil)
end
local function sample(startMs: number, endMs: number): View
	return {
		version=Protocol.VERSION, runId="r1", sessionNonce="s1", viewRevision=1,
		bagCapacity=1, items={}, equipped={}, quickslots={},
		power={windowStartMs=startMs, windowEndMs=endMs, meters={{facilityId="dock",definitionId="FAC-20",gridId="g",consumedE=0.5}}},
		robot={id="worker", name="worker", status="CHARGING", mode="HARVEST", hp=80, energy=75, chargeStage="DOCKED", chargeStationId="dock"},
	}
end
local function observe(raw: View, previous: View?): (View, View?)
	return Views.confirmPower(raw, previous, state.read(), state.activeTimeMs())
end

local raw = sample(950,1000)
assert(observe(raw,nil).power == nil)
assert(state.receive(Protocol.sessionSync(1, full("r1","s1",5,1000))))
local shown, candidate = observe(raw,nil)
assert(shown.power == raw.power and candidate == raw and Views.chargeReading(shown) == .5)
local ahead = sample(1200,1250)
local held, pending = observe(ahead,shown)
assert(held.power == shown.power and pending == ahead)
assert(not Views.changed("Facilities","Power",shown,held))
local newScope = sample(1200,1250)
assert(newScope.power).meters[1].facilityId = "other"
assert(observe(newScope,shown).power == nil)
-- No gameplay revision or new meter is needed for the owner clock to advance.
assert(not state.receive(full("r1","s1",5,1250)))
local nextShown = observe(ahead,held)
assert(nextShown.power == ahead.power and not Views.changed("Facilities","Power",held,nextShown))
assert(not Views.changed("Facilities","Robot",held,nextShown))
assert(not state.receive(full("r1","s1",5,2550)))
assert(observe(ahead,nextShown).power ~= nil)
assert(not state.receive(full("r1","s1",5,2551)))
local expired = observe(ahead,nextShown)
assert(expired.power == nil and Views.chargeReading(expired) == nil)
assert(Views.changed("Facilities","Power",nextShown,expired) and Views.changed("Facilities","Robot",nextShown,expired))
assert(not Views.changed("Facilities","Power",expired,observe(ahead,expired)))
-- A delayed settlement may span a long interval. Age is measured from its end.
local recovered = observe(sample(800,2540),expired)
assert(recovered.power and Views.chargeReading(recovered) == .5)
assert(Views.changed("Facilities","Power",expired,recovered) and Views.changed("Facilities","Robot",expired,recovered))
local zero = sample(2500,2550)
assert(zero.power).meters[1].consumedE = 0
assert(Views.chargeReading(observe(zero,recovered)) == 0)
assert(zero.power).meters[1].consumedE = nil
assert(Views.chargeReading(observe(zero,recovered)) == nil)
for _, invalid in {sample(5,5),sample(6,5),sample(-1,2),sample(0,math.huge),sample(0,0/0),sample(4000,4050)} do
	local masked, queued = observe(invalid,recovered)
	assert(masked.power == nil and queued == nil)
end
local malformed = sample(2500,2550)
local unsafe = (assert(malformed.power) :: unknown) :: {[string]: unknown}
unsafe.windowEndMs = nil
assert(observe(malformed,recovered).power == nil)
unsafe.windowEndMs, unsafe.meters = 2550,nil
assert(observe(malformed,recovered).power == nil)
malformed.power = nil
assert(observe(malformed,recovered).power == nil)
assert(not state.receive(full("r1","s1",4,9000)) and state.activeTimeMs() == 2551)
assert(not state.receive(full("r1","s1",5,2000)) and state.activeTimeMs() == 2551)
assert(state.receive(Protocol.sessionSync(2,full("r2","s2",1,100))))
assert(state.activeTimeMs() == 100 and observe(raw,recovered).power == nil)
assert(not state.receive(full("r1","s1",5,5000)) and state.activeTimeMs() == 100)
local r2 = sample(110,160)
r2.sessionNonce, r2.runId = "s2","r2"
assert(observe(r2,recovered).power == nil)
assert(state.receive({kind="DELTA", v=Protocol.VERSION, runId="r2", sessionNonce="s2", fromRevision=1,toRevision=2,stateRevision=2,delta={activeTimeMs=161}}))
assert(observe(r2,nil).power == r2.power)
print("R01: active clock, 1300ms boundary, delayed settlement, future/invalid/missing windows, both displays, equal readings and owner reset PASS")
