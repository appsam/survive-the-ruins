--!strict

local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local Clock = require("../simulation/WorldClock")
local PathQueue = require("../simulation/PathQueue")
local Regions = require("../simulation/Regions")
local SpatialIndex = require("../simulation/SpatialIndex")
local ServerState = require("../state/ServerState")
local Durable = require("./DurableOperations")
local Schema = require("./SaveSchema")
local SaveService = require("../services/SaveService")
local WorldService = require("../services/WorldService")

local WorldSession = {}
type World = WorldService.World
type Phase = ServerState.Phase
type Operation = Durable.RunOperation
type Options = {
	read writer: SaveService.Writer,
	read rules: WorldService.Rules,
	read expansion: Regions.Rules,
	read spawn: SpatialIndex.Point,
	read activeClockMs: Clock.Source,
	read computePath: PathQueue.Compute,
	read newNonce: () -> string,
}

function WorldSession.attach(options: Options)
	local writer = options.writer
	local nonce: string? = nil
	local function restore(record: Schema.Record, closing: boolean?): World
		local nextNonce = options.newNonce()
		assert(nextNonce ~= nonce, "restoration requires a fresh session nonce")
		nonce = nextNonce
		local restored = WorldService.new({
			binding = {
				worldId = record.account.worldId, runId = record.run.runId, worldOwnerUserId = record.account.userId,
				sessionNonce = nextNonce, leaseId = record.meta.lease.leaseId, leaseEpoch = record.meta.lease.epoch,
			},
			rules = options.rules, expansion = options.expansion, spawn = options.spawn, nowMs = options.activeClockMs,
			computePath = options.computePath, restore = Schema.runtime(record),
		})
		assert(restored.transition(restored.context(), if closing then "CLOSING" else record.run.status))
		return restored
	end

	assert(writer.status() == "READY", "a confirmed lease is required")
	local world = restore(assert(writer.read()))
	local pausedFrom: Phase? = nil
	local operation: Operation? = nil
	local closing = false

	local function applyHealth()
		local status, context = writer.status(), world.context()
		if context.phase == "SESSION_LOST" or context.phase == "CLOSING" then
			return
		end
		if status == "SESSION_LOST" then
			assert(world.transition(context, "SESSION_LOST"))
		elseif status == "PAUSED_STORAGE" and context.phase ~= "PAUSED_STORAGE" then
			pausedFrom = context.phase
			assert(world.transition(context, "PAUSED_STORAGE"))
		elseif status == "READY" and pausedFrom and context.phase == "PAUSED_STORAGE" then
			assert(world.transition(context, pausedFrom))
			pausedFrom = nil
		end
	end

	local function persistOperation(): (Schema.Record?, SaveService.Failure?)
		local current = assert(operation)
		local saved, failure = writer.submit(current)
		applyHealth()
		if failure == "BUSY" or failure == "UNAVAILABLE" or failure == "RETRY_PENDING" then
			-- Drain a prior autosave or retry the original durable write before accepting another operation.
			return nil, failure
		end
		operation = nil
		if saved then
			local runtime = world.snapshot()
			if saved.run.runId ~= runtime.runId or saved.run.status ~= runtime.status
				or saved.run.worldRevision > runtime.revision then
				assert(world.transition(world.context(), "CLOSING"))
				world = restore(saved, closing)
				pausedFrom = nil
			end
		end
		local context = world.context()
		if context.phase == "SAVING_TRANSITION" then
			assert(world.transition(context, world.snapshot().status))
		end
		return saved, failure
	end

	local function tick(): (Schema.Record?, SaveService.Failure?)
		applyHealth()
		if closing then
			return nil, "CLOSED"
		end
		if operation == nil then
			local failure = writer.stage(world.snapshot())
			if failure and failure ~= "BUSY" then
				return nil, failure
			end
		end
		-- A queued operation may have been confirmed after an ambiguous or delayed response.
		local saved, failure = writer.tick()
		applyHealth()
		if operation and failure == nil then
			return persistOperation()
		end
		return saved, failure
	end

	local function transition(request: Operation): (Schema.Record?, SaveService.Failure?)
		applyHealth()
		if closing then
			return nil, "CLOSED"
		elseif operation then
			local left, right = Value.snapshot(operation), Value.snapshot(request)
			if not Value.equal(left, right) then
				return nil, if operation.id == request.id then "CONFLICT" else "BUSY"
			end
			return persistOperation()
		elseif writer.status() ~= "READY" then
			return nil, if writer.status() == "SESSION_LOST" then "SESSION_LOST" else "UNAVAILABLE"
		end
		local confirmed = writer.read()
		if confirmed and confirmed.meta.operations[request.id] then
			return writer.submit(request)
		end
		assert(world.transition(world.context(), "SAVING_TRANSITION"))
		local failure = writer.stage(world.snapshot())
		if failure then
			assert(world.transition(world.context(), world.snapshot().status))
			return nil, failure
		end
		operation = (Value.snapshot(request) :: unknown) :: Operation
		return persistOperation()
	end

	local function close(): (Schema.Record?, SaveService.Failure?)
		closing = true
		applyHealth()
		if operation then
			local _, failure = writer.tick()
			if failure then
				return nil, failure
			end
			local _, rejected = persistOperation()
			if operation or rejected == "SESSION_LOST" then
				return nil, rejected
			end
		end
		local context = world.context()
		if context.phase ~= "CLOSING" and context.phase ~= "SESSION_LOST" then
			assert(world.transition(context, "CLOSING"))
			local failure = writer.stage(world.snapshot())
			if failure then
				return nil, failure
			end
		end
		return writer.close()
	end

	return table.freeze({
		world = function(): World return world end, tick = tick, transition = transition, close = close,
		bindToClose = function(register: (() -> ()) -> (), awaitRetryWithinBudget: () -> boolean)
			register(function()
				while true do
					local _, failure = close()
					if failure ~= "BUSY" and failure ~= "UNAVAILABLE" and failure ~= "RETRY_PENDING" then
						return
					end
					if not awaitRetryWithinBudget() then
						return
					end
				end
			end)
		end,
	})
end

return table.freeze(WorldSession)
