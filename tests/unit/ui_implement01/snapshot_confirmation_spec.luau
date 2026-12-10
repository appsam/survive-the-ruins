--!strict
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local ClientState = require("@game/StarterPlayer/StarterPlayerScripts/Client/ClientState")

local state = ClientState.new()
local function snapshot(nonce: string, run: string, revision: number, hp: number, right: string): Protocol.FullSync
	return Protocol.fullSync(nonce, run, revision, {
		status = "DEAD_PENDING", day = 2, activeTimeMs = 70000,
		player = { hp = hp, hunger = 45, selectedSlot = 2 },
	}, {id = "death1", tier = 1, revision = 4, mockPurchase = false, rights = {{id = right, tier = 1}}})
end

local initial = snapshot("nonce", "run", 5, 0, "claim1")
local echo = Protocol.sessionSync(2, initial)
assert(not state.confirms(echo))
assert(state.receive(echo))
assert(not state.receive(echo) and state.confirms(echo))
assert(state.confirms(snapshot("nonce", "run", 5, 0, "claim1")))
for _, candidate in {
	Protocol.sessionSync(1, initial), Protocol.sessionSync(3, initial),
	snapshot("old", "run", 5, 0, "claim1"), snapshot("nonce", "old", 5, 0, "claim1"),
	snapshot("nonce", "run", 6, 0, "claim1"), snapshot("nonce", "run", 5, 1, "claim1"),
	snapshot("nonce", "run", 5, 0, "claim2")
} do
	assert(not state.confirms(candidate))
end
local delta: Protocol.DeltaSync = {v=Protocol.VERSION,kind="DELTA",sessionNonce="nonce",runId="run",stateRevision=5,fromRevision=4,toRevision=5,delta={}}
assert(not state.confirms(delta))
assert(state.confirms(echo))
print("Snapshot confirmation accepts only the current owner, generation, revision and snapshot content")
