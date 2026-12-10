--!strict

local Schema = require("./SaveSchema")
local Codec = require("./Codec")
local State = require("../state/ServerState")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local Runtime = require("../config/RuntimeData")
local SharedState = require("@game/ReplicatedStorage/Shared/types/State")

local Durable = {}
local MAX = 9007199254740991
export type Death = { kind: "DEATH", id: string, runId: string, death: State.DeathRecord, fingerprint: string? }
export type RunOperation = Death
	| { kind: "REVIVE", id: string, runId: string, deathId: string, rightId: string, position: SharedState.Position? }
	| { kind: "NEW_RUN", id: string, runId: string, deathId: string, nextRun: Schema.RuntimeSnapshot }
export type Operation = RunOperation | { kind: "RECEIPT", id: string, userId: number, purchaseId: string, productKey: string, tier: number }
export type Error = "ALREADY_APPLIED" | "CONFLICT" | "INVALID_OPERATION" | "CORRUPT" | "UNSUPPORTED_VERSION"

local function asData(stamp: Schema.Stamp): Value.Dictionary
	return (stamp :: unknown) :: Value.Dictionary
end

local function identity(operation: Operation): Schema.Stamp?
	if operation.kind == "DEATH" then
		return { kind = "DEATH", runId = operation.runId, deathId = operation.death.deathId,
			death = operation.death, fingerprint = operation.fingerprint }
	elseif operation.kind == "REVIVE" then
		local position = Schema.revivePosition(operation.position)
		if operation.position ~= nil and position == nil then return nil end
		return { kind = "REVIVE", runId = operation.runId, deathId = operation.deathId,
			key = operation.rightId, position = position }
	elseif operation.kind == "NEW_RUN" then
		local digest = Codec.fingerprint(Schema.run(operation.nextRun))
		if digest == nil then return nil end
		return { kind = "NEW_RUN", runId = operation.runId, deathId = operation.deathId,
			reference = operation.nextRun.runId, fingerprint = digest }
	end
	return { kind = "RECEIPT", key = operation.purchaseId, reference = operation.productKey, amount = operation.tier }
end

local function cloneRun(record: Schema.Record)
	local run = table.clone(record.run)
	run.slices = table.clone(record.run.slices)
	return run
end

local function editDeath(run: Schema.Run, death: State.DeathRecord?)
	local player = table.clone(run.slices.player)
	local current = player.state
	assert(type(current) == "table")
	local nextPlayer = table.clone(current)
	nextPlayer.hp = if death then 0 else Runtime.rules.death.reviveHP
	if death == nil then
		nextPlayer.hunger = Runtime.rules.death.reviveHunger
		nextPlayer.reviveImmunityUntilActiveMs = run.activeTimeMs + Runtime.rules.death.immunityMs
	end
	player.state = nextPlayer
	run.slices.player = player
	local progress = table.clone(run.slices.runProgress or {})
	progress.death = (death :: unknown) :: Value.Data?
	if death == nil then
		local previous = progress.revivalCount
		progress.revivalCount = (if type(previous) == "number" then previous else 0) + 1
	end
	run.slices.runProgress = progress
	run.status = if death then "DEAD_PENDING" else "ACTIVE"
	run.worldRevision += 1
end

-- Call only with a verified server request. Replays return a result without rewriting history.
function Durable.plan(record: Schema.Record, operation: Operation): (Schema.Record?, Error?)
	if not Value.isId(operation.id) then
		return nil, "INVALID_OPERATION"
	end
	if operation.kind == "RECEIPT" then
		if operation.userId ~= record.account.userId or not Value.isId(operation.purchaseId)
			or #operation.purchaseId > 120 or not Schema.productMatches(operation.productKey, operation.tier) then
			return nil, "INVALID_OPERATION"
		end
	elseif operation.kind == "DEATH" then
		if type(operation.death) ~= "table" or not Value.isId(operation.death.deathId) then
			return nil, "INVALID_OPERATION"
		end
	elseif operation.kind == "NEW_RUN" then
		local nextRun = operation.nextRun
		if type(nextRun) ~= "table" or nextRun.userId ~= record.account.userId or nextRun.worldId ~= record.account.worldId
			or not Value.isId(nextRun.runId) or nextRun.runId == operation.runId or nextRun.activeTimeMs ~= 0
			or nextRun.status ~= "ACTIVE" or type(nextRun.slices) ~= "table" then
			return nil, "INVALID_OPERATION"
		end
	elseif operation.kind ~= "REVIVE" or not Value.isId(operation.rightId) then
		return nil, "INVALID_OPERATION"
	end
	local stamp = identity(operation)
	if stamp == nil then
		return nil, "INVALID_OPERATION"
	end
	local previous = record.meta.operations[operation.id]
	if previous then
		return nil, if Value.equal(asData(previous), asData(stamp)) then "ALREADY_APPLIED" else "CONFLICT"
	end
	local nextRecord = table.clone(record)
	local meta = table.clone(record.meta)
	nextRecord.meta = meta
	if operation.kind == "RECEIPT" then
		local known = record.payment.receipts[operation.purchaseId]
		if known then
			return nil, if known.productKey == operation.productKey and known.tier == operation.tier
				then "ALREADY_APPLIED" else "CONFLICT"
		end
		local payment = table.clone(record.payment)
		payment.receipts = table.clone(payment.receipts)
		payment.rights = table.clone(payment.rights)
		local rightId = "right:" .. operation.purchaseId
		if payment.rights[rightId] ~= nil then
			return nil, "CONFLICT"
		end
		payment.receipts[operation.purchaseId] = { productKey = operation.productKey, rightId = rightId, tier = operation.tier }
		payment.rights[rightId] = { purchaseId = operation.purchaseId, tier = operation.tier, status = "UNUSED" }
		nextRecord.payment = payment
	elseif operation.runId ~= record.run.runId then
		return nil, "CONFLICT"
	elseif operation.kind == "DEATH" then
		if record.run.status ~= "ACTIVE" or meta.deaths[operation.death.deathId] then
			return nil, "CONFLICT"
		end
		local run = cloneRun(record)
		editDeath(run, operation.death)
		nextRecord.run = run
		meta.deaths = table.clone(meta.deaths)
		meta.deaths[operation.death.deathId] = { runId = run.runId, outcome = "PENDING" }
	else
		local progress = record.run.slices.runProgress
		local death = if progress then progress.death else nil
		if record.run.status ~= "DEAD_PENDING" or type(death) ~= "table" or death.deathId ~= operation.deathId then
			return nil, "CONFLICT"
		end
		meta.deaths = table.clone(meta.deaths)
		if operation.kind == "REVIVE" then
			local right = record.payment.rights[operation.rightId]
			if right == nil or right.status ~= "UNUSED" or type(death.requiredReviveTier) ~= "number" or right.tier < death.requiredReviveTier
				or record.run.activeTimeMs > MAX - Runtime.rules.death.immunityMs then
				return nil, "INVALID_OPERATION"
			end
			local payment = table.clone(record.payment)
			payment.rights = table.clone(payment.rights)
			payment.rights[operation.rightId] = { purchaseId = right.purchaseId, tier = right.tier, status = "USED" }
			nextRecord.payment = payment
			local run = cloneRun(record)
			editDeath(run, nil)
			if stamp.position then
				local player = run.slices.player.state
				assert(type(player) == "table")
				player.position = (stamp.position :: unknown) :: Value.Data
			end
			nextRecord.run = run
			meta.deaths[operation.deathId] = { runId = operation.runId, outcome = "REVIVED" }
		else
			local nextRun = operation.nextRun
			for _, past in meta.deaths do
				if past.runId == nextRun.runId then
					return nil, "CONFLICT"
				end
			end
			nextRecord.run = Schema.run(nextRun)
			meta.deaths[operation.deathId] = { runId = operation.runId, outcome = "NEW_RUN" }
		end
	end
	if operation.kind~="RECEIPT" then
		local metrics=table.clone(meta.runtime or {})
		local function numberAt(key:string):number
			local value=metrics[key]
			return if type(value)=="number" then value else 0
		end
		local days=math.floor(record.run.activeTimeMs/Runtime.rules.world.dayDurationMs)
		metrics.bestCompletedDays=math.max(numberAt("bestCompletedDays"),days)
		if operation.kind=="DEATH" then
			metrics.lifetimeDeaths=numberAt("lifetimeDeaths")+1
			local progress=record.run.slices.runProgress
			if not progress or not progress.revivalCount then metrics.bestNoDeathDays=math.max(numberAt("bestNoDeathDays"),days) end
		elseif operation.kind=="REVIVE" then metrics.successfulRevives=numberAt("successfulRevives")+1
		else metrics.priorActiveMs=numberAt("priorActiveMs")+record.run.activeTimeMs end
		meta.runtime=metrics
	end
	meta.operations = table.clone(meta.operations)
	meta.operations[operation.id] = stamp
	meta.lastDurableOperationId = operation.id
	return Schema.seal(nextRecord, record.account.userId)
end

return table.freeze(Durable)
