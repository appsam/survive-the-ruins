--!strict

local Runtime = require("../config/RuntimeData")
local ChangeSet = require("../state/ChangeSet")
local Coordinator = require("../state/Coordinator")
local ServerState = require("../state/ServerState")
local Inventory = require("./InventoryService")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

type Context = ServerState.CommandContext
type ReadPort = Coordinator.ReadPort
type Code = Protocol.Code
type ItemStats = { damageReduction: number?, speedBonus: number? }
type Survival = { nextHungerAt: number, nextStarvationAt: number?, immunityUntil: number }

export type Authority = ReadPort & {
	read context: () -> Context,
	read checkAuthority: (Context) -> Code?,
}

export type DeathPlan = {
	read context: Context, read revision: number, read cause: string, read effects: ChangeSet.Batch?,
}
export type Damage = { read id: string, read cause: string, read amount: number, read revision: number }
export type Plan = { kind: "CHANGE", batch: ChangeSet.Batch } | { kind: "DEATH", death: DeathPlan }

local rules = Runtime.rules
local inventoryBag = Inventory.openBag(1).containerId
local equipmentStats: { [string]: ItemStats } = {}
for _, definition in Runtime.content.definitions do
	if definition.category == "ARMOR" or definition.category == "SHOE" then
		equipmentStats[definition.id] = (definition.stats :: unknown) :: ItemStats
	end
end

local Player = {}
Player.bagId = inventoryBag

function Player.read(read: ReadPort): ServerState.PlayerState?
	return (read.read("player", "state") :: unknown) :: ServerState.PlayerState?
end

function Player.check(world: Authority, context: Context): Code?
	local denied = world.checkAuthority(context)
	if denied then return denied end
	if context.phase ~= "ACTIVE" then
		if context.phase == "PAUSED_STORAGE" then return "STORAGE_UNAVAILABLE" end
		return if context.phase == "DEAD_PENDING" then "DEAD_PENDING" else "NOT_READY"
	end
	if world.context().activeTimeMs ~= context.activeTimeMs then return "CONFLICT" end
	return world.checkAuthority(context)
end

local function equipped(read: ReadPort, slot: "ARMOR" | "SHOE"): Inventory.Item?
	local id = Inventory.readEquipment(read, slot)
	return if id then Inventory.readItem(read, id) else nil
end

function Player.speed(world: Authority, context: Context): number
	local state = Player.read(world)
	if state == nil or Player.check(world, context) then return 0 end
	local shoe = equipped(world, "SHOE")
	local stats = if shoe then equipmentStats[shoe.contentId] else nil
	local speed = rules.world.initialSpeedStudsPerSec * (1 + (if stats then stats.speedBonus or 0 else 0))
	return speed * (if state.hunger == 0 then rules.hunger.starvationSpeedMultiplier else 1)
end

local function playerWrite(read: ReadPort, state: ServerState.PlayerState): ChangeSet.Write
	return { scope = "player", key = "state", expected = read.read("player", "state"),
		nextValue = (state :: unknown) :: Value.Data }
end

local function death(context: Context, revision: number, cause: string, effects: ChangeSet.Batch?): Plan
	local planned: DeathPlan = { context = context, revision = revision, cause = cause, effects = effects }
	table.freeze(planned)
	return { kind = "DEATH", death = planned }
end

-- WorldSession retains the operation and its captured effects across storage retries.
function Player.dispatchDeath<T, E>(
	world: Authority,
	plan: DeathPlan,
	operationId: string,
	beginDeath: ((Context, string, string, number?) -> (T?, E?))
		& ((Context, string, string, number?, ChangeSet.Batch) -> (T?, E?))
): (T?, E?, Code?)
	local denied = Player.check(world, plan.context)
	if denied then return nil, nil, denied end
	if plan.revision ~= world.revision() then return nil, nil, "CONFLICT" end
	if not Value.isId(operationId) then return nil, nil, "BAD_REQUEST" end
	local effects = plan.effects
	if effects then
		local result, failure = beginDeath(plan.context, operationId, plan.cause, nil, effects)
		return result, failure, nil
	end
	local result, failure = beginDeath(plan.context, operationId, plan.cause, nil)
	return result, failure, nil
end

-- A hit producer captures revision once, before planning. Retries reuse it.
function Player.planDamage(world: Authority, context: Context, hit: Damage): (Plan?, Code?)
	local denied = Player.check(world, context)
	if denied then return nil, denied end
	local revision = world.revision()
	if hit.revision ~= revision then return nil, "CONFLICT" end
	if not Value.isId(hit.id) or not Value.isId(hit.cause) or not Value.finite(hit.amount) or hit.amount <= 0 then
		return nil, "BAD_REQUEST"
	end

	local current = Player.read(world)
	if not current or current.hp <= 0 then return nil, "INVALID_STATE" end
	if context.activeTimeMs < current.reviveImmunityUntilActiveMs then return nil, "BLOCKED" end
	local armor = equipped(world, "ARMOR")
	local usableArmor = if armor and armor.durability and armor.durability > 0 then armor else nil
	local stats = if usableArmor then equipmentStats[usableArmor.contentId] else nil
	local reduction = math.min(rules.combat.armorReductionCap, if stats then stats.damageReduction or 0 else 0)
	local damage = math.max(rules.combat.minDamage, math.round(hit.amount * (1 - reduction)))
	local wear: ChangeSet.Batch? = nil
	if usableArmor then
		local batch, failure = Inventory.plan(world, {
			{ kind = "WEAR", itemId = usableArmor.itemId, by = rules.combat.armorDurabilityPerDamageEvent },
		}, function() error("wear does not allocate items") end)
		if batch == nil then return nil, failure or "INTERNAL_ERROR" end
		wear = batch
	end
	if damage >= current.hp then return death(context, revision, hit.cause, wear), nil end

	local nextState = table.clone(current)
	nextState.hp -= damage
	local writes: { ChangeSet.Write } = { playerWrite(world, nextState),
		{ scope = "player", key = "lastHit", expected = world.read("player", "lastHit"), nextValue = revision + 1 } }
	local plans: { ChangeSet.Plan } = { { owner = "Player", writes = writes } }
	if wear then table.move(wear.plans, 1, #wear.plans, #plans + 1, plans) end
	local batch: ChangeSet.Batch = { expectedRevision = revision, plans = plans,
		events = { { id = hit.id, kind = "PLAYER_HIT" } } }
	return { kind = "CHANGE", batch = batch }, nil
end

local function survival(read: ReadPort, state: ServerState.PlayerState): Survival
	local stored = (read.read("player", "survival") :: unknown) :: Survival?
	if stored and stored.immunityUntil == state.reviveImmunityUntilActiveMs then
		return table.clone(stored)
	end
	local start = math.max(0, state.reviveImmunityUntilActiveMs - rules.death.immunityMs)
	return { nextHungerAt = start + rules.hunger.tickMs, immunityUntil = state.reviveImmunityUntilActiveMs }
end

local function survivalWrite(read: ReadPort, timer: Survival): ChangeSet.Write
	return { scope = "player", key = "survival", expected = read.read("player", "survival"),
		nextValue = (timer :: unknown) :: Value.Data }
end

function Player.planSurvival(world: Authority, context: Context): (Plan?, Code?)
	local denied = Player.check(world, context)
	if denied then return nil, denied end
	local current = Player.read(world)
	if not current or current.hp <= 0 then return nil, "INVALID_STATE" end
	local now, revision = context.activeTimeMs, world.revision()
	local nextState, timer = table.clone(current), survival(world, current)
	local starved = false
	local hunger = rules.hunger
	if current.hunger > 0 and now >= timer.nextHungerAt then
		local ticks = math.floor((now - timer.nextHungerAt) / hunger.tickMs) + 1
		local untilEmpty = math.ceil(current.hunger / hunger.decayPerTick)
		if ticks >= untilEmpty then
			timer.nextStarvationAt = timer.nextHungerAt + (untilEmpty - 1) * hunger.tickMs + hunger.starvationTickMs
		end
		nextState.hunger = math.max(0, current.hunger - ticks * hunger.decayPerTick)
		timer.nextHungerAt += ticks * hunger.tickMs
	end
	if nextState.hunger == 0 then
		local nextAt = timer.nextStarvationAt
		if nextAt == nil then
			timer.nextStarvationAt = now + hunger.starvationTickMs
		elseif now >= nextAt then
			local ticks = math.floor((now - nextAt) / hunger.starvationTickMs) + 1
			local damage = ticks * hunger.starvationDamage
			starved = damage >= current.hp
			if not starved then nextState.hp -= damage end
			timer.nextStarvationAt = nextAt + ticks * hunger.starvationTickMs
		end
	end
	local writes: { ChangeSet.Write } = {}
	if nextState.hp ~= current.hp or nextState.hunger ~= current.hunger then
		table.insert(writes, playerWrite(world, nextState))
	end
	if not Value.equal(world.read("player", "survival"), (timer :: unknown) :: Value.Data) then
		table.insert(writes, survivalWrite(world, timer))
	end
	if #writes == 0 then return nil, nil end
	local batch: ChangeSet.Batch = { expectedRevision = revision, plans = { { owner = "Player", writes = writes } } }
	if starved then return death(context, revision, "STARVATION", batch), nil end
	return { kind = "CHANGE", batch = batch }, nil
end

-- Combat composes this with consumption. A full meter grants no effect and consumes nothing.
function Player.planRecovery(read: ReadPort, context: Context, hp: number, hunger: number): ChangeSet.Plan?
	local current = Player.read(read)
	if not current or current.hp <= 0 or not Value.integer(hp, 0, rules.world.initialHP)
		or not Value.integer(hunger, 0, rules.hunger.max) then return nil end
	local nextState = table.clone(current)
	nextState.hp = math.min(rules.world.initialHP, current.hp + hp)
	nextState.hunger = math.min(rules.hunger.max, current.hunger + hunger)
	if nextState.hp == current.hp and nextState.hunger == current.hunger then return nil end
	local writes = { playerWrite(read, nextState) }
	if current.hunger == 0 and nextState.hunger > 0 then
		local timer = survival(read, current)
		timer.nextStarvationAt = nil
		timer.nextHungerAt = context.activeTimeMs + rules.hunger.tickMs
		table.insert(writes, survivalWrite(read, timer))
	end
	return { owner = "Player", writes = writes }
end

return table.freeze(Player)
