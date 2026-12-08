--!strict

local Ids = require("@game/ReplicatedStorage/Shared/types/Ids")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local ChangeSet = require("../state/ChangeSet")
local Coordinator = require("../state/Coordinator")
local State = require("../state/ServerState")
local Clock = require("../simulation/WorldClock")
local PathQueue = require("../simulation/PathQueue")
local Regions = require("../simulation/Regions")
local Scheduler = require("../simulation/SimulationScheduler")
local SpatialIndex = require("../simulation/SpatialIndex")

local WorldService = {}
type Phase = State.Phase
type Code = Protocol.Code
export type Binding = State.WorldFence & { read sessionNonce: Ids.SessionNonce }
export type WorldContext = State.CommandContext & { read phaseRevision: number }
export type Rules = {
	read dayDurationMs: number, read daylightMs: number, read nightMs: number,
	read startRegionId: string, read initialHP: number, read initialHunger: number,
}
export type Options = {
	read binding: Binding, read rules: Rules, read expansion: Regions.Rules,
	read spawn: SpatialIndex.Point, read nowMs: Clock.Source, read computePath: PathQueue.Compute,
}

local function toData(region: Regions.Region): Value.Dictionary
	return (region :: unknown) :: Value.Dictionary
end

function WorldService.new(options: Options)
	local binding = table.freeze(table.clone(options.binding))
	local rules = options.rules
	assert(Value.isId(binding.worldId) and Value.isId(binding.runId) and Value.isId(binding.sessionNonce))
	assert(Value.isId(binding.leaseId) and Value.integer(binding.leaseEpoch, 1, 9007199254740991))
	assert(Value.integer(binding.worldOwnerUserId, -9007199254740991, 9007199254740991) and binding.worldOwnerUserId ~= 0)
	assert(rules.startRegionId == "S" and rules.dayDurationMs == rules.daylightMs + rules.nightMs)

	local spawn = SpatialIndex.copyPoint(options.spawn)
	local expansion: Regions.Rules = table.freeze({
		A = table.freeze(table.clone(options.expansion.A)), B = table.freeze(table.clone(options.expansion.B)),
		regenDelayMs = options.expansion.regenDelayMs, regenIntervalMs = options.expansion.regenIntervalMs,
		firstRegenAfterMs = options.expansion.firstRegenAfterMs, regenMaxHpRatio = options.expansion.regenMaxHpRatio,
	})
	local definitions = Regions.initial(expansion)
	local regionRecords: { [string]: Value.Data } = {}
	for id, region in definitions do
		regionRecords[id] = toData(region)
	end
	local state = Coordinator.new(binding, 0, {
		runHeader = { startRegionId = rules.startRegionId },
		regions = regionRecords,
		player = { state = {
			userId = binding.worldOwnerUserId, hp = rules.initialHP, hunger = rules.initialHunger,
			position = { spawn.x, spawn.y, spawn.z }, facing = 0, selectedSlot = 1, reviveImmunityUntilActiveMs = 0,
		} },
	})
	local clock = Clock.new(rules.daylightMs, rules.dayDurationMs, 0, options.nowMs)
	local scheduler = Scheduler.new()
	local spatial = SpatialIndex.new(64)
	local paths = PathQueue.new(options.computePath, 32)
	local phase: Phase = "LOADING"
	local phaseRevision = 0
	local pausedFrom: Phase? = nil
	local savingFrom: Phase? = nil

	local function context(): WorldContext
		local current: WorldContext = {
			worldId = binding.worldId, runId = binding.runId,
			actorUserId = binding.worldOwnerUserId, worldOwnerUserId = binding.worldOwnerUserId,
			sessionNonce = binding.sessionNonce, leaseId = binding.leaseId, leaseEpoch = binding.leaseEpoch,
			phase = phase, phaseRevision = phaseRevision, activeTimeMs = clock.read().activeTimeMs,
		}
		table.freeze(current)
		return current
	end

	local function check(current: WorldContext): Code?
		if current.runId ~= binding.runId then
			return "STALE_RUN"
		end
		if not state.matches(current) or current.actorUserId ~= binding.worldOwnerUserId
			or current.sessionNonce ~= binding.sessionNonce or current.phaseRevision ~= phaseRevision or current.phase ~= phase then
			return "STALE_SESSION"
		end
		return nil
	end

	local function activeError(current: WorldContext): Code?
		local denied = check(current)
		if denied then
			return denied
		end
		if phase == "ACTIVE" then
			return nil
		elseif phase == "DEAD_PENDING" then
			return "DEAD_PENDING"
		elseif phase == "PAUSED_STORAGE" then
			return "STORAGE_UNAVAILABLE"
		elseif phase == "CLOSING" or phase == "SESSION_LOST" then
			return "STALE_SESSION"
		end
		return "NOT_READY"
	end

	local function allowed(nextPhase: Phase): boolean
		if phase == "CLOSING" or phase == "SESSION_LOST" then
			return false
		end
		if nextPhase == "CLOSING" or nextPhase == "SESSION_LOST" then
			return true
		end
		if phase == "PAUSED_STORAGE" then
			return nextPhase == pausedFrom
		end
		if nextPhase == "PAUSED_STORAGE" then
			return true
		end
		if phase == "SAVING_TRANSITION" then
			return nextPhase == savingFrom
		end
		if phase == "LOADING" then
			return nextPhase == "ACTIVE"
		end
		return (phase == "ACTIVE" and nextPhase == "DEAD_PENDING")
			or (phase == "DEAD_PENDING" and nextPhase == "SAVING_TRANSITION")
	end

	local function transition(current: WorldContext, nextPhase: Phase): (boolean, Code?)
		local denied = check(current)
		if denied then
			return false, denied
		end
		if not allowed(nextPhase) then
			return false, "INVALID_STATE"
		end
		clock.setActive(nextPhase == "ACTIVE")
		if nextPhase == "PAUSED_STORAGE" then
			pausedFrom = phase
		elseif phase == "PAUSED_STORAGE" then
			pausedFrom = nil
		elseif nextPhase == "SAVING_TRANSITION" then
			savingFrom = phase
		elseif phase == "SAVING_TRANSITION" then
			savingFrom = nil
		end
		phase = nextPhase
		phaseRevision += 1
		paths.clear()
		return true, nil
	end

	local function region(id: Ids.RegionId): Regions.Region
		return (state.read("regions", id) :: unknown) :: Regions.Region
	end

	local function applyRegions(current: WorldContext, updates: { Regions.Region }): (boolean, Code?)
		if #updates == 0 then
			return true, nil
		end
		local writes: { ChangeSet.Write } = {}
		for _, nextRegion in updates do
			local write: ChangeSet.Write = {
				scope = "regions", key = nextRegion.id, expected = state.read("regions", nextRegion.id),
				nextValue = toData(nextRegion),
			}
			table.insert(writes, write)
		end
		local receipt, failure = state.commit(current, { expectedRevision = state.revision(),
			plans = { { owner = "World", writes = writes } } })
		if receipt == nil then
			return false, failure
		end
		for _, nextRegion in updates do
			scheduler.set(nextRegion.id, nextRegion.nextAtMs)
		end
		return true, nil
	end

	local function step(): (boolean, Code?)
		if phase ~= "ACTIVE" then
			return true, nil
		end
		clock.step()
		local current = context()
		local updates: { Regions.Region } = {}
		for _, due in scheduler.due(current.activeTimeMs) do
			local nextRegion = Regions.advance(region(due.id :: Ids.RegionId), current.activeTimeMs, expansion)
			if nextRegion then
				table.insert(updates, nextRegion)
			end
		end
		return applyRegions(current, updates)
	end

	return table.freeze({
		context = context,
		read = state.read,
		revision = state.revision,
		time = clock.read,
		region = region,
		transition = transition,
		step = step,
		commit = function(current: WorldContext, batch: ChangeSet.Batch): (ChangeSet.Receipt?, Code?)
			local denied = activeError(current)
			if denied then
				return nil, denied
			end
			for _, plan in batch.plans do
				for _, write in plan.writes do
					if write.scope == "regions" or write.scope == "runHeader" then
						return nil, "NOT_OWNER"
					end
				end
			end
			return state.commit(current, batch)
		end,
		hitBarrier = function(current: WorldContext, id: Ids.RegionId, damage: number, grade: number): (boolean, Code?)
			local denied = activeError(current)
			if denied then
				return false, denied
			end
			clock.step()
			local activeMs = clock.read().activeTimeMs
			local saved = region(id)
			if saved == nil then
				return false, "INVALID_TARGET"
			end
			local currentRegion = Regions.advance(saved, activeMs, expansion) or saved
			local nextRegion = Regions.hit(currentRegion, damage, grade, activeMs, expansion)
			if nextRegion == nil then
				return false, "INVALID_TARGET"
			end
			return applyRegions(current, { nextRegion })
		end,
		setPosition = function(current: WorldContext, id: string, point: SpatialIndex.Point): boolean
			if activeError(current) then
				return false
			end
			spatial.set(id, point)
			paths.invalidate(id)
			return true
		end,
		removePosition = function(current: WorldContext, id: string): boolean
			if activeError(current) then
				return false
			end
			spatial.remove(id)
			paths.invalidate(id)
			return true
		end,
		nearby = spatial.query,
		requestPath = function(current: WorldContext, id: string, from: SpatialIndex.Point, to: SpatialIndex.Point): boolean
			if activeError(current) then
				return false
			end
			local revision = state.revision()
			return paths.submit(id, from, to, function()
				return activeError(current) == nil and state.revision() == revision
			end)
		end,
		takePath = function(current: WorldContext, id: string): PathQueue.Result?
			return if activeError(current) then nil else paths.take(id)
		end,
		invalidatePath = function(current: WorldContext, id: string): boolean
			if activeError(current) then
				return false
			end
			paths.invalidate(id)
			return true
		end,
	})
end

return table.freeze(WorldService)
