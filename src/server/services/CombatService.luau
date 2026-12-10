--!strict

local Runtime = require("../config/RuntimeData")
local ChangeSet = require("../state/ChangeSet")
local Coordinator = require("../state/Coordinator")
local Router = require("../network/CommandRouter")
local ServerState = require("../state/ServerState")
local Inventory = require("./InventoryService")
local Player = require("./PlayerService")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local State = require("@game/ReplicatedStorage/Shared/types/State")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

type Point = State.Position
type Code = Protocol.Code
type Context = ServerState.CommandContext
type ReadPort = Coordinator.ReadPort
type Batch = ChangeSet.Batch
type Intent = Protocol.ActionIntent
type CrossIntent = "HARVEST" | "EXPLORE" | "REPAIR"

export type Trace = { read origin: Point, read direction: Point, read rangeStuds: number }
export type Target = { read id: string, read center: Point, read radiusStuds: number }
export type Hit = { read targetId: string, read damage: number }
export type Interaction = {
	read intent: CrossIntent, read targetId: string?, read itemId: string?,
	read stage: "BEGIN" | "TICK",
}
export type InteractionPort = (Context, ReadPort, Interaction) -> (Batch?, Code?, number?)
export type Ports = {
	read enemy: {
		read candidates: (ReadPort, Trace) -> { Target },
		read planDamage: (ReadPort, { Hit }) -> (Batch?, Code?),
	},
	read obstruction: (Trace) -> number?,
	read resource: InteractionPort?,
	read building: InteractionPort?,
}

type Weapon = {
	damage: number?, damagePerProjectile: number?, intervalMs: number, rangeStuds: number,
	maxTargets: number?, ammoId: string?, magazineCapacity: number?, reloadMs: number?, projectilesPerShot: number?,
}
type Stats = { combat: Weapon?, useMs: number?, hpRestore: number?, hungerRestore: number? }
type Fence = { runId: string, nonce: string, leaseId: string, epoch: number, phaseRevision: number }
type Selection = { slot: number, ref: string?, lastHit: number }
type Action = {
	fence: Fence, selection: Selection, intent: Intent, token: string, expiresAt: number, nextAt: number,
	targetId: string?, itemId: string?,
}
type Reload = { fence: Fence, selection: Selection, itemId: string, finishAt: number, suspended: boolean? }
type CombatState = { action: Action?, reload: Reload?, nextAttackAt: number }
type BatchResult = { batch: Batch?, code: Code?, token: string? }

local combatRules = Runtime.rules.combat
local KEEPALIVE_TIMEOUT_MS = 1500 -- Initial technical candidate in contract 104.
local definitions: { [string]: Stats } = {}
for _, definition in Runtime.content.definitions do
	definitions[definition.id] = (definition.stats :: unknown) :: Stats
end

local Combat = {}

local function readState(read: ReadPort): CombatState
	local state = (read.read("actions", "combat") :: unknown) :: CombatState?
	return if state then table.clone(state) else { nextAttackAt = 0 }
end

local function fence(context: Context): Fence
	return { runId = context.runId, nonce = context.sessionNonce, leaseId = context.leaseId,
		epoch = context.leaseEpoch, phaseRevision = context.phaseRevision }
end

local function fenced(saved: Fence, context: Context): boolean
	return saved.runId == context.runId and saved.nonce == context.sessionNonce and saved.leaseId == context.leaseId
		and saved.epoch == context.leaseEpoch and saved.phaseRevision == context.phaseRevision
end

local function selection(read: ReadPort, player: ServerState.PlayerState): Selection
	return { slot = player.selectedSlot, ref = Inventory.readQuickslot(read, player.selectedSlot),
		lastHit = (read.read("player", "lastHit") :: number?) or 0 }
end

local function sameSelection(a: Selection, b: Selection): boolean
	return a.slot == b.slot and a.ref == b.ref and a.lastHit == b.lastHit
end

local function weapon(read: ReadPort, id: string?): (Inventory.Item?, Weapon?, Code?)
	local item = Inventory.selectedItem(read)
	if not item then return nil, nil, "EMPTY_QUICKSLOT" end
	if id ~= nil and item.itemId ~= id then return nil, nil, "INVALID_TARGET" end
	local stats = definitions[item.contentId].combat
	if not stats or not Inventory.activeHand(read) then return nil, nil, "WRONG_EQUIPMENT" end
	if item.durability == nil or item.durability <= 0 then return nil, nil, "DURABILITY_ZERO" end
	return item, stats, nil
end

local function heldAction(state: CombatState, context: Context, selected: Selection): Action?
	local action = state.action
	if not action or not fenced(action.fence, context) or not sameSelection(action.selection, selected)
		or context.activeTimeMs >= action.expiresAt then return nil end
	return action
end

local function reloadWeapon(reload: Reload, read: ReadPort, selected: Selection): (Inventory.Item?, Weapon?)
	if not sameSelection(reload.selection, selected) then return nil, nil end
	local item, stats = weapon(read, reload.itemId)
	return item, stats
end

local function heldReload(state: CombatState, context: Context, read: ReadPort, selected: Selection): Reload?
	local reload = state.reload
	if not reload or reload.suspended or not fenced(reload.fence, context) or not reloadWeapon(reload, read, selected) then
		return nil
	end
	return reload
end

local function compose(read: ReadPort, state: CombatState, effects: { Batch }): Batch
	local revision = read.revision()
	local before = read.read("actions", "combat")
	local value = (state :: unknown) :: Value.Data
	local plans: { ChangeSet.Plan } = {}
	local events: { ChangeSet.Event } = {}
	if not Value.equal(before, value) then
		local plan: ChangeSet.Plan = { owner = "Combat", writes = {
			{ scope = "actions", key = "combat", expected = before, nextValue = value },
		} }
		table.insert(plans, plan)
	end
	for _, effect in effects do
		assert(effect.expectedRevision == revision and effect.operationId == nil, "action effect must use the current revision")
		table.move(effect.plans, 1, #effect.plans, #plans + 1, plans)
		if effect.events then table.move(effect.events, 1, #effect.events, #events + 1, events) end
	end
	return { expectedRevision = revision, plans = plans, events = events }
end

local function changed(read: ReadPort, state: CombatState, effects: { Batch }, token: string?): BatchResult
	local batch = compose(read, state, effects)
	return { batch = if #batch.plans == 0 then nil else batch, token = token }
end

local function inventory(read: ReadPort, operations: { Inventory.Operation }): (Batch?, Code?)
	local batch, failure = Inventory.plan(read, operations, function() error("combat costs do not allocate items") end)
	return batch, failure
end

local function availableAmmo(read: ReadPort, ammoId: string): number
	local bag = Inventory.readContainer(read, Player.bagId)
	if not bag then return 0 end
	local total = 0
	for _, id in bag.orderedSlotItemRefs do
		local item = Inventory.readItem(read, id)
		if item and item.contentId == ammoId then total += item.quantity end
	end
	return total
end

local function startReload(
	context: Context, read: ReadPort, selected: Selection, item: Inventory.Item, stats: Weapon
): (Reload?, Code?)
	local ammoId, capacity, duration = stats.ammoId, stats.magazineCapacity, stats.reloadMs
	if not ammoId or not capacity or not duration or item.loadedAmmo == nil then return nil, "INVALID_TARGET" end
	if item.loadedAmmo >= capacity then return nil, "INVALID_STATE" end
	if availableAmmo(read, ammoId) == 0 then return nil, "INSUFFICIENT_ITEMS" end
	return { fence = fence(context), selection = selected, itemId = item.itemId, finishAt = context.activeTimeMs + duration }, nil
end

local function completeReload(read: ReadPort, reload: Reload, selected: Selection): Batch?
	local item, stats = reloadWeapon(reload, read, selected)
	if not item or not stats or not stats.ammoId or not stats.magazineCapacity then return nil end
	local rounds = math.min(stats.magazineCapacity - (item.loadedAmmo or 0), availableAmmo(read, stats.ammoId))
	if rounds <= 0 then return nil end
	return (inventory(read, { { kind = "RELOAD", itemId = item.itemId, rounds = rounds } }))
end

local function contact(trace: Trace, target: Target): number?
	local dx, dy, dz = target.center[1] - trace.origin[1], target.center[2] - trace.origin[2], target.center[3] - trace.origin[3]
	local projection = dx * trace.direction[1] + dz * trace.direction[3]
	local radius = target.radiusStuds
	if projection <= 0 or not Value.finite(radius) or radius <= 0 then return nil end
	local remaining = radius * radius - (dx * dx + dy * dy + dz * dz - projection * projection)
	if not Value.finite(remaining) or remaining < 0 then return nil end
	local distance = math.max(0, projection - math.sqrt(remaining))
	return if distance <= trace.rangeStuds then distance else nil
end

local function contacts(ports: Ports, read: ReadPort, trace: Trace, sweep: boolean): ({ string }, boolean)
	local wall = if sweep then nil else ports.obstruction(trace)
	local ranked: { [string]: number } = {}
	local obstructed = false
	for _, target in ports.enemy.candidates(read, trace) do
		local distance: number?
		local barrier = wall
		if sweep then
			local x, y, z = target.center[1] - trace.origin[1], target.center[2] - trace.origin[2], target.center[3] - trace.origin[3]
			local length = math.sqrt(x*x + y*y + z*z)
			if not Value.finite(length) or not Value.finite(target.radiusStuds) or target.radiusStuds <= 0 then continue end
			if length <= 0 or x * trace.direction[1] + z * trace.direction[3] <= 0 then continue end
			distance = math.max(0, length - target.radiusStuds)
			if distance > trace.rangeStuds then continue end
			barrier = ports.obstruction({ origin = trace.origin, direction = { x/length, y/length, z/length }, rangeStuds = length })
		else
			distance = contact(trace, target)
		end
		if distance ~= nil and (barrier == nil or distance < barrier) then
			ranked[target.id] = math.min(ranked[target.id] or math.huge, distance)
		elseif distance ~= nil then
			obstructed = true
		end
	end
	local ids: { string } = {}
	for id in ranked do table.insert(ids, id) end
	table.sort(ids, function(a, b)
		if ranked[a] == ranked[b] then return a < b end
		return ranked[a] < ranked[b]
	end)
	return ids, obstructed
end

-- Local collision sampling candidate. The server fixes each ray to the accepted facing.
local SHOTGUN_HALF_ANGLE = math.rad(8)
local function traceAttack(ports: Ports, read: ReadPort, player: ServerState.PlayerState, stats: Weapon): ({ Hit }?, Code?)
	local pellets = stats.projectilesPerShot or 1
	local hits: { Hit } = {}
	local hitIndex: { [string]: number } = {}
	local blocked = false
	for pellet = 1, pellets do
		local offset = if pellets == 1 then 0 else SHOTGUN_HALF_ANGLE * (2 * (pellet - 1) / (pellets - 1) - 1)
		local facing = player.facing + offset
		local trace: Trace = { origin = player.position, direction = { math.sin(facing), 0, -math.cos(facing) }, rangeStuds = stats.rangeStuds }
		local targets, obstructed = contacts(ports, read, trace, (stats.maxTargets or 1) > 1)
		blocked = blocked or obstructed
		for index = 1, math.min(#targets, stats.maxTargets or 1) do
			local id = targets[index]
			local amount = assert(stats.damage or stats.damagePerProjectile)
			local existing = hitIndex[id]
			if existing then
				hits[existing] = { targetId = id, damage = hits[existing].damage + amount }
			else
				table.insert(hits, { targetId = id, damage = amount })
				hitIndex[id] = #hits
			end
		end
	end
	if #hits == 0 and stats.ammoId == nil then return nil, if blocked then "BLOCKED" else "INVALID_TARGET" end
	return hits, nil
end

local function attack(
	ports: Ports, context: Context, read: ReadPort, player: ServerState.PlayerState,
	state: CombatState, action: Action
): ({ Batch }?, Code?)
	local now = context.activeTimeMs
	if now < player.reviveImmunityUntilActiveMs then return nil, "BLOCKED" end
	if now < state.nextAttackAt then return nil, "COOLDOWN" end
	local item, stats, denied = weapon(read, action.itemId)
	if not item or not stats then return nil, denied end
	local hits, invalid = traceAttack(ports, read, player, stats)
	if not hits then return nil, invalid end

	local ranged = stats.ammoId ~= nil
	if ranged and item.loadedAmmo == 0 then
		local reload, code = startReload(context, read, action.selection, item, stats)
		if not reload then return nil, if code == "INSUFFICIENT_ITEMS" then "AMMO_EMPTY" else code end
		state.reload = reload
		return {}, nil
	end
	local operations: { Inventory.Operation } = {}
	if ranged then
		-- FIRE checks the durability the weapon had at the start of the shot.
		local shot: Inventory.Operation = { kind = "FIRE", itemId = item.itemId, rounds = 1 }
		table.insert(operations, shot)
	end
	local wear: Inventory.Operation = { kind = "WEAR", itemId = item.itemId,
		by = if ranged then combatRules.rangedDurabilityPerShot else combatRules.meleeDurabilityPerAttackWithAnyValidHit }
	table.insert(operations, wear)
	local cost, failure = inventory(read, operations)
	if not cost then return nil, failure or "INTERNAL_ERROR" end
	local effects: { Batch } = { cost }
	if #hits > 0 then
		local damage, err = ports.enemy.planDamage(read, hits)
		if not damage then return nil, err or "INVALID_TARGET" end
		table.insert(effects, damage)
	end
	local event: ChangeSet.Event = { id = "player-attack:" .. (read.revision() + 1), kind = "PLAYER_ATTACK" }
	cost.events = { event }
	state.nextAttackAt = now + stats.intervalMs
	action.nextAt = state.nextAttackAt
	if ranged and item.loadedAmmo == 1 and (item.durability or 0) > combatRules.rangedDurabilityPerShot then
		local empty = table.clone(item)
		empty.loadedAmmo = 0
		state.reload = startReload(context, read, action.selection, empty, stats)
	end
	return effects, nil
end

local function consumable(read: ReadPort, id: string?): (Inventory.Item?, Stats?)
	local item = if id then Inventory.readItem(read, id) else nil
	if not item or item.location.kind ~= "CONTAINER" or item.location.containerId ~= Player.bagId then return nil, nil end
	local stats = definitions[item.contentId]
	if stats.useMs == nil or (stats.hpRestore == nil and stats.hungerRestore == nil) then return nil, nil end
	return item, stats
end

local function use(context: Context, read: ReadPort, action: Action): { Batch }?
	local item, stats = consumable(read, action.itemId)
	if not item or not stats then return nil end
	local recover = Player.planRecovery(read, context, stats.hpRestore or 0, stats.hungerRestore or 0)
	if not recover then return nil end
	local cost = inventory(read, { { kind = "CONSUME_ITEM", from = Player.bagId, itemId = item.itemId, quantity = 1 } })
	if not cost then return nil end
	table.insert(cost.plans, recover)
	cost.events = { { id = "player-use:" .. (read.revision() + 1), kind = "PLAYER_USED_CONSUMABLE" } }
	return { cost }
end

local function interaction(
	ports: Ports, context: Context, read: ReadPort, action: Action, stage: "BEGIN" | "TICK"
): (Batch?, Code?, number?)
	local intent = action.intent
	if intent == "ATTACK" or intent == "USE" then return nil, "BAD_REQUEST", nil end
	local port = if intent == "HARVEST" then ports.resource else ports.building
	if not port then return nil, "NOT_READY", nil end
	if action.itemId and Inventory.activeHand(read) == nil then return nil, "INVALID_TARGET", nil end
	local effect, denied, nextAt = port(context, read, { intent = intent, targetId = action.targetId,
		itemId = action.itemId, stage = stage })
	if nextAt ~= nil and (not Value.finite(nextAt) or nextAt <= context.activeTimeMs) then
		return nil, "INTERNAL_ERROR", nil
	end
	return effect, denied, nextAt
end

local function begin(
	ports: Ports, context: Context, read: ReadPort, player: ServerState.PlayerState,
	payload: { intent: Intent, targetId: string?, itemId: string? }
): BatchResult
	local selected = selection(read, player)
	local state = readState(read)
	state.reload = heldReload(state, context, read, selected)
	if heldAction(state, context, selected) or state.reload then return { code = "INVALID_STATE" } end
	local now = context.activeTimeMs
	local action: Action = { fence = fence(context), selection = selected, intent = payload.intent,
		token = "action:" .. context.phaseRevision .. ":" .. (read.revision() + 1),
		expiresAt = now + KEEPALIVE_TIMEOUT_MS, nextAt = now, targetId = payload.targetId, itemId = payload.itemId }
	state.action = action
	local effects: { Batch } = {}
	if payload.intent == "ATTACK" then
		if payload.targetId then return { code = "BAD_REQUEST" } end
		local item, _, denied = weapon(read, payload.itemId)
		if not item then return { code = denied } end
		action.itemId = item.itemId
		local output, failure = attack(ports, context, read, player, state, action)
		if not output then return { code = failure } end
		effects = output
	elseif payload.intent == "USE" then
		if payload.targetId then return { code = "INVALID_TARGET" } end
		local item, stats = consumable(read, payload.itemId or selected.ref)
		if not item or not stats or not stats.useMs then return { code = "INVALID_TARGET" } end
		if not Player.planRecovery(read, context, stats.hpRestore or 0, stats.hungerRestore or 0) then
			return { code = "INVALID_STATE" }
		end
		action.itemId = item.itemId
		action.nextAt = now + stats.useMs
	else
		local hand = Inventory.activeHand(read)
		if payload.itemId and (not hand or hand.itemId ~= payload.itemId) then return { code = "INVALID_TARGET" } end
		action.itemId = if hand then hand.itemId else nil
		local effect, denied, nextAt = interaction(ports, context, read, action, "BEGIN")
		if denied or (not effect and not nextAt) then return { code = denied or "INVALID_TARGET" } end
		if effect then table.insert(effects, effect) end
		if nextAt then action.nextAt = nextAt else state.action = nil end
	end
	return changed(read, state, effects, if state.action then action.token else nil)
end

local function command(ports: Ports, context: Context, request: Protocol.Command, read: ReadPort): BatchResult
	if context.phase ~= "ACTIVE" then return { code = "NOT_READY" } end
	local player = Player.read(read)
	if not player or player.hp <= 0 then return { code = "INVALID_STATE" } end
	if request.command == "Action.Begin" then return begin(ports, context, read, player, request.payload) end
	local selected, state = selection(read, player), readState(read)
	local action = heldAction(state, context, selected)
	if request.command == "Action.KeepAlive" then
		if not action or action.token ~= request.payload.actionToken then return { code = "INVALID_TARGET" } end
		local kept = table.clone(action)
		kept.expiresAt = context.activeTimeMs + KEEPALIVE_TIMEOUT_MS
		state.action = kept
	elseif request.command == "Action.End" then
		if not action or action.token ~= request.payload.actionToken then return { code = "INVALID_TARGET" } end
		state.action = nil
	elseif request.command == "Combat.Reload" then
		if heldReload(state, context, read, selected) then return { code = "INVALID_STATE" } end
		local item, stats, code = weapon(read, request.payload.weaponItemId)
		if not item or not stats then return { code = code } end
		local reload, denied = startReload(context, read, selected, item, stats)
		if not reload then return { code = denied } end
		state.reload = reload
		state.action = nil
	else
		return { code = "BAD_REQUEST" }
	end
	return changed(read, state, {}, nil)
end

function Combat.planners(ports: Ports): { [string]: Router.Planner }
	local function plan(context: Context, request: Protocol.Command, read: ReadPort): Router.Decision
		local result = command(ports, context, request, read)
		if result.code then return { kind = "REJECT", code = result.code } end
		if not result.batch then return { kind = "READ" } end
		return { kind = "WRITE", batch = result.batch, result = if result.token then { actionToken = result.token } else nil }
	end
	return { ["Action.Begin"] = plan, ["Action.KeepAlive"] = plan, ["Action.End"] = plan, ["Combat.Reload"] = plan }
end

function Combat.planStep(ports: Ports, world: Player.Authority, context: Context): (Batch?, Code?)
	local denied = Player.check(world, context)
	if denied then return nil, denied end
	local player = Player.read(world)
	if not player or player.hp <= 0 then return nil, "INVALID_STATE" end
	if world.read("actions", "combat") == nil then return nil, nil end
	local revision = world.revision()
	local state, selected = readState(world), selection(world, player)
	local action = heldAction(state, context, selected)
	local reload = heldReload(state, context, world, selected)
	state.action = action
	if not (state.reload and state.reload.suspended) then state.reload = reload end
	local effects: { Batch } = {}
	if reload and context.activeTimeMs >= reload.finishAt then
		local completion = completeReload(world, reload, selected)
		if completion then table.insert(effects, completion) end
		state.reload = nil
	elseif not reload and action and context.activeTimeMs >= action.nextAt then
		local current = table.clone(action)
		if action.intent == "ATTACK" then
			local output, failure = attack(ports, context, world, player, state, current)
			if output then effects = output end
			state.action = if output or failure == "COOLDOWN" then current else nil
		elseif action.intent == "USE" then
			effects = use(context, world, action) or {}
			state.action = nil
		else
			local effect, failure, nextAt = interaction(ports, context, world, action, "TICK")
			if not failure and effect then table.insert(effects, effect) end
			state.action = nil
			if not failure and nextAt then
				current.nextAt = nextAt
				state.action = current
			end
		end
	end
	local stale = Player.check(world, context)
	if stale then return nil, stale end
	if world.revision() ~= revision then return nil, "CONFLICT" end
	return changed(world, state, effects, nil).batch, nil
end

function Combat.isReloading(read: ReadPort, context: Context): boolean
	local player = Player.read(read)
	return player ~= nil and heldReload(readState(read),context,read,selection(read,player)) ~= nil
end

function Combat.isRepairHeld(read: ReadPort, context: Context): boolean
	local player = Player.read(read)
	if not player then return false end
	local action = heldAction(readState(read), context, selection(read, player))
	return action ~= nil and action.intent == "REPAIR"
end

function Combat.movementSpeed(world: Player.Authority, context: Context): number
	local speed = Player.speed(world, context)
	local player = Player.read(world)
	if player and not combatRules.reloadMoveAllowed and heldReload(readState(world), context, world, selection(world, player)) then
		return 0
	end
	return speed
end

-- Compose this with a selection or equipment change at the existing command boundary.
function Combat.planInterrupt(read: ReadPort): Batch?
	local state = readState(read)
	if state.action == nil and state.reload == nil then return nil end
	state.action, state.reload = nil, nil
	return changed(read, state, {}, nil).batch
end

-- A graceful close may save a valid remaining reload; an ordinary autosave cannot authorize a later session to resume it.
function Combat.planSuspendReload(world: Player.Authority, context: Context): (Batch?, Code?)
	local denied = Player.check(world, context)
	if denied then return nil, denied end
	local player = Player.read(world)
	if not player then return nil, "INVALID_STATE" end
	local state = readState(world)
	local selected = selection(world, player)
	local reload = heldReload(state, context, world, selected)
	state.action, state.reload = nil, nil
	local effects: { Batch } = {}
	if reload then
		local remaining = reload.finishAt - context.activeTimeMs
		if remaining > 0 then
			local suspended = table.clone(reload)
			suspended.finishAt = remaining
			suspended.suspended = true
			state.reload = suspended
		else
			local completion = completeReload(world, reload, selected)
			if completion then table.insert(effects, completion) end
		end
	end
	return changed(world, state, effects, nil).batch, nil
end

function Combat.planResumeReload(world: Player.Authority, context: Context): (Batch?, Code?)
	local denied = Player.check(world, context)
	if denied then return nil, denied end
	local player, state = Player.read(world), readState(world)
	local reload = state.reload
	if not player or not reload or not reload.suspended then return nil, nil end
	if context.sessionNonce == reload.fence.nonce then return nil, "INVALID_STATE" end
	state.reload = nil
	local selected = selection(world, player)
	local item, stats = reloadWeapon(reload, world, selected)
	if item and stats and stats.ammoId and availableAmmo(world, stats.ammoId) > 0
		and reload.fence.runId == context.runId and player.hp > 0
		and context.activeTimeMs >= player.reviveImmunityUntilActiveMs then
		state.reload = { fence = fence(context), selection = selected, itemId = item.itemId,
			finishAt = context.activeTimeMs + reload.finishAt }
	end
	return changed(world, state, {}, nil).batch, nil
end

return table.freeze(Combat)
