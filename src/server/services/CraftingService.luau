--!strict
local Journal = require("../state/AccountJournal")

local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local Runtime = require("../config/RuntimeData")
local Router = require("../network/CommandRouter")
local ChangeSet = require("../state/ChangeSet")
local Coordinator = require("../state/Coordinator")
local State = require("../state/ServerState")
local Inventory = require("./InventoryService")
local Building = require("./BuildingService")

local Crafting = {}
local rules = Runtime.rules
local BAG = Inventory.openBag(1).containerId

type Read = Coordinator.ReadPort
type Context = State.CommandContext
type Code = Protocol.Code
type Batch = ChangeSet.Batch
type Materials = { [string]: number }
type MaterialRows = { { string | number } }
type Definition = { category: string, form: string }
type Recipe = {
	id: string, outputId: string, outputQuantity: number, durationMs: number, mode: string,
	stationTypeId: unknown, materials: MaterialRows, blueprintId: string?, unlockBossId: string?,
}
type Repair = { contentId: string, stationTypeId: string, maxValue: number, fullLossMaterials: MaterialRows, fullLossDurationMs: number }
type Output = { contentId: string, quantity: number, cost: Materials? }
type Progress = "RUNNING" | "WAIT_POWER" | "READY"
export type Job = {
	jobId: string, stationId: string, recipeId: string?, recipeVersion: number,
	status: Progress, consumed: Materials, consumedFrom: { [string]: Materials },
	startedAtMs: number, processedAtMs: number, remainingActiveMs: number,
	output: Output?, repairItemId: string?, pendingRobotId: string?,
}
export type Supply = {
	read fromActiveMs: number,
	read throughActiveMs: number,
	read consumption: { read [string]: { read poweredMs: number } },
}
export type Ports = {
	read newId: () -> string,
	read building: {
		read checkAccess: (Read, Context, string, number) -> Code?,
		read nearbyStorage: (Read, Context, Building.Facility) -> { string },
	},
	-- This is the C port RobotService.planCreate, including Power.planInitializeRobot.
	read planCreateRobot: (Read, string, string) -> (Batch?, Code?),
	read unlocked: ((Read, Context, string?, string) -> boolean)?,
}

local definitions: { [string]: Definition } = {}
for _, definition in Runtime.content.definitions do
	definitions[definition.id] = (definition :: unknown) :: Definition
end
local outputSlots = 1
local recipes: { [string]: Recipe } = {}
for _, row in Runtime.recipes.recipes do
	recipes[row.id] = (row :: unknown) :: Recipe
	outputSlots = math.max(outputSlots, row.outputQuantity)
end
local repairs: { [string]: Repair } = {}
for _, row in Runtime.repair.repairs do
	if row.mode == "BENCH" then repairs[row.contentId] = (row :: unknown) :: Repair end
end

local function inputId(station: string): string return "input:" .. station end
local function outputId(station: string): string return "output:" .. station end

function Crafting.readJob(read: Read, station: string): Job?
	return (read.read("jobs", station) :: unknown) :: Job?
end

function Crafting.powerDemand(read: Read, station: string): (number?, number?)
	local job = Crafting.readJob(read, station)
	if job == nil or job.status == "READY" or job.remainingActiveMs == 0 then return nil, nil end
	return job.startedAtMs, job.processedAtMs + job.remainingActiveMs
end

local function jobWrite(read: Read, id: string, job: Job?): ChangeSet.Write
	return { scope = "jobs", key = id, expected = read.read("jobs", id),
		nextValue = if job then assert(Value.snapshot(job)) else nil }
end

function Crafting.planRetireStation(read: Read, station: string): (ChangeSet.Plan?, { string })
	if Crafting.readJob(read, station) == nil then return nil, { inputId(station), outputId(station) } end
	return { owner = "Crafting", writes = { jobWrite(read, station, nil) } }, { inputId(station), outputId(station) }
end

local function batch(read: Read, writes: { ChangeSet.Write }, inventory: Batch?): Batch
	local result: Batch = { expectedRevision = read.revision(), plans = {} }
	if #writes > 0 then
		local plan: ChangeSet.Plan = { owner = "Crafting", writes = writes }
		table.insert(result.plans, plan)
	end
	if inventory then
		assert(inventory.expectedRevision == result.expectedRevision)
		table.move(inventory.plans, 1, #inventory.plans, #result.plans + 1, result.plans)
	end
	return result
end

local function consume(sources: { string }, cost: Materials): Inventory.Operation
	return { kind = "CONSUME", sources = sources, materials = cost }
end

local function origins(read: Read, sources: { string }, cost: Materials): { [string]: Materials }
	local remaining = table.clone(cost)
	local result: { [string]: Materials } = {}
	for _, source in sources do
		local container = Inventory.readContainer(read, source)
		local used: Materials = {}
		if container then
			for _, itemId in container.orderedSlotItemRefs do
				local item = assert(Inventory.readItem(read, itemId))
				local amount = math.min(item.quantity, remaining[item.contentId] or 0)
				if item.robotId == nil and amount > 0 then
					remaining[item.contentId] -= amount
					used[item.contentId] = (used[item.contentId] or 0) + amount
				end
			end
		end
		if next(used) then result[source] = used end
	end
	return result
end

-- Compose successive Robot index writes against the projected state of this Power slice.
local function compose(read: Read)
	local pending: { [ChangeSet.Scope]: { [string]: ChangeSet.Write } } = {}
	local edits: { { scope: ChangeSet.Scope, key: string } } = {}
	local revision = read.revision()
	local view: Read = {
		revision = function() return revision end,
		read = function(scope, key)
			local scopeWrites = pending[scope]
			local latest = if scopeWrites then scopeWrites[key] else nil
			return if latest then latest.nextValue else read.read(scope, key)
		end,
	}
	local events: { ChangeSet.Event } = {}
	local function add(candidate: Batch): boolean
		if candidate.expectedRevision ~= revision or candidate.operationId ~= nil then return false end
		for _, plan in candidate.plans do
			for _, write in plan.writes do
				local scope, key = write.scope, write.key
				if ChangeSet.owners[scope] ~= plan.owner or view.read(scope, key) ~= write.expected then return false end
				local scopeWrites = pending[scope]
				if scopeWrites == nil then
					scopeWrites = {}
					pending[scope] = scopeWrites
				end
				if scopeWrites[key] == nil then table.insert(edits, { scope = scope, key = key }) end
				scopeWrites[key] = { scope = scope, key = key, expected = read.read(scope, key), nextValue = write.nextValue }
			end
		end
		if candidate.events then table.move(candidate.events, 1, #candidate.events, #events + 1, events) end
		return true
	end
	local function finish(): Batch
		local plans: { ChangeSet.Plan } = {}
		local owners: { [ChangeSet.Owner]: { ChangeSet.Write } } = {}
		for _, edit in edits do
			local write = pending[edit.scope][edit.key]
			local owner = ChangeSet.owners[edit.scope]
			local writes = owners[owner]
			if writes == nil then
				writes = {}
				owners[owner] = writes
				local plan: ChangeSet.Plan = { owner = owner, writes = writes }
				table.insert(plans, plan)
			end
			if not Value.equal(write.expected, write.nextValue) then table.insert(writes, write) end
		end
		return { expectedRevision = revision, plans = plans, events = if #events > 0 then events else nil }
	end
	return { view = view, add = add, finish = finish }
end

function Crafting.new(ports: Ports)
	local function authorize(read: Read, context: Context): Code?
		local denied = Building.activeError(context)
		if denied then return denied end
		return Building.bagError(read, context)
	end

	local function checkRecipe(read: Read, context: Context, recipe: Recipe): Code?
		if recipe.blueprintId and (ports.unlocked == nil or not ports.unlocked(read, context, recipe.unlockBossId, recipe.blueprintId)) then
			return "BLOCKED"
		end
		return nil
	end

	local function bench(read: Read, context: Context, station: string): (Building.Facility?, Code?)
		local denied = authorize(read, context)
		if denied then return nil, denied end
		local f = Building.read(read, station)
		if f == nil then return nil, "INVALID_TARGET" end
		denied = ports.building.checkAccess(read, context, station, rules.craft.accessStuds)
		if denied then return nil, denied end
		return f, nil
	end

	local function outputGrant(target: string, output: Output, robotId: string?): Inventory.Grant
		return { kind = "GRANT", to = target, contentId = output.contentId, quantity = output.quantity,
			cost = output.cost, robotId = robotId }
	end

	local function recipeOutput(recipe: Recipe, cost: Materials): Output
		return { contentId = recipe.outputId, quantity = recipe.outputQuantity,
			cost = if definitions[recipe.outputId].form == "INSTALL_ITEM_OR_DEPLOYED" then cost else nil }
	end

	local function planInstant(read: Read, context: Context, recipeId: string): (Batch?, Code?)
		local denied = authorize(read, context)
		if denied then return nil, denied end
		local recipe = recipes[recipeId]
		if recipe == nil or recipe.mode ~= "INSTANT_INVENTORY" then return nil, "INVALID_TARGET" end
		denied = checkRecipe(read, context, recipe)
		if denied then return nil, denied end
		local cost = Building.materials(recipe.materials, 1, 1)
		local grant = outputGrant(BAG, recipeOutput(recipe, cost), nil)
		local planned, err = Inventory.plan(read, { consume({ BAG }, cost), grant }, ports.newId)
		return planned, err
	end

	local function start(read: Read, context: Context, f: Building.Facility, cost: Materials, durationMs: number,
		recipe: Recipe?, repairItem: Inventory.Item?): (Batch?, Code?, string?)
		if Crafting.readJob(read, f.id) then return nil, "STATION_BUSY", nil end
		local powered = Building.workRate(f.definitionId) > 0
		if powered and not Building.powerSettled(read, context) then return nil, "NOT_READY", nil end
		local sources = ports.building.nearbyStorage(read, context, f)
		local ops: { Inventory.Operation } = { consume(sources, cost) }
		if repairItem then
			local input = inputId(f.id)
			if Inventory.readContainer(read, input) == nil then
				local open: Inventory.Open = { kind = "OPEN", containerKind = "JOB_INPUT", containerId = input, ownerRef = f.id, slots = 1 }
				table.insert(ops, open)
			end
			if repairItem.location.kind == "EQUIPMENT" then
				local unequip: Inventory.Operation = { kind = "UNEQUIP", slot = repairItem.location.equipSlot }
				table.insert(ops, unequip)
			end
			local lock: Inventory.Transfer = { kind = "TRANSFER", from = BAG, to = input, itemId = repairItem.itemId, quantity = 1 }
			table.insert(ops, lock)
		end
		local inventory, err = Inventory.plan(read, ops, ports.newId)
		if inventory == nil then return nil, err or "INTERNAL_ERROR", nil end
		local pendingRobotId: string? = nil
		if recipe and definitions[recipe.outputId].form == "ROBOT_PORTABLE_OR_DEPLOYED" then
			local id = ports.newId()
			if not Value.isId(id) or #id > 110 then return nil, "CONFLICT", nil end
			-- The owner planner is side-effect free. Reject unsupported definitions before reserving materials.
			local creation, failure = ports.planCreateRobot(read, id, recipe.outputId)
			if not creation then return nil, failure or "NOT_READY", nil end
			pendingRobotId = id
		end
		local job: Job = { pendingRobotId = pendingRobotId, jobId = "job:" .. (read.revision() + 1), stationId = f.id,
			recipeId = if recipe then recipe.id else nil,
			recipeVersion = if recipe then Runtime.recipes.definitionVersion else Runtime.repair.definitionVersion,
			status = if powered then "WAIT_POWER" else "RUNNING", remainingActiveMs = durationMs,
			startedAtMs = context.activeTimeMs, processedAtMs = context.activeTimeMs,
			consumed = cost, consumedFrom = origins(read, sources, cost),
			output = if recipe then recipeOutput(recipe, cost) else nil,
			repairItemId = if repairItem then repairItem.itemId else nil }
		return batch(read, { jobWrite(read, f.id, job) }, inventory), nil, job.jobId
	end

	local function planStart(read: Read, context: Context, station: string, recipeId: string): (Batch?, Code?, string?)
		local f, denied = bench(read, context, station)
		if f == nil then return nil, denied, nil end
		local recipe = recipes[recipeId]
		if recipe == nil or recipe.mode ~= "TIMED_STATION" or recipe.stationTypeId ~= f.definitionId then
			return nil, "INVALID_TARGET", nil
		end
		denied = checkRecipe(read, context, recipe)
		if denied then return nil, denied, nil end
		return start(read, context, f, Building.materials(recipe.materials, 1, 1), recipe.durationMs, recipe, nil)
	end

	local function planStartRepair(read: Read, context: Context, station: string, itemId: string): (Batch?, Code?, string?)
		local f, denied = bench(read, context, station)
		if f == nil then return nil, denied, nil end
		local item = Inventory.readItem(read, itemId)
		local repair = if item then repairs[item.contentId] else nil
		if item == nil or repair == nil or repair.stationTypeId ~= f.definitionId or item.durability == nil
			or not (item.location.kind == "EQUIPMENT" or (item.location.kind == "CONTAINER" and item.location.containerId == BAG)) then
			return nil, "INVALID_TARGET", nil
		end
		local missing = repair.maxValue - item.durability
		if missing <= 0 then return nil, "INVALID_STATE", nil end
		local cost = Building.materials(repair.fullLossMaterials, missing, repair.maxValue)
		local ms = math.max(Runtime.repair.normalBenchMinMs,
			1000 * math.ceil(repair.fullLossDurationMs * missing / (repair.maxValue * 1000)))
		return start(read, context, f, cost, ms, nil, item)
	end

	local function completion(read: Read, job: Job, effects: typeof(compose(nil :: never))): (Code?, boolean?)
		local outputContainer = outputId(job.stationId)
		local ops: { Inventory.Operation } = {}
		if Inventory.readContainer(read, outputContainer) == nil then
			local open: Inventory.Open = { kind = "OPEN", containerKind = "JOB_OUTPUT", containerId = outputContainer,
				ownerRef = job.stationId, slots = outputSlots }
			table.insert(ops, open)
		end
		if job.output then
			local def = definitions[job.output.contentId]
			local robotId: string? = nil
			if def.form == "ROBOT_PORTABLE_OR_DEPLOYED" then
				robotId = job.pendingRobotId or ports.newId()
				if not Value.isId(robotId) or #robotId > 110 then return "CONFLICT", nil end
				local plan, denied = ports.planCreateRobot(read, robotId, job.output.contentId)
				if plan == nil then
					-- A saved job can outlive its owner adapter. Keep it claim-free and refundable
					-- while the shared power clock and unrelated stations continue advancing.
					if denied == nil or denied == "INVALID_TARGET" or denied == "NOT_READY" then return nil, true end
					return denied, nil
				end
				if not effects.add(plan) then return "CONFLICT", nil end
			end
			table.insert(ops, outputGrant(outputContainer, job.output, robotId))
		else
			local repaired = assert(job.repairItemId)
			local restore: Inventory.Operation = { kind = ("RESTORE" :: "RESTORE"), itemId = repaired }
			local move: Inventory.Transfer = { kind = "TRANSFER", from = inputId(job.stationId), to = outputContainer,
				itemId = repaired, quantity = 1 }
			table.insert(ops, restore)
			table.insert(ops, move)
		end
		local inventory, err = Inventory.plan(read, ops, ports.newId)
		if inventory == nil then return err or "INTERNAL_ERROR", nil end
		return if effects.add(inventory) then nil else "CONFLICT", nil
	end

	local function advance(effects: typeof(compose(nil :: never)), job: Job, throughMs: number, workedMs: number): Code?
		if workedMs < 0 or workedMs > throughMs - job.processedAtMs then return "INVALID_STATE" end
		local updated = table.clone(job)
		updated.processedAtMs = throughMs
		updated.remainingActiveMs = math.max(0, job.remainingActiveMs - workedMs)
		if updated.remainingActiveMs == 0 then
			local err, waitingForOwner = completion(effects.view, job, effects)
			if err then return err end
			updated.status = if waitingForOwner then "RUNNING" else "READY"
		else
			updated.status = if workedMs > 0 then "RUNNING" else "WAIT_POWER"
		end
		return if effects.add(batch(effects.view, { jobWrite(effects.view, job.stationId, updated) }, nil)) then nil else "CONFLICT"
	end

	local function planStep(read: Read, context: Context, station: string): (Batch?, Code?)
		local denied = Building.activeError(context)
		if denied then return nil, denied end
		local job, f = Crafting.readJob(read, station), Building.read(read, station)
		if job == nil or job.status == "READY" or f == nil or Building.workRate(f.definitionId) > 0 then return nil, nil end
		local elapsed = context.activeTimeMs - job.processedAtMs
		if elapsed <= 0 then return nil, nil end
		local combined = compose(read)
		local err = advance(combined, job, context.activeTimeMs, elapsed)
		if err then return nil, err end
		return combined.finish(), nil
	end

	-- Commit the C Power batch and the work it actually supplied at the same revision.
	local function planPowerSlice(read: Read, context: Context, power: Batch, supply: Supply?): (Batch?, Code?)
		local denied = Building.activeError(context)
		if denied then return nil, denied end
		local combined = compose(read)
		if not combined.add(power) then return nil, "CONFLICT" end
		if supply == nil then
			if read.read("power", "lastActiveMs") ~= nil or not Building.powerSettled(combined.view, context) then
				return nil, "INVALID_STATE"
			end
			return combined.finish(), nil
		end
		local lo, hi = supply.fromActiveMs, supply.throughActiveMs
		if not Value.integer(hi, lo + 1, context.activeTimeMs) or read.read("power", "lastActiveMs") ~= lo
			or combined.view.read("power", "lastActiveMs") ~= hi then return nil, "CONFLICT" end
		for _, station in Building.ids(read) do
			local f, job = assert(Building.read(read, station)), Crafting.readJob(read, station)
			if job and job.status ~= "READY" and Building.workRate(f.definitionId) > 0 and job.startedAtMs < hi then
				if job.processedAtMs ~= math.max(job.startedAtMs, lo) then return nil, "CONFLICT" end
				local grant = supply.consumption[station]
				local powered = if grant then grant.poweredMs else 0
				if not Value.integer(powered, 0, math.min(job.remainingActiveMs, hi - job.processedAtMs)) then
					return nil, "INVALID_STATE"
				end
				local err = advance(combined, job, hi, powered)
				if err then return nil, err end
			end
		end
		return combined.finish(), nil
	end

	local function planCancel(read: Read, context: Context, station: string, id: string): (Batch?, Code?)
		local f, denied = bench(read, context, station)
		if f == nil then return nil, denied end
		local job = Crafting.readJob(read, station)
		if job == nil or job.jobId ~= id then return nil, "INVALID_TARGET" end
		if job.status == "READY" then return nil, "INVALID_STATE" end
		if Building.workRate(f.definitionId) > 0 and not Building.powerSettled(read, context) then return nil, "NOT_READY" end
		local ops: { Inventory.Operation } = {}
		for contentId, quantity in job.consumed do
			local grant: Inventory.Grant = { kind = "GRANT", to = BAG, contentId = contentId, quantity = quantity }
			table.insert(ops, grant)
		end
		if job.repairItemId then
			local move: Inventory.Transfer = { kind = "TRANSFER", from = inputId(station), to = BAG,
				itemId = job.repairItemId, quantity = 1 }
			table.insert(ops, move)
		end
		local inventory, err = Inventory.plan(read, ops, ports.newId)
		if inventory == nil then return nil, err or "INTERNAL_ERROR" end
		return batch(read, { jobWrite(read, station, nil) }, inventory), nil
	end

	local function planClaim(read: Read, context: Context, station: string, id: string): (Batch?, Code?, Inventory.Outcome?)
		local f, denied = bench(read, context, station)
		if f == nil then return nil, denied, nil end
		local job = Crafting.readJob(read, station)
		if job == nil or job.jobId ~= id then return nil, "INVALID_TARGET", nil end
		if job.status ~= "READY" then return nil, "INVALID_STATE", nil end
		local op: Inventory.Operation = { kind = "TAKE_ALL", from = outputId(station), to = BAG }
		local inventory, err, outcome = Inventory.plan(read, { op }, ports.newId)
		if inventory == nil or outcome == nil then return nil, err or "INTERNAL_ERROR", nil end
		local result = if outcome.remainingQuantity == 0 then batch(read, { jobWrite(read, station, nil) }, inventory) else inventory
		if outcome.acceptedQuantity > 0 and not job.repairItemId and job.output then
			local content=job.output.contentId
			Journal.add(read,result,"lifetimeCrafts",outcome.acceptedQuantity)
			if string.sub(content,1,4)=="BOT-" then Journal.add(read,result,"lifetimeRobotsClaimed",outcome.acceptedQuantity) end
			if content=="BOSS-03" or content=="BOSS-04" or content=="BOT-05" or content=="BOT-06" then
				Journal.add(read,result,"specialCraftFirstClaim:"..content,1)
			end
		end
		return result, nil, outcome
	end

	local function planCommand(context: Context, command: Protocol.Command, read: Read): Router.Decision
		local result: Batch?, denied: Code?, id: string?, outcome: Inventory.Outcome?
		if command.command == "Craft.Instant" then
			result, denied = planInstant(read, context, command.payload.recipeId)
			if result then Journal.add(read,result,"lifetimeCrafts",1) end
		elseif command.command == "Craft.Start" then
			result, denied, id = planStart(read, context, command.payload.stationId, command.payload.recipeId)
		elseif command.command == "Craft.StartRepair" then
			result, denied, id = planStartRepair(read, context, command.payload.stationId, command.payload.itemId)
		elseif command.command == "Craft.Cancel" then
			result, denied = planCancel(read, context, command.payload.stationId, command.payload.jobId)
		elseif command.command == "Craft.Claim" then
			result, denied, outcome = planClaim(read, context, command.payload.stationId, command.payload.jobId)
		else
			return { kind = "REJECT", code = "BAD_REQUEST" }
		end
		if result == nil then return { kind = "REJECT", code = denied or "INTERNAL_ERROR" } end
		local public: Protocol.PublicResult? = if outcome then {
			acceptedQuantity = outcome.acceptedQuantity, remainingQuantity = outcome.remainingQuantity,
		} elseif id then { jobId = id } else nil
		return { kind = "WRITE", batch = result, result = public, partial = outcome ~= nil and outcome.remainingQuantity > 0 }
	end

	return table.freeze({
		planCommand = planCommand, planInstant = planInstant, planStart = planStart, planStartRepair = planStartRepair,
		planStep = planStep, planPowerSlice = planPowerSlice, planCancel = planCancel, planClaim = planClaim,
	})
end

return table.freeze(Crafting)
