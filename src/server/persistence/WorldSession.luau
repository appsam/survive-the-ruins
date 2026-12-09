--!strict

local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local SharedState = require("@game/ReplicatedStorage/Shared/types/State")
local ChangeSet = require("../state/ChangeSet")
local Clock = require("../simulation/WorldClock")
local PathQueue = require("../simulation/PathQueue")
local Regions = require("../simulation/Regions")
local SpatialIndex = require("../simulation/SpatialIndex")
local Codec = require("./Codec")
local Durable = require("./DurableOperations")
local Schema = require("./SaveSchema")
local SaveService = require("../services/SaveService")
local WorldService = require("../services/WorldService")

local WorldSession = {}
type World = WorldService.World
type Failure = SaveService.Failure
type BeginDeath = ((WorldService.WorldContext, string, string, number?) -> (Schema.Record?, Failure?))
	& ((WorldService.WorldContext, string, string, number?, ChangeSet.Batch) -> (Schema.Record?, Failure?))
type Operation = Durable.RunOperation
type Request = { kind: "REVIVE", id: string, runId: string, deathId: string, rightId: string, read position: SharedState.Position? }
	| { kind: "NEW_RUN", id: string, runId: string, deathId: string }
type Options = {
	read writer: SaveService.Writer,
	read rules: WorldService.Rules,
	read expansion: Regions.Rules,
	read spawn: SpatialIndex.Point,
	read activeClockMs: Clock.Source,
	read computePath: PathQueue.Compute,
	read navigationVersion: (() -> number)?,
	read newNonce: () -> string,
	read newDeathId: () -> string,
	read newRunId: () -> string,
	read deferActivation: boolean?,
	read resolveRevivePosition: ((SharedState.Position) -> SharedState.Position?)?,
}

local function samePosition(left: SharedState.Position, right: SharedState.Position?): boolean
	return right ~= nil and left[1] == right[1] and left[2] == right[2] and left[3] == right[3]
end

function WorldSession.attach(options: Options)
	local writer = options.writer
	local nonce: string? = nil
	local function settings(record: Schema.Record, runId: string, sessionNonce: string, loaded: boolean): WorldService.Options
		return {
			binding = {
				worldId = record.account.worldId, runId = runId, worldOwnerUserId = record.account.userId,
				sessionNonce = sessionNonce, leaseId = record.meta.lease.leaseId, leaseEpoch = record.meta.lease.epoch,
			},
			rules = options.rules, expansion = options.expansion, spawn = options.spawn, nowMs = options.activeClockMs,
			computePath = options.computePath, navigationVersion = options.navigationVersion, restore = if loaded then Schema.runtime(record) else nil,
			authority = if loaded then writer.runtimeAuthority else nil,
		}
	end

	local function restore(record: Schema.Record, closing: boolean?): World
		local nextNonce = options.newNonce()
		assert(nextNonce ~= nonce, "restoration requires a fresh session nonce")
		nonce = nextNonce
		local restored = WorldService.new(settings(record, record.run.runId, nextNonce, true))
		if closing then
			assert(restored.transition(restored.context(), "CLOSING"))
		elseif not options.deferActivation then
			assert(restored.transition(restored.context(), record.run.status))
		end
		return restored
	end

	assert(writer.status() == "READY", "a confirmed lease is required")
	local world = restore(assert(writer.read()))
	local operation: Operation? = nil
	local capturedDeath: Schema.RuntimeSnapshot? = nil
	local terminalFailure: Failure? = nil
	local closing = false

	local function stopSession(failure: Failure): (Schema.Record?, Failure?)
		terminalFailure = failure
		writer.abandon()
		world.pollAuthority()
		return nil, failure
	end

	local function pollAuthority()
		world.pollAuthority()
	end
	writer.observeAuthority(pollAuthority)

	local function persistOperation(): (Schema.Record?, Failure?)
		local current = assert(operation)
		local saved, failure = writer.submit(current, capturedDeath)
		pollAuthority()
		if failure == "BUSY" or failure == "UNAVAILABLE" or failure == "RETRY_PENDING" then
			return nil, failure
		elseif saved == nil and current.kind == "DEATH" then
			return stopSession(failure or "CORRUPT")
		end
		operation, capturedDeath = nil, nil
		if saved then
			local runtime = world.snapshot()
			if saved.run.runId ~= runtime.runId or saved.run.status ~= runtime.status
				or saved.run.worldRevision > runtime.revision then
				if writer.status() ~= "READY" then
					return nil, "SESSION_LOST"
				end
				assert(world.transition(world.context(), "CLOSING"))
				world = restore(saved, closing)
			end
		end
		local context = world.context()
		if context.phase == "SAVING_TRANSITION" then
			assert(world.transition(context, world.snapshot().status))
		end
		return saved, failure
	end

	local function tick(): (Schema.Record?, Failure?)
		pollAuthority()
		if terminalFailure then
			return nil, terminalFailure
		elseif closing then
			return nil, "CLOSED"
		end
		if operation == nil then
			local failure = writer.stage(world.snapshot())
			if failure == "CORRUPT" or failure == "UNSUPPORTED_VERSION" then
				return stopSession(failure)
			elseif failure and failure ~= "BUSY" then
				return nil, failure
			end
		end
		local saved, failure = writer.tick()
		pollAuthority()
		if operation and failure == nil then
			return persistOperation()
		end
		return saved, failure
	end

	local function beginDeath(
		current: WorldService.WorldContext, id: string, cause: string, tier: number?, effects: ChangeSet.Batch?
	): (Schema.Record?, Failure?)
		pollAuthority()
		if terminalFailure then
			return nil, terminalFailure
		elseif closing then
			return nil, "CLOSED"
		elseif world.checkAuthority(current) then
			return nil, "SESSION_LOST"
		elseif not Value.isId(id) or not Value.isId(cause) or (tier ~= nil and not Schema.reviveTier(tier)) then
			return nil, "INVALID_OPERATION"
		end
		local fingerprint = if effects ~= nil then Codec.fingerprint(effects, "DEATH_EFFECTS") else nil
		if effects ~= nil and fingerprint == nil then
			return nil, "INVALID_OPERATION"
		end
		local saved = assert(writer.read())
		local previous = saved.meta.operations[id]
		if previous then
			local death = previous.death
			if previous.kind == "DEATH" and previous.runId == current.runId and death and death.cause == cause
				and previous.fingerprint == fingerprint and (tier == nil or death.requiredReviveTier == tier) then
				return saved, nil
			end
			return nil, "CONFLICT"
		elseif operation then
			local queued = operation
			if queued.kind == "DEATH" and queued.id == id then
				if queued.death.cause == cause and queued.fingerprint == fingerprint
					and (tier == nil or queued.death.requiredReviveTier == tier) then
					return persistOperation()
				end
				return nil, "CONFLICT"
			end
			return nil, "BUSY"
		elseif current.phase ~= "ACTIVE" then
			return nil, if current.phase == "PAUSED_STORAGE" then "UNAVAILABLE" else "CONFLICT"
		end
		local snapshot, denied
		if effects then
			snapshot, denied = world.beginDeath(current, effects)
		else
			snapshot, denied = world.beginDeath(current)
		end
		if snapshot == nil then
			if denied == "STALE_SESSION" or denied == "STALE_RUN" then return nil, "SESSION_LOST" end
			if denied == "STORAGE_UNAVAILABLE" then return nil, "UNAVAILABLE" end
			return nil, if denied == "CONFLICT" then "CONFLICT" else "INVALID_OPERATION"
		end
		local generated, deathId = pcall(options.newDeathId)
		if not generated or not Value.isId(deathId) or saved.meta.deaths[deathId] ~= nil then
			return stopSession("CORRUPT")
		end
		local death = Schema.makeDeath(snapshot, deathId, cause, tier or Schema.requiredReviveTier(snapshot))
		if death == nil then
			return stopSession("CORRUPT")
		end
		-- Validate immediately without putting the death preview in the autosave slot.
		local valid, failure = Schema.capture(saved, snapshot)
		if not valid then
			return stopSession(failure or "CORRUPT")
		end
		capturedDeath = snapshot
		operation = { kind = "DEATH", id = id, runId = snapshot.runId, death = death, fingerprint = fingerprint }
		return persistOperation()
	end

	local function transition(request: Request): (Schema.Record?, Failure?)
		pollAuthority()
		if terminalFailure then
			return nil, terminalFailure
		elseif closing then
			return nil, "CLOSED"
		elseif getmetatable(request) ~= nil or (request.kind ~= "REVIVE" and request.kind ~= "NEW_RUN") then
			return nil, "INVALID_OPERATION"
		elseif not Value.isId(request.id) or not Value.isId(request.runId) or not Value.isId(request.deathId) then
			return nil, "INVALID_OPERATION"
		end
		local stored = assert(writer.read())
		local previous = stored.meta.operations[request.id]
		for key in (request :: unknown) :: { [string]: unknown } do
			if key ~= "kind" and key ~= "id" and key ~= "runId" and key ~= "deathId"
				and not (request.kind == "REVIVE" and (key == "rightId" or key == "position")) then
				return nil, if previous then "CONFLICT" else "INVALID_OPERATION"
			end
		end
		local requestedPosition: SharedState.Position? = nil
		if request.kind == "REVIVE" then
			if not Value.isId(request.rightId) then return nil, "INVALID_OPERATION" end
			requestedPosition = Schema.revivePosition(request.position)
			if request.position ~= nil and requestedPosition == nil then return nil, "INVALID_OPERATION" end
		end
		if previous and (previous.kind ~= request.kind or previous.runId ~= request.runId or previous.deathId ~= request.deathId) then
			return nil, "CONFLICT"
		end
		if operation then
			local queued = operation
			if queued.id ~= request.id then
				return nil, "BUSY"
			elseif queued.kind == "DEATH" or queued.kind ~= request.kind or queued.runId ~= request.runId or queued.deathId ~= request.deathId
				or (queued.kind == "REVIVE" and request.kind == "REVIVE" and (queued.rightId ~= request.rightId
					or (requestedPosition ~= nil and not samePosition(requestedPosition, queued.position)))) then
				return nil, "CONFLICT"
			end
			return persistOperation()
		elseif writer.status() ~= "READY" then
			return nil, if writer.status() == "SESSION_LOST" then "SESSION_LOST" else "UNAVAILABLE"
		end

		local context = world.context()
		if previous == nil then
			local progress = stored.run.slices.runProgress
			local death = if progress then progress.death else nil
			if context.phase ~= "DEAD_PENDING" or context.runId ~= request.runId
				or type(death) ~= "table" or death.deathId ~= request.deathId then
				return nil, "CONFLICT"
			end
		end
		local planned: Operation
		if request.kind == "NEW_RUN" then
			local runId = if previous then previous.reference else options.newRunId()
			if runId == nil or not Value.isId(runId) then
				return nil, "INVALID_OPERATION"
			end
			planned = { kind = "NEW_RUN", id = request.id, runId = request.runId, deathId = request.deathId,
				nextRun = WorldService.captureNewRun(settings(stored, runId, assert(nonce), false)) }
		else
			local position: SharedState.Position?
			if previous then
				position = previous.position
				if requestedPosition ~= nil and not samePosition(requestedPosition, position) then return nil, "CONFLICT" end
			else
				local death = stored.run.slices.runProgress.death :: Value.Dictionary
				local origin = assert(Schema.revivePosition(death.position))
				local resolve = options.resolveRevivePosition
				position = Schema.revivePosition(if resolve then resolve(origin) else requestedPosition or origin)
				if position == nil or (requestedPosition and not samePosition(requestedPosition, position)) then
					return nil, "INVALID_OPERATION"
				end
			end
			planned = { kind = "REVIVE", id = request.id, runId = request.runId, deathId = request.deathId,
				rightId = request.rightId, position = position }
		end
		if previous then
			return writer.submit(planned)
		end
		local accepted, denied = world.transition(context, "SAVING_TRANSITION")
		if not accepted then
			return nil, if denied == "STALE_SESSION" or denied == "STALE_RUN" then "SESSION_LOST" else "CONFLICT"
		end
		local failure = writer.stage(world.snapshot())
		if failure == "CORRUPT" or failure == "UNSUPPORTED_VERSION" then
			return stopSession(failure)
		elseif failure then
			if world.context().phase == "SAVING_TRANSITION" then
				assert(world.transition(world.context(), "DEAD_PENDING"))
			end
			return nil, failure
		end
		operation = planned
		return persistOperation()
	end

	local function close(): (Schema.Record?, Failure?)
		closing = true
		pollAuthority()
		if terminalFailure then
			return nil, terminalFailure
		end
		if operation then
			local _, failure = writer.tick()
			if failure then
				return nil, failure
			end
			local _, rejected = persistOperation()
			if operation or terminalFailure or rejected == "SESSION_LOST" then
				return nil, rejected
			end
		end
		local context = world.context()
		if context.phase ~= "CLOSING" and context.phase ~= "SESSION_LOST" then
			assert(world.transition(context, "CLOSING"))
			local failure = writer.stage(world.snapshot())
			if failure == "CORRUPT" or failure == "UNSUPPORTED_VERSION" then
				return stopSession(failure)
			elseif failure then
				return nil, failure
			end
		end
		return writer.close()
	end

	return table.freeze({
		world = function(): World return world end, pollAuthority = pollAuthority,
		tick = tick, beginDeath = beginDeath :: BeginDeath, transition = transition, close = close,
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

export type TransitionRequest = Request

return table.freeze(WorldSession)
