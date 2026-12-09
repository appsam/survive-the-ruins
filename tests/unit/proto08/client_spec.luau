--!strict

local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local ClientState = require("@game/StarterPlayer/StarterPlayerScripts/Client/ClientState")
local ClientCommands = require("@game/StarterPlayer/StarterPlayerScripts/Client/ClientCommands")
local Projection = require("@game/StarterPlayer/StarterPlayerScripts/Client/Projection")

local state = ClientState.new()
local full = Protocol.fullSync("nonce-a", "run-a", 3, {
	status = "ACTIVE",
	activeTimeMs = 1000,
	day = 1,
	player = { hp = 100, hunger = 80, selectedSlot = 1 },
})
assert(not state.receive(full))
assert(state.receive(Protocol.sessionSync(1, full)))
local function delta(from: number, to: number): Protocol.DeltaSync
	return {
		v = Protocol.VERSION,
		kind = "DELTA",
		sessionNonce = full.sessionNonce,
		runId = full.runId,
		stateRevision = to,
		fromRevision = from,
		toRevision = to,
		delta = { hp = 0, runStatus = "DEAD_PENDING" },
	}
end
local changed, resync = state.receiveWithGap(delta(4, 5))
assert(not changed and resync and assert(state.read()).stateRevision == 3)
local otherRun = delta(3, 4)
otherRun.runId = "run-old"
changed, resync = state.receiveWithGap(otherRun)
assert(not changed and not resync)
assert(state.receive(delta(3, 4)))
assert(assert(state.read()).fullSnapshot.hp == 0 and assert(state.read()).fullSnapshot.hunger == 80)
assert(not state.receive(delta(3, 4)))
assert(not state.receive(full))
local nextFull = Protocol.fullSync("nonce-b", "run-b", 0, {
	status = "ACTIVE",
	activeTimeMs = 0,
	day = 1,
	player = { hp = 75, hunger = 65, selectedSlot = 5 },
})
assert(state.receive(Protocol.sessionSync(2, nextFull)))
assert(not state.receive(Protocol.sessionSync(1, full)))
assert(not state.receive(delta(4, 5)))

local clock = 0
local transmitted: { ClientCommands.Request } = {}
local feedback: { string } = {}
local function now()
	return clock
end
local commands = ClientCommands.new(state.read, function(request)
	table.insert(transmitted, request)
end, function(code)
	table.insert(feedback, code)
end, now)
local function reply(seq: number, code: Protocol.Code, token: string?, nonce: string?): Protocol.CommandResult
	return {
		v = Protocol.VERSION,
		seq = seq,
		sessionNonce = nonce or nextFull.sessionNonce,
		runId = nextFull.runId,
		code = code,
		ok = code == "OK",
		result = if token then { actionToken = token } else nil,
	}
end
local hold = ClientCommands.hold(commands, now)
hold.begin("ATTACK", "not-an-aim-target")
hold.begin("HARVEST", "other-node")
assert(#transmitted == 1 and transmitted[1].payload.intent == "ATTACK" and transmitted[1].payload.targetId == nil)
assert(not commands.receive(reply(1, "OK", "stale-token", "nonce-a")))
assert(commands.receive(reply(1, "OK", "attack-token")))
clock = 0.49
hold.tick()
assert(#transmitted == 1)
clock = 0.5
hold.tick()
assert(transmitted[2].command == "Action.KeepAlive" and transmitted[2].payload.actionToken == "attack-token")
hold.release()
hold.release()
assert(#transmitted == 3 and transmitted[3].command == "Action.End")
hold.begin("HARVEST", "node-id")
assert(transmitted[4].payload.targetId == "node-id")
hold.release()
assert(#transmitted == 4)
assert(commands.receive(reply(4, "OK", "short-tap-token")))
assert(#transmitted == 5 and transmitted[5].command == "Action.End")
assert(not commands.receive(reply(4, "OK", "short-tap-token")))

commands.send("Build.PlaceDirect", { gridX = 2, gridZ = 3, rotation = 90 })
assert(commands.receive(reply(6, "INSUFFICIENT_ITEMS")))
assert(feedback[#feedback] == "INSUFFICIENT_ITEMS" and assert(state.read()).fullSnapshot.hp == 75)
commands.send("Inventory.SelectQuickslot", { index = 3 })
clock = 6
commands.tick()
assert(feedback[#feedback] == "TIMEOUT")
assert(not commands.receive(reply(7, "OK")))
commands.reset()
hold.reset()
commands.send("Inventory.SelectQuickslot", { index = 5 })
assert(transmitted[#transmitted].seq == 1 and transmitted[#transmitted].runId == "run-b")

local view: Projection.View = {
	version = Protocol.VERSION,
	runId = "run-b",
	sessionNonce = "nonce-b",
	viewRevision = 2,
	items = {},
	equipped = {},
	quickslots = {},
	bagCapacity = 12,
}
assert(Projection.accepts(state.read(), nil, view))
assert(not Projection.accepts(state.read(), view, view))
local oldView = table.clone(view)
oldView.sessionNonce = "nonce-a"
oldView.viewRevision = 99
assert(not Projection.accepts(state.read(), view, oldView))
print("[P08 UNIT] generation, delta gaps, stale view, correlated failures, select-slot and tap/hold PASS")
