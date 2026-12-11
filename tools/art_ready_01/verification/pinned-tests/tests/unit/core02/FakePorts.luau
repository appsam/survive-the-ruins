--!strict

local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local State = require("@game/ServerScriptService/Server/state/ServerState")
local Router = require("@game/ServerScriptService/Server/network/CommandRouter")
local Coordinator = require("@game/ServerScriptService/Server/state/Coordinator")

local Fake = {}

function Fake.context(phase: State.Phase?, nonce: string?, leaseEpoch: number?, run: string?): State.CommandContext
	return {
		actorUserId = 11,
		worldOwnerUserId = 11,
		worldId = "world-1",
		runId = run or "run-1",
		sessionNonce = nonce or "nonce-1",
		leaseId = "lease-1",
		leaseEpoch = leaseEpoch or 1,
		phase = phase or "ACTIVE",
		phaseRevision = 0,
		activeTimeMs = 0,
	}
end

-- The two planned writes stand for a material cost and a reserved job slot.
function Fake.craft(_: State.CommandContext, command: Protocol.Command, read: Coordinator.ReadPort): Router.Decision
	if command.command ~= "Craft.Start" then
		return { kind = "REJECT", code = "INVALID_STATE" }
	end
	local material = read.read("inventory", "material")
	if type(material) ~= "number" or material < 3 then
		return { kind = "REJECT", code = "INSUFFICIENT_ITEMS" }
	end
	local stationId = command.payload.stationId
	if read.read("jobs", stationId) ~= nil then
		return { kind = "REJECT", code = "STATION_BUSY" }
	end
	return {
		kind = "WRITE", result = { jobId = "job-1" },
		batch = {
			expectedRevision = read.revision(),
			plans = {
				{ owner = "Inventory", writes = {
					{ scope = "inventory", key = "material", expected = material, nextValue = material - 3 },
				} },
				{ owner = "Crafting", writes = {
					{ scope = "jobs", key = stationId, nextValue = { id = "job-1", status = "RUNNING" } },
				} },
			},
			events = { { id = ("event-%d"):format(command.seq), kind = "JOB_STARTED" } },
		},
	}
end

function Fake.new(planner: Router.Planner?, admission: ((State.CommandContext, string) -> boolean)?)
	local context = Fake.context()
	local store = Coordinator.new(context, 0, {
		inventory = { material = 5, ["item-1"] = { location = "bag", quantity = 5 } },
		runProgress = { death = "death-1" },
		payment = { right = "UNUSED" },
	})
	local calls = 0
	local planCraft = planner or Fake.craft
	local authority: Router.Authority = {
		read = store.read,
		revision = store.revision,
		context = function() return context end,
		checkAuthority = function(captured)
			if not store.matches(captured) or captured.sessionNonce ~= context.sessionNonce
				or captured.phaseRevision ~= context.phaseRevision or captured.phase ~= context.phase then
				return "STALE_SESSION"
			end
			return nil
		end,
		commit = function(captured, batch) return store.commit(captured, batch) end,
	}
	local router = Router.new(authority, {
		planners = {
			["Craft.Start"] = function(ctx, command, read)
				calls += 1
				return planCraft(ctx, command, read)
			end,
			["Sync.Request"] = function()
				return { kind = "READ" }
			end,
		},
		admit = admission,
	}, 2)
	return {
		store = store,
		handle = router.handle,
		calls = function() return calls end,
		setContext = function(nextContext: State.CommandContext) context = nextContext end,
	}
end

return Fake
