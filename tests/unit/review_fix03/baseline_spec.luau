--!strict

local Session = require("@game/ServerScriptService/Server/bootstrap/ServerSession")
local Router = require("@game/ServerScriptService/Server/network/CommandRouter")
local ClientState = require("@game/StarterPlayer/StarterPlayerScripts/Client/ClientState")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Fake = require("./FakeDataStore")

local observed = 0
local serial = 0
local fake = Fake.new(function() return 0 end)
local planner: Router.Planner = function(_, _, read)
	return { kind = "WRITE", batch = { expectedRevision = read.revision(), plans = {
		{ owner = "Resource", writes = { { scope = "resources", key = "node", nextValue = "opened" } } },
	}, events = { { id = "event-1", kind = "ProbeCommitted" } } } }
end
local options = {
	userId = 11, store = fake.port, unixMs = function() return 0 end, activeMs = function() return 0 end,
	spawn = { x = 0, y = 3, z = 0 }, newId = function() serial += 1; return "baseline-" .. serial end,
	computePath = function() return nil end, prepareCharacter = function(_, complete) complete(true, nil) end, publish = function() end, resolveProduct = function() return nil end,
	planners = { ["Loot.Open"] = planner },
	onCommit = function() observed += 1 end,
}
local session = Session.new((options :: unknown) :: Session.Options)
assert(session.acquire() and session.activate())
local controller = (session :: unknown) :: { [string]: unknown }
assert(controller.requestSnapshot == nil)
local response = session.handle(11, { command = "Sync.Request", v = 1, seq = 1, payload = {} })
assert(response.code == "BAD_REQUEST")

local function snapshot(nonce: string, runId: string, revision: number): Protocol.FullSync
	return Protocol.fullSync(nonce, runId, revision, { status = "ACTIVE", day = 1, activeTimeMs = 0,
		player = { hp = 100, hunger = 100, selectedSlot = 1 } })
end
assert(ClientState.receive(snapshot("first", "run-1", 7)))
assert(ClientState.receive(snapshot("second", "run-2", 1)))
assert(ClientState.receive(snapshot("first", "run-1", 8)))
assert(assert(ClientState.read()).sessionNonce == "first")
print("R08 baseline reproduced: no owner snapshot recovery without IDs; a delayed old FULL replaced the new session.")

local world = assert(session.world())
local context = world.context()
local committed = session.handle(11, { command = "Loot.Open", v = 1, seq = 1, sessionNonce = context.sessionNonce,
	runId = context.runId, payload = { lootSiteId = "site-1" } })
assert(committed.ok and world.read("resources", "node") == "opened" and observed == 0)
print("R09 baseline reproduced: the composed command committed an event-bearing plan but delivered no receipt.")
