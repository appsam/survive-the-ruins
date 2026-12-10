--!strict

local Runtime = require("../config/RuntimeData")
local ChangeSet = require("../state/ChangeSet")
local Coordinator = require("../state/Coordinator")
local Combat = require("./CombatService")
local Player = require("./PlayerService")
local World = require("./WorldService")
local PathQueue = require("../simulation/PathQueue")
local NavigationGeometry = require("../simulation/NavigationGeometry")
local SpatialIndex = require("../simulation/SpatialIndex")
local Ids = require("@game/ReplicatedStorage/Shared/types/Ids")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

type Point = SpatialIndex.Point
type Context = World.WorldContext
type Read = Coordinator.ReadPort
type Code = Protocol.Code
type Batch = ChangeSet.Batch
type Region = Ids.RegionId
type Population = "ROAM" | "INVASION" | "BOSS"
type Role = "PLAYER" | "ROBOT" | "FACILITY"
type BossPhase = "LOCKED" | "AVAILABLE" | "ENGAGED" | "DEFEATED_WAIT" | "WAIT_ARENA_EMPTY"

export type Target = {
	read id: string, read position: Point, read hp: number,
	read defense: boolean?, read barricade: boolean?, read destructible: boolean?,
	read halfWidth: number?, read halfDepth: number?,
}
export type TargetPort = {
	read nearby: (Read, Point, number) -> { Target },
	read get: (Read, string) -> Target?,
	read planDamage: (Read, Context, string, number, string) -> (Batch?, Code?),
}
export type Spawn = {
	read population: Population, read regionId: Region?, read day: number, read wave: number?,
	read ordinal: number,
}
export type Map = {
	read pathTerrainVersion: (Read) -> number,
	read spawn: (Read, Spawn) -> Point?,
	read regionAt: (Read, Point) -> Region?,
	read spawnClear: (Read, Point) -> boolean,
	read inPlayerView: (Read, Point) -> boolean,
	read lineClear: (Read, Point, Point, string?) -> boolean,
	read stepClear: (Read, Point, Point, boolean) -> boolean,
	read blockingBarricade: (Read, Point, Point) -> string?,
	read inArena: (Read, Point) -> boolean,
	read arenaEmpty: (Read) -> boolean,
	read arenaEmptyFor: ((Read, Region) -> boolean)?,
	read summonPoint: ((Read, Unit, number) -> Point?)?,
	read hitRadius: (Read, string) -> number,
	read roamGoal: ((Read, Unit, number) -> Point?)?,
	read invasionGoal: ((Read, Point, Spawn) -> Point?)?,
}
export type Reward = {
	read id: string, read enemyId: string, read position: Point, read kind: "ENEMY" | "BOSS",
	read items: { { contentId: string, quantity: number } }, read expiresAtMs: number?,
}
export type Options = {
	read world: World.World, read map: Map, read robots: TargetPort, read buildings: TargetPort,
	read planRewards: (Read, Context, { Reward }) -> (Batch?, Code?),
	read roll: (string, number) -> number,
	read activeLimit: number?, read dayOneRoamers: number?,
	read dayOneWalkerFacilityDamage: number?,
}

type BossImpact = { victims: { string }, playerHitAt: number?, amount: number, id: string }
type Pattern = "SWEEP" | "SLAM" | "DASH" | "SHOT" | "MELEE"
type Windup = { pattern: Pattern, aim: Point, targetId: string, due: number }
export type Telegraph = {
	read id: string, read pattern: Pattern, read origin: Point, read aim: Point, read rangeStuds: number,
	read impactAtActiveMs: number,
}
export type Unit = {
	id: string, definitionId: string, population: Population, regionId: Region, spawnDay: number,
	position: Point, origin: Point, slot: string?, rally: Point?, hp: number, maxHp: number,
	damage: number, facilityDamage: number, nextAttackAt: number,
	attackedByPlayer: boolean?, lastPlayerHitAt: number?, summoner: string?, summonsIssued: number?,
	slamAt: number?, dashAt: number?, windup: Windup?, impact: BossImpact?,
}
type UnitIds = { [string]: boolean }
type Schedule = { serial: number, nightDay: number, waves: { number }, roamSpawned: number }
type BossRecord = { id: string?, clears: number, nextSpawnAt: number?, engaged: boolean? }
type TargetRef = { role: Role, id: string }
type Focus = { ref: TargetRef, seenAt: number }
type Route = { goal: Point, target: TargetRef?, nodes: { PathQueue.Waypoint }, index: number, movedAt: number,
	geometry: NavigationGeometry.Stamp }
type Pending = { goal: Point, target: TargetRef?, geometry: NavigationGeometry.Stamp }
type Brain = {
	focus: Focus?, route: Route?, pending: Pending?, retryAt: number, nextThink: number,
	noPathGoal: Point?, rejectedTarget: TargetRef?, rejectedGeometry: NavigationGeometry.Stamp?, roamGoal: Point?, roamOrdinal: number,
}
type RouteNeed = { unit: Unit, goal: Point, target: TargetRef? }
type Think = { batch: Batch?, death: Player.DeathPlan?, operationId: string?, request: RouteNeed? }

local data = Runtime.rules
local walker = data.enemies[1]
type BossDef = {
	id: string, regionId: Region, maxHP: number, basicDamage: number, specialDamage: number,
	basicRangeStuds: number?, meleeRangeStuds: number?, rangedRangeStuds: number?,
	basicIntervalMs: number, sweepTelegraphMs: number?, slamRadiusStuds: number,
	slamTelegraphMs: number, slamCooldownMs: number, dashRangeStuds: number?,
	dashTelegraphMs: number?, dashCooldownMs: number?, summonHpRatios: { number }?,
	summonEach: number?, maxSummons: number?, coreId: string, blueprints: { string },
}
local bosses = (data.bosses :: unknown) :: { BossDef }
local bossByRegion: { [string]: BossDef } = {}
for _, definition in bosses do bossByRegion[definition.regionId] = definition end
local ordinary: { [string]: typeof(walker) } = {}
for _, definition in data.enemies do ordinary[definition.id] = definition end
local distanceTiers = (data.ai.distanceTiers :: unknown) :: { { number } }
local difficulty = data.difficulty
local detection = 40 -- Ledger §51 initial detection and roaming leash.
local leash = 80
local searchMs = 5000
local Enemy = {}

local function point(position: { number }): Point
	return { x = position[1], y = position[2], z = position[3] }
end

local function distance(a: Point, b: Point): number
	return math.sqrt((a.x - b.x)^2 + (a.y - b.y)^2 + (a.z - b.z)^2)
end

local function samePoint(a: Point, b: Point): boolean
	return a.x == b.x and a.y == b.y and a.z == b.z
end

local function asData(value: unknown): Value.Data
	return value :: Value.Data
end

local function unitKey(id: string): string return "unit:" .. id end

function Enemy.read(read: Read, id: string): Unit?
	return (read.read("enemies", unitKey(id)) :: unknown) :: Unit?
end

-- The map renderer may project this shape with the current Run/nonce/revision fence.
-- Do not replicate the unit row, target identity, future AI choices or reward state.
function Enemy.telegraph(read: Read, id: string): Telegraph?
	local unit = Enemy.read(read, id)
	if not unit or not unit.windup or unit.population ~= "BOSS" then return nil end
	local cast, def = unit.windup, bossByRegion[unit.regionId]
	local range = if cast.pattern == "SLAM" then def.slamRadiusStuds
		elseif cast.pattern == "DASH" then def.dashRangeStuds
		elseif cast.pattern == "SHOT" then def.rangedRangeStuds
		else def.basicRangeStuds or def.meleeRangeStuds
	return { id = id .. ":" .. cast.due, pattern = cast.pattern, origin = table.clone(unit.position),
		aim = table.clone(cast.aim), rangeStuds = assert(range), impactAtActiveMs = cast.due }
end

local function ids(read: Read): UnitIds
	return (read.read("enemies", "units") :: unknown) :: UnitIds? or {}
end

function Enemy.ids(read: Read): { string }
	local out: { string } = {}
	for id in ids(read) do table.insert(out, id) end
	table.sort(out)
	return out
end

local function schedule(read: Read): Schedule
	return (read.read("spawns", "schedule") :: unknown) :: Schedule?
		or { serial = 0, nightDay = 0, waves = { 0, 0, 0 }, roamSpawned = 0 }
end

local function bossKey(region: Region): string
	return "boss-" .. string.lower(region)
end

local function inArena(map: Map, read: Read, region: Region, at: Point): boolean
	return map.regionAt(read, at) == region and map.inArena(read, at)
end

local function bossRecord(read: Read, region: Region): BossRecord
	return (read.read("spawns", bossKey(region)) :: unknown) :: BossRecord? or { clears = 0 }
end

local function open(read: Read, id: Region?): boolean
	if id ~= "S" and id ~= "A" and id ~= "B" then return false end
	local region = read.read("regions", id)
	return type(region) == "table" and region.status == "OPEN"
end

local function write(read: Read, scope: "spawns" | "enemies", key: string, value: Value.Data?): ChangeSet.Write
	return { scope = scope, key = key, expected = read.read(scope, key), nextValue = value }
end

local function ownerBatch(read: Read, writes: { ChangeSet.Write }): Batch
	return { expectedRevision = read.revision(), plans = { { owner = "Enemy", writes = writes } } }
end

local function append(batch: Batch, other: Batch): boolean
	if other.expectedRevision ~= batch.expectedRevision or other.operationId ~= nil then return false end
	table.move(other.plans, 1, #other.plans, #batch.plans + 1, batch.plans)
	if other.events then
		local events = batch.events or {}
		table.move(other.events, 1, #other.events, #events + 1, events)
		batch.events = events
	end
	return true
end

local function dayAt(activeTimeMs: number): (number, number)
	return math.floor(activeTimeMs / data.world.dayDurationMs) + 1, activeTimeMs % data.world.dayDurationMs
end

local function roamingTarget(day: number): number
	local previous = difficulty.roamingTargets[1]
	for index = 2, #difficulty.roamingTargets do
		local next = difficulty.roamingTargets[index]
		if day < next[1] then
			return math.round(previous[2] + (next[2] - previous[2]) * (day - previous[1]) / (next[1] - previous[1]))
		end
		previous = next
	end
	return previous[2]
end

local function nightBudget(day: number): number
	return math.min(difficulty.nightBudgetCap, difficulty.nightBudgetStart
		+ (day - difficulty.baseDay) * difficulty.nightBudgetGrowthPerDay)
end

function Enemy.population(read: Read, activeTimeMs: number, dayOneRoamers: number?)
	local day = dayAt(activeTimeMs)
	local row = schedule(read)
	local live = 0
	local byPopulation: { [Population]: number } = { ROAM = 0, INVASION = 0, BOSS = 0 }
	for id in ids(read) do
		local unit = Enemy.read(read, id)
		if unit then
			live += 1
			byPopulation[unit.population] += 1
		end
	end
	return {
		active = live, byPopulation = byPopulation, roamingTarget = if day == 1 and dayOneRoamers then dayOneRoamers else roamingTarget(day),
		roamingSpawned = row.roamSpawned, nightBudget = nightBudget(day),
		waves = if row.nightDay == day then table.clone(row.waves) else { 0, 0, 0 },
	}
end

function Enemy.hasBlueprint(read: Read, id: string): boolean
	for _, definition in bosses do
		if table.find(definition.blueprints, id) and bossRecord(read, definition.regionId).clears > 0 then return true end
	end
	return false
end

local roamWeights = (difficulty.ordinaryRoamWeights :: unknown) :: { [string]: { number } }
local unlockDay = (difficulty.nightTypeUnlockDays :: unknown) :: { [string]: number }

local function chooseEnemy(options: Options, region: Region, population: Population, day: number, serial: number): typeof(walker)
	if population == "INVASION" then
		local eligible: { string } = {}
		for _, id in difficulty.enemyWeightOrder do
			if day >= unlockDay[string.sub(id, 7)] and (id ~= "ENEMY-SPITTER"
				or table.find(difficulty.spitterAllowedRegions, region) ~= nil) then table.insert(eligible, id) end
		end
		-- Balanced coverage for evaluation while the release night weights are unset.
		return ordinary[eligible[(serial - 1) % #eligible + 1]]
	end
	local weights = roamWeights[region]
	local total = 0
	for _, weight in weights do total += weight end
	local draw = options.roll("spawn:" .. serial, 1)
	assert(draw >= 0 and draw < 1)
	local ticket = draw * total
	for index, id in difficulty.enemyWeightOrder do
		ticket -= weights[index]
		if ticket < 0 then return ordinary[id] end
	end
	error("empty regional enemy composition")
end

local function stats(day: number, def: typeof(walker)): (number, number, number)
	local n = math.clamp(day - difficulty.baseDay, 0, difficulty.maxStatGrowthDays)
	local damage = 1 + n * difficulty.damageGrowthPerDay
	return math.round(def.baseHP * (1 + n * difficulty.hpGrowthPerDay)),
		math.round(def.basePlayerOrRobotDamage * damage), math.round(def.baseFacilityDamageRaw * damage)
end

local function bossPhase(read: Read, map: Map, now: number, region: Region): BossPhase
	if not bossByRegion[region] or not open(read, region) then return "LOCKED" end
	local state = bossRecord(read, region)
	if state.id then return if state.engaged then "ENGAGED" else "AVAILABLE" end
	if state.nextSpawnAt and now < state.nextSpawnAt then return "DEFEATED_WAIT" end
	local empty = if map.arenaEmptyFor then map.arenaEmptyFor(read, region) else region == "A" and map.arenaEmpty(read)
	return if empty then "AVAILABLE" else "WAIT_ARENA_EMPTY"
end

local function planSpawns(options: Options, context: Context): Batch?
	local world, map = options.world, options.map
	local status = Enemy.population(world, context.activeTimeMs, options.dayOneRoamers)
	local available = (options.activeLimit or math.huge) - status.active
	if available <= 0 then return nil end
	local commander = bossRecord(world, "B").id
	if commander then
		local current = Enemy.read(world, commander)
		if current and bossRecord(world, "B").engaged and options.map.summonPoint then
			local def = bossByRegion.B
			local reserve = math.min(assert(def.maxSummons) - (current.summonsIssued or 0), assert(def.summonEach))
			available -= math.max(0, reserve)
			if available <= 0 then return nil end
		end
	end
	local actor = Player.read(world)
	if not actor or actor.hp <= 0 then return nil end
	local now = context.activeTimeMs
	local day, elapsed = dayAt(now)
	local roster, row = table.clone(ids(world)), table.clone(schedule(world))
	local occupied: { [string]: boolean } = {}
	local positions: { Point } = {}
	local survivors: { [string]: number } = { S = 0, A = 0, B = 0 }
	local roaming: { [string]: number } = { S = 0, A = 0, B = 0 }
	local writes: { ChangeSet.Write } = {}
	for id in roster do
		local unit = assert(Enemy.read(world, id))
		table.insert(positions, unit.position)
		if unit.slot then
			occupied[unit.slot] = true
			roaming[unit.regionId] += 1
		elseif unit.population == "INVASION" and unit.spawnDay < day then
			local region = map.regionAt(world, unit.position)
			if region and survivors[region] ~= nil then survivors[region] += 1 end
		end
	end

	local function spawn(population: Population, regionId: Region?, index: number, wave: number?, slot: string?): string?
		local request: Spawn = { population = population, regionId = regionId, day = day, wave = wave, ordinal = index }
		local p = map.spawn(world, request)
		if not p or not map.spawnClear(world, p) then return nil end
		local actual = map.regionAt(world, p)
		if not actual or not open(world, actual) or (regionId and regionId ~= actual) then return nil end
		if population == "BOSS" then
			if not inArena(map, world, actual, p) then return nil end
		elseif distance(point(actor.position), p) < difficulty.spawnClearanceStuds or map.inPlayerView(world, p) then
			return nil
		end
		for _, used in positions do
			if samePoint(used, p) then return nil end
		end
		local rally: Point? = nil
		if population == "INVASION" then
			local chooseGoal = map.invasionGoal
			rally = if chooseGoal then chooseGoal(world, p, request) else point(actor.position)
			if not rally or not open(world, map.regionAt(world, rally)) then return nil end
		end
		row.serial += 1
		local id = "enemy:" .. row.serial
		local hp, damage, facilityDamage, definition
		if population == "BOSS" then
			local def = bossByRegion[actual]
			hp, damage, facilityDamage, definition = def.maxHP, def.basicDamage, def.basicDamage, def.id
		else
			local def = chooseEnemy(options, actual, population, day, row.serial)
			hp, damage, facilityDamage = stats(day, def)
			definition = def.id
		end
		local unit: Unit = {
			id = id, definitionId = definition, population = population, regionId = actual, spawnDay = day,
			position = p, origin = p, slot = slot, rally = rally, hp = hp, maxHp = hp,
			damage = damage, facilityDamage = facilityDamage, nextAttackAt = now,
		}
		roster[id] = true
		table.insert(positions, p)
		table.insert(writes, write(world, "enemies", unitKey(id), asData(unit)))
		available -= 1
		return id
	end

	for _, definition in bosses do
		local region = definition.regionId
		local state = bossRecord(world, region)
		if available > 0 and not state.id and bossPhase(world, map, now, region) == "AVAILABLE" then
			local id = spawn("BOSS", region, state.clears + 1, nil, nil)
			if id then table.insert(writes, write(world, "spawns", bossKey(region), { id = id, clears = state.clears })) end
		end
	end
	if elapsed >= data.world.daylightMs then
		row.waves = if row.nightDay == day then table.clone(row.waves) else { 0, 0, 0 }
		row.nightDay = day
		local waveQuota = status.nightBudget / #difficulty.waveOffsetsMs
		for index, offset in difficulty.waveOffsetsMs do
			if elapsed - data.world.daylightMs >= offset then
				while available > 0 and row.waves[index] < waveQuota do
					if not spawn("INVASION", nil, row.waves[index] + 1, index, nil) then break end
					row.waves[index] += 1
				end
			end
		end
	end

	local regions: { Region } = { "S", "A", "B" }
	for _, region in regions do
		if available <= 0 then break end
		if open(world, region) then
			local wanted = if region == "S" then status.roamingTarget else math.round(status.roamingTarget * difficulty.outerRoamingRatio)
			for index = 1, wanted do
				if available == 0 or roaming[region] + survivors[region] >= wanted then break end
				local slot = region .. ":" .. index
				local timerKey = "respawn:" .. slot
				local readyAt = world.read("spawns", timerKey)
				if not occupied[slot] and (type(readyAt) ~= "number" or now >= readyAt)
					and spawn("ROAM", region, index, nil, slot) then
					roaming[region] += 1
					row.roamSpawned += 1
					if readyAt then table.insert(writes, write(world, "spawns", timerKey, nil)) end
				end
			end
		end
	end
	if #writes == 0 then return nil end
	table.insert(writes, write(world, "enemies", "units", asData(roster)))
	table.insert(writes, write(world, "spawns", "schedule", asData(row)))
	return ownerBatch(world, writes)
end

local function roll(options: Options, id: string, draw: number): number
	local value = options.roll(id, draw)
	assert(Value.finite(value) and value >= 0 and value < 1, "reward roll must be in [0, 1)")
	return value
end

local function loot(options: Options, id: string, draw: number): { contentId: string, quantity: number }
	local weight = 0
	for _, entry in data.enemyLoot.entries do weight += entry.weight end
	local choice = roll(options, id, draw) * weight
	for _, entry in data.enemyLoot.entries do
		choice -= entry.weight
		if choice < 0 then
			local quantity = entry.min + math.floor(roll(options, id, draw + 1) * (entry.max - entry.min + 1))
			return { contentId = entry.id, quantity = quantity }
		end
	end
	error("invalid enemy loot table")
end

local function reward(options: Options, unit: Unit, now: number): Reward?
	local id = "defeat:" .. unit.id
	if unit.population == "BOSS" then
		local items = { { contentId = bossByRegion[unit.regionId].coreId, quantity = data.bossCommon.coreQuantity } }
		for index = 1, data.bossCommon.bonusLootStacks do table.insert(items, loot(options, id, index * 2)) end
		return { id = id, enemyId = unit.id, position = unit.position, kind = "BOSS", items = items }
	elseif not unit.summoner and roll(options, id, 1) < ordinary[unit.definitionId].lootChance then
		return { id = id, enemyId = unit.id, position = unit.position, kind = "ENEMY",
			items = { loot(options, id, 2) }, expiresAtMs = now + data.resources.enemyLootExpiryMs }
	end
	return nil
end

local function bossTargetable(options: Options, read: Read, unit: Unit, actor: Point): boolean
	local player = Player.read(read)
	return player ~= nil and open(read, unit.regionId) and inArena(options.map, read, unit.regionId, point(player.position))
		and inArena(options.map, read, unit.regionId, actor) and inArena(options.map, read, unit.regionId, unit.position)
		and bossRecord(read, unit.regionId).id == unit.id
end

local function clearSummons(read: Read, bossId: string, roster: UnitIds, writes: { ChangeSet.Write })
	for id in roster do
		local child = Enemy.read(read, id)
		if child and child.summoner == bossId then
			roster[id] = nil
			table.insert(writes, write(read, "enemies", unitKey(id), nil))
		end
	end
end

local function combatDamage(options: Options, read: Read, context: Context, hits: { Combat.Hit },
	actor: Point, byPlayer: boolean): (Batch?, Code?)
	local world = options.world
	local denied = Player.check(world, context)
	if denied then return nil, denied end
	if world.revision() ~= read.revision() or #hits == 0 then return nil, "CONFLICT" end
	local roster = table.clone(ids(read))
	local seen: UnitIds = {}
	local writes: { ChangeSet.Write } = {}
	local deadBosses: UnitIds = {}
	local validated: { { unit: Unit, damage: number } } = {}
	for _, hit in hits do
		if seen[hit.targetId] then continue end
		seen[hit.targetId] = true
		local unit = Enemy.read(read, hit.targetId)
		if not unit or not roster[unit.id] or not Value.integer(hit.damage, 1, 9007199254740991) then return nil, "INVALID_TARGET" end
		if not open(read, options.map.regionAt(read, unit.position)) then return nil, "REGION_LOCKED" end
		if unit.population == "BOSS" then
			if not bossTargetable(options, read, unit, actor) then return nil, "BLOCKED" end
			if hit.damage >= unit.hp then deadBosses[unit.id] = true end
		elseif unit.summoner and not inArena(options.map, read, unit.regionId, actor) then
			return nil, "BLOCKED"
		end
		table.insert(validated, { unit = unit, damage = hit.damage })
	end
	local rewards: { Reward } = {}
	local events: { ChangeSet.Event } = {}
	local rosterChanged = false
	for _, hit in validated do
		local unit = hit.unit
		if unit.summoner and deadBosses[unit.summoner] then continue end
		local nextUnit = table.clone(unit)
		nextUnit.hp = math.max(0, unit.hp - hit.damage)
		if byPlayer then
			nextUnit.attackedByPlayer = true
			nextUnit.lastPlayerHitAt = context.activeTimeMs
		end
		if nextUnit.hp == 0 then
			rosterChanged = true
			roster[unit.id] = nil
			table.insert(writes, write(read, "enemies", unitKey(unit.id), nil))
			local event: ChangeSet.Event = { id = "defeat:" .. unit.id, kind = "ENEMY_DEFEATED" }
			if not unit.summoner then table.insert(events, event) end
			local drop = reward(options, unit, context.activeTimeMs)
			if drop then table.insert(rewards, drop) end
			if unit.slot then
				table.insert(writes, write(read, "spawns", "respawn:" .. unit.slot, context.activeTimeMs + difficulty.respawnMs))
			end
		else
			table.insert(writes, write(read, "enemies", unitKey(unit.id), asData(nextUnit)))
		end
		if unit.population == "BOSS" then
			local previous = bossRecord(read, unit.regionId)
			if not previous.engaged then
				local def = bossByRegion[unit.regionId]
				nextUnit.slamAt = context.activeTimeMs + def.slamCooldownMs
				nextUnit.dashAt = if def.dashCooldownMs then context.activeTimeMs + def.dashCooldownMs else nil
			end
			local next: BossRecord = if nextUnit.hp == 0 then {
				clears = previous.clears + 1, nextSpawnAt = context.activeTimeMs + data.bossCommon.respawnMs,
			} else { id = unit.id, clears = previous.clears, engaged = true }
			table.insert(writes, write(read, "spawns", bossKey(unit.regionId), asData(next)))
		end
	end
	for id in deadBosses do clearSummons(read, id, roster, writes) end
	if rosterChanged then table.insert(writes, write(read, "enemies", "units", asData(roster))) end
	local batch = ownerBatch(read, writes)
	batch.events = events
	if #rewards > 0 then
		local rewardBatch, failure = options.planRewards(read, context, rewards)
		if not rewardBatch then return nil, failure or "NOT_READY" end
		if not append(batch, rewardBatch) then return nil, "CONFLICT" end
	end
	return batch, nil
end

local function playerTarget(read: Read): Target?
	local actor = Player.read(read)
	return if actor and actor.hp > 0 then { id = "player:" .. actor.userId, position = point(actor.position), hp = actor.hp } else nil
end

local function get(options: Options, ref: TargetRef, read: Read): Target?
	local target: Target?
	if ref.role == "PLAYER" then
		target = playerTarget(read)
	elseif ref.role == "ROBOT" then
		target = options.robots.get(read, ref.id)
	else
		target = options.buildings.get(read, ref.id)
	end
	if not target or target.id ~= ref.id or target.hp <= 0
		or (ref.role == "FACILITY" and not target.destructible)
		or not open(read, options.map.regionAt(read, target.position)) then return nil end
	return target
end

local function inside(options: Options, unit: Unit, target: Point, invasion: boolean): boolean
	if not open(options.world, options.map.regionAt(options.world, target)) then return false end
	if unit.population == "BOSS" or unit.summoner then return inArena(options.map, options.world, unit.regionId, target) end
	return invasion or distance(unit.origin, target) <= leash
end

local function rank(role: Role, target: Target, night: boolean): number
	if night then
		if role ~= "FACILITY" then return 1 end
		return if target.defense then 2 else 3
	end
	return if role == "PLAYER" then 1 elseif role == "ROBOT" then 2 else 3
end

local function sameTarget(a: TargetRef?, b: TargetRef?): boolean
	return if a and b then a.id == b.id and a.role == b.role else a == nil and b == nil
end

local function acquire(
	options: Options, unit: Unit, brain: Brain, now: number, night: boolean, invasion: boolean
): (TargetRef?, Target?)
	local read, map = options.world, options.map
	local actor = playerTarget(read)
	local actorRef: TargetRef? = if actor then { role = "PLAYER", id = actor.id } else nil
	if unit.attackedByPlayer and actor and actorRef and distance(unit.position, actor.position) <= detection
		and inside(options, unit, actor.position, invasion) and map.lineClear(read, unit.position, actor.position) then
		brain.focus = { ref = actorRef, seenAt = now }
		return actorRef, actor
	end
	local focus = brain.focus
	if focus then
		local previous = get(options, focus.ref, read)
		if previous and distance(unit.position, previous.position) <= detection
			and inside(options, unit, previous.position, invasion) then
			if map.lineClear(read, unit.position, previous.position, previous.id) then focus.seenAt = now end
			if now < focus.seenAt + searchMs then return focus.ref, previous end
		end
	end

	local selected, best = nil :: TargetRef?, nil :: Target?
	local bestRank, bestDistance = math.huge, math.huge
	local function consider(role: Role, id: string)
		local ref: TargetRef = { role = role, id = id }
		local target = get(options, ref, read)
		if not target or not inside(options, unit, target.position, invasion) then return end
		local gap = distance(unit.position, target.position)
		if gap > detection then return end
		if sameTarget(brain.rejectedTarget, ref) and brain.noPathGoal and samePoint(brain.noPathGoal, target.position)
			and not map.lineClear(read, unit.position, target.position, target.id) then return end
		local priority = if unit.definitionId == "ENEMY-BREAKER" and role == "FACILITY" then 0 else rank(role, target, night)
		if priority < bestRank or (priority == bestRank and (gap < bestDistance
			or (gap == bestDistance and selected and id < selected.id))) then
			selected, best, bestRank, bestDistance = ref, target, priority, gap
		end
	end
	if actor then consider("PLAYER", actor.id) end
	for _, robot in options.robots.nearby(read, unit.position, detection) do consider("ROBOT", robot.id) end
	if unit.population ~= "BOSS" and not unit.summoner then
		for _, facility in options.buildings.nearby(read, unit.position, detection) do consider("FACILITY", facility.id) end
	end
	brain.focus = if selected then { ref = selected, seenAt = now } else nil
	return selected, best
end

local function attack(
	options: Options, context: Context, unit: Unit, ref: TargetRef, target: Target, interval: number
): Think?
	local read = options.world
	if context.activeTimeMs < unit.nextAttackAt then return nil end
	local id = "attack:" .. unit.id .. ":" .. context.activeTimeMs
	local damage = if ref.role == "FACILITY" then unit.facilityDamage else unit.damage
	local trialDamage = options.dayOneWalkerFacilityDamage
	-- Apply at hit time so a walker saved on DAY 1 keeps its canonical damage on later days.
	if trialDamage and ref.role == "FACILITY" and unit.definitionId == "ENEMY-WALKER" and dayAt(context.activeTimeMs) == 1 then
		damage = trialDamage
	end
	local effect: Batch?
	if ref.role == "PLAYER" then
		local result, denied = Player.planDamage(read, context, {
			id = id, cause = unit.definitionId, amount = damage, revision = read.revision(),
		})
		if result and result.kind == "DEATH" then return { death = result.death, operationId = id } end
		if not result and denied ~= "BLOCKED" then return nil end
		effect = if result and result.kind == "CHANGE" then result.batch else nil
	else
		local port = if ref.role == "ROBOT" then options.robots else options.buildings
		effect = port.planDamage(read, context, target.id, damage, id)
		if not effect then return nil end
	end
	local nextUnit = table.clone(unit)
	nextUnit.nextAttackAt = context.activeTimeMs + interval
	local batch = ownerBatch(read, { write(read, "enemies", unitKey(unit.id), asData(nextUnit)) })
	if effect and not append(batch, effect) then return nil end
	return { batch = batch }
end

local function attackPoint(from: Point, target: Target): Point
	local at = target.position
	if not target.halfWidth or not target.halfDepth then return at end
	return { x = math.clamp(from.x, at.x - target.halfWidth, at.x + target.halfWidth),
		y = at.y, z = math.clamp(from.z, at.z - target.halfDepth, at.z + target.halfDepth) }
end

local function considerAttack(
	options: Options, context: Context, unit: Unit, ref: TargetRef, target: Target
): (boolean, Think?)
	local def = ordinary[unit.definitionId]
	local impact = attackPoint(unit.position, target)
	if distance(unit.position, impact) > def.rangeStuds
		or not options.map.lineClear(options.world, unit.position, impact, target.id) then return false, nil end
	local interval = def.attackIntervalMs
	return true, attack(options, context, unit, ref, target, interval)
end

local function sameGoal(route: Route, goal: Point, ref: TargetRef?): boolean
	return samePoint(route.goal, goal) and sameTarget(route.target, ref)
end

local function moveAlong(
	options: Options, context: Context, unit: Unit, route: Route, invasion: boolean
): (Batch?, boolean)
	local current = unit.position
	local maxDelta = distanceTiers[#distanceTiers][2] / 1000
	local movement = ordinary[unit.definitionId] or walker
	local budget = movement.speedStudsPerSec * math.clamp((context.activeTimeMs - route.movedAt) / 1000, 0, maxDelta)
	local index = route.index
	while index <= #route.nodes and budget > 0 do
		local waypoint = route.nodes[index]
		local length = distance(current, waypoint.point)
		if length == 0 then
			index += 1
			continue
		end
		local ratio = math.min(budget / length, 1)
		local nextPoint = {
			x = current.x + (waypoint.point.x - current.x) * ratio,
			y = current.y + (waypoint.point.y - current.y) * ratio,
			z = current.z + (waypoint.point.z - current.z) * ratio,
		}
		if not inside(options, unit, nextPoint, invasion) or not inside(options, unit, waypoint.point, invasion)
			or not options.map.stepClear(options.world, current, nextPoint, waypoint.jump) then return nil, false end
		current = nextPoint
		budget -= math.min(budget, length)
		if ratio == 1 then index += 1 end
	end
	if samePoint(unit.position, current) then return nil, true end
	local nextUnit = table.clone(unit)
	nextUnit.position = current
	-- The driver rolls this cursor back if the revision or ownership check rejects the move.
	route.index, route.movedAt = index, context.activeTimeMs
	return ownerBatch(options.world, { write(options.world, "enemies", unitKey(unit.id), asData(nextUnit)) }), true
end

local function summon(options: Options, context: Context, unit: Unit, def: BossDef): Batch?
	local thresholds, each, limit = def.summonHpRatios, def.summonEach, def.maxSummons
	local locate = options.map.summonPoint
	if not thresholds or not each or not limit or not locate then return nil end
	local issued, due = unit.summonsIssued or 0, 0
	for _, ratio in thresholds do
		if unit.hp <= unit.maxHp * ratio then due += each end
	end
	if issued >= math.min(due, limit) then return nil end
	local world = options.world
	local roster = table.clone(ids(world))
	local used: { Point } = {}
	for id in roster do table.insert(used, assert(Enemy.read(world, id)).position) end
	local capacity = (options.activeLimit or math.huge) - #used
	local row = table.clone(schedule(world))
	local writes: { ChangeSet.Write } = {}
	local day = dayAt(context.activeTimeMs)
	while capacity > 0 and issued < math.min(due, limit) do
		local at = locate(world, unit, issued + 1)
		if not at or not inArena(options.map, world, unit.regionId, at) or not options.map.spawnClear(world, at) then break end
		local overlaps = false
		for _, position in used do if samePoint(position, at) then overlaps = true; break end end
		if overlaps then break end
		row.serial += 1
		issued += 1
		capacity -= 1
		local id = "enemy:" .. row.serial
		local hp, damage, facilityDamage = stats(day, walker)
		local child: Unit = { id = id, definitionId = walker.id, population = "ROAM", summoner = unit.id,
			regionId = unit.regionId, spawnDay = day, position = at, origin = at, hp = hp, maxHp = hp,
			damage = damage, facilityDamage = facilityDamage, nextAttackAt = context.activeTimeMs + walker.attackIntervalMs }
		roster[id] = true
		table.insert(used, at)
		table.insert(writes, write(world, "enemies", unitKey(id), asData(child)))
	end
	if #writes == 0 then return nil end
	local nextUnit = table.clone(unit)
	nextUnit.summonsIssued = issued
	table.insert(writes, write(world, "enemies", unitKey(unit.id), asData(nextUnit)))
	table.insert(writes, write(world, "enemies", "units", asData(roster)))
	table.insert(writes, write(world, "spawns", "schedule", asData(row)))
	return ownerBatch(world, writes)
end

local function aimDistance(from: Point, aim: Point, target: Point, range: number): number
	local dx, dz = aim.x - from.x, aim.z - from.z
	local length = math.sqrt(dx * dx + dz * dz)
	if length == 0 then return distance(from, target) end
	local t = math.clamp(((target.x - from.x) * dx + (target.z - from.z) * dz) / length, 0, range)
	return distance({ x = from.x + t * dx / length, y = from.y, z = from.z + t * dz / length }, target)
end

local function resolvePattern(options: Options, context: Context, unit: Unit, def: BossDef, cast: Windup): Think
	local world, map = options.world, options.map
	local nextUnit = table.clone(unit)
	nextUnit.windup = nil
	local enraged = unit.hp <= unit.maxHp * data.bossCommon.enrageAtHpRatio
	nextUnit.nextAttackAt = context.activeTimeMs + math.round(def.basicIntervalMs * (if enraged then data.bossCommon.enrageIntervalMultiplier else 1))
	local special = cast.pattern == "SLAM" or cast.pattern == "DASH"
	local amount = if special then def.specialDamage else def.basicDamage
	local dashLength = math.min(distance(unit.position, cast.aim), def.dashRangeStuds or 0)
	if cast.pattern == "DASH" and dashLength > 0 then
		local ratio = dashLength / distance(unit.position, cast.aim)
		local goal = { x = unit.position.x + (cast.aim.x - unit.position.x) * ratio,
			y = unit.position.y + (cast.aim.y - unit.position.y) * ratio,
			z = unit.position.z + (cast.aim.z - unit.position.z) * ratio }
		if inArena(map, world, unit.regionId, goal) and map.stepClear(world, unit.position, goal, false) then nextUnit.position = goal end
	end
	local function touches(target: Target): boolean
		local p = target.position
		if target.hp <= 0 or not inArena(map, world, unit.regionId, p) or not map.lineClear(world, unit.position, p, target.id) then return false end
		if cast.pattern == "SLAM" then return distance(p, cast.aim) <= def.slamRadiusStuds end
		local radius = map.hitRadius(world, unit.id)
		if cast.pattern == "DASH" then
			return not samePoint(nextUnit.position, unit.position) and aimDistance(unit.position, cast.aim, p, dashLength) <= radius
		end
		local range = if cast.pattern == "SHOT" then assert(def.rangedRangeStuds) else def.basicRangeStuds or assert(def.meleeRangeStuds)
		if distance(unit.position, p) > range then return false end
		if cast.pattern == "SWEEP" then
			local dx, dz = cast.aim.x - unit.position.x, cast.aim.z - unit.position.z
			return dx * (p.x - unit.position.x) + dz * (p.z - unit.position.z) >= 0
		end
		return target.id == cast.targetId and aimDistance(unit.position, cast.aim, p, range) <= radius
	end
	local id = "attack:" .. unit.id .. ":" .. cast.due
	local victims: { string } = {}
	local seen: UnitIds = {}
	for _, robot in options.robots.nearby(world, unit.position, detection) do
		if not seen[robot.id] and touches(robot) then
			seen[robot.id] = true
			table.insert(victims, robot.id)
		end
	end
	table.sort(victims)
	local actor = playerTarget(world)
	local playerHitAt = if actor and touches(actor) then context.activeTimeMs else nil
	if #victims > 0 or playerHitAt then
		nextUnit.impact = { victims = victims, id = id, amount = amount, playerHitAt = playerHitAt }
	end
	return { batch = ownerBatch(world, { write(world, "enemies", unitKey(unit.id), asData(nextUnit)) }) }
end

-- Each target and its cursor advance together. Two destroyed robots may write the same
-- inventory index. The lethal player hit stays pending until the durable death transition.
local function drainImpact(options: Options, context: Context, id: string): (Player.DeathPlan?, string?, Code?)
	local world = options.world
	while true do
		local unit = Enemy.read(world, id)
		if not unit or not unit.impact then return nil, nil, nil end
		local impact = unit.impact
		local nextUnit = table.clone(unit)
		local effect: Batch?
		local failure: Code?
		if #impact.victims > 0 then
			local remaining = table.clone(impact.victims)
			local victim = assert(table.remove(remaining, 1))
			nextUnit.impact = if #remaining > 0 or impact.playerHitAt then {
				victims = remaining, id = impact.id, amount = impact.amount, playerHitAt = impact.playerHitAt,
			} else nil
			local robot = options.robots.get(world, victim)
			if robot and robot.hp > 0 then
				effect, failure = options.robots.planDamage(world, context, victim, impact.amount, impact.id .. ":" .. victim)
				if not effect then return nil, nil, failure or "NOT_READY" end
			end
		else
			nextUnit.impact = nil
			local actor = Player.read(world)
			-- A successful revive replaces this life even if the immunity has since elapsed.
			if actor and impact.playerHitAt and actor.reviveImmunityUntilActiveMs <= impact.playerHitAt then
				local result, denied = Player.planDamage(world, context, {
					id = impact.id, cause = unit.definitionId, amount = impact.amount, revision = world.revision(),
				})
				if result and result.kind == "DEATH" then return result.death, impact.id, nil end
				if result and result.kind == "CHANGE" then effect = result.batch
				elseif denied ~= "BLOCKED" then return nil, nil, denied or "NOT_READY" end
			end
		end
		local batch = ownerBatch(world, { write(world, "enemies", unitKey(unit.id), asData(nextUnit)) })
		if effect and not append(batch, effect) then return nil, nil, "CONFLICT" end
		local _, denied = world.commit(context, batch)
		if denied then return nil, nil, denied end
	end
end

local function planBoss(options: Options, context: Context, unit: Unit, ref: TargetRef?, target: Target?): Think?
	local read, map, now = options.world, options.map, context.activeTimeMs
	local region = unit.regionId
	local def, state, actor = bossByRegion[region], bossRecord(read, region), playerTarget(read)
	if not actor or not open(read, region) then return {} end
	if not inArena(map, read, region, actor.position) then
		if not state.engaged then return {} end
		local reset = table.clone(unit)
		reset.hp, reset.position, reset.attackedByPlayer, reset.nextAttackAt = unit.maxHp, unit.origin, nil, now
		reset.windup, reset.slamAt, reset.dashAt, reset.summonsIssued, reset.lastPlayerHitAt = nil, nil, nil, nil, nil
		local writes = { write(read, "spawns", bossKey(region), { id = unit.id, clears = state.clears }),
			write(read, "enemies", unitKey(unit.id), asData(reset)) }
		local roster = table.clone(ids(read))
		clearSummons(read, unit.id, roster, writes)
		if #writes > 2 then table.insert(writes, write(read, "enemies", "units", asData(roster))) end
		return { batch = ownerBatch(read, writes) }
	end
	if not state.engaged then
		local ready = table.clone(unit)
		ready.slamAt, ready.dashAt = now + def.slamCooldownMs, if def.dashCooldownMs then now + def.dashCooldownMs else nil
		return { batch = ownerBatch(read, { write(read, "spawns", bossKey(region), { id = unit.id, clears = state.clears, engaged = true }),
			write(read, "enemies", unitKey(unit.id), asData(ready)) }) }
	end
	if unit.windup then return if now >= unit.windup.due then resolvePattern(options, context, unit, def, unit.windup) else {} end
	local children = summon(options, context, unit, def)
	if children then return { batch = children } end
	if not ref or not target then return {} end
	local gap = distance(unit.position, target.position)
	if not map.lineClear(read, unit.position, target.position, target.id) then return nil end
	local ready = table.clone(unit)
	local aim = target.position
	local pattern: Pattern
	local warning: number
	if now >= (unit.slamAt or now) and gap <= (def.rangedRangeStuds or def.slamRadiusStuds) then
		pattern, warning = "SLAM", def.slamTelegraphMs
		aim = if region == "A" then unit.position else target.position
		ready.slamAt = now + def.slamCooldownMs
	elseif def.dashRangeStuds and now >= (unit.dashAt or now) and gap <= def.dashRangeStuds then
		pattern, warning = "DASH", assert(def.dashTelegraphMs)
		ready.dashAt = now + assert(def.dashCooldownMs)
	elseif gap <= (def.basicRangeStuds or assert(def.meleeRangeStuds)) then
		pattern, warning = if region == "A" then "SWEEP" else "MELEE", def.sweepTelegraphMs or data.ai.priorityActiveIntervalMs
	elseif def.rangedRangeStuds and gap <= def.rangedRangeStuds then
		pattern, warning = "SHOT", data.ai.priorityActiveIntervalMs
	else return nil end
	local due = now + assert(warning)
	if due < unit.nextAttackAt then return {} end
	ready.windup = { pattern = pattern, aim = aim, targetId = target.id, due = due }
	return { batch = ownerBatch(read, { write(read, "enemies", unitKey(unit.id), asData(ready)) }) }
end

local function approach(from: Point, target: Target): Point
	local p = attackPoint(from, target)
	if not target.halfWidth or not target.halfDepth then return p end
	local dx, dz = p.x - target.position.x, p.z - target.position.z
	local length = math.sqrt(dx * dx + dz * dz)
	if length <= 0 then return p end
	return { x = p.x + dx * 2.5 / length, y = p.y, z = p.z + dz * 2.5 / length }
end

local function think(options: Options, context: Context, unit: Unit, brain: Brain): Think
	local now = context.activeTimeMs
	local day, elapsed = dayAt(now)
	local night = elapsed >= data.world.daylightMs
	local invasion = unit.population == "INVASION" and unit.spawnDay == day and night
	local rejectedGeometry = brain.rejectedGeometry
	if rejectedGeometry and not NavigationGeometry.matches(options.world, options.map.pathTerrainVersion, options.world.navigationVersion(), rejectedGeometry) then
		brain.noPathGoal, brain.rejectedTarget, brain.rejectedGeometry = nil, nil, nil
	end
	local ref, target = acquire(options, unit, brain, now, night, invasion)
	if target then brain.nextThink = math.min(brain.nextThink, now + data.ai.priorityActiveIntervalMs) end
	if unit.population == "BOSS" then
		local plan = planBoss(options, context, unit, ref, target)
		if plan then return plan end
	elseif ref and target then
		local inRange, hit = considerAttack(options, context, unit, ref, target)
		if inRange then
			if unit.nextAttackAt > now then brain.nextThink = math.min(brain.nextThink, unit.nextAttackAt) end
			if brain.pending then
				options.world.invalidatePath(context, unit.id)
				brain.pending = nil
			end
			brain.route = nil
			return hit or {}
		end
	end

	local rally = unit.rally
	local march = if not target and invasion and rally and inside(options, unit, rally, true) then rally else nil
	local roam = brain.roamGoal
	local roamGoal = options.map.roamGoal
	if not target and not march and samePoint(unit.position, unit.origin) and not roam and roamGoal then
		brain.roamOrdinal += 1
		local candidate = roamGoal(options.world, unit, brain.roamOrdinal)
		if candidate and inside(options, unit, candidate, false) then
			brain.roamGoal, roam = candidate, candidate
		end
	end
	local currentRoute = brain.route
	local goal: Point = if target then
		(if target.halfWidth and currentRoute and sameTarget(currentRoute.target, ref) then currentRoute.goal
			else approach(unit.position, target))
		else march or unit.origin
	if not target and not march and roam then
		if samePoint(unit.position, roam) or (brain.noPathGoal and samePoint(brain.noPathGoal, roam)) then
			brain.roamGoal = nil
		else
			goal = roam
		end
	elseif target then
		brain.roamGoal = nil
	end
	if samePoint(unit.position, goal) then return {} end
	local route = brain.route
	if route and sameGoal(route, goal, ref) and route.index <= #route.nodes
		and NavigationGeometry.matches(options.world, options.map.pathTerrainVersion, options.world.navigationVersion(), route.geometry) then
		local move, valid = moveAlong(options, context, unit, route, invasion)
		if valid then return { batch = move } end
		brain.noPathGoal, brain.rejectedTarget, brain.rejectedGeometry = goal, ref, route.geometry
	end
	brain.route = nil

	local rejectedGoal = brain.noPathGoal
	if target and rejectedGoal and samePoint(rejectedGoal, goal) then
		local barricadeId = options.map.blockingBarricade(options.world, unit.position, goal)
		if barricadeId then
			local blocker: TargetRef = { role = "FACILITY", id = barricadeId }
			local row = get(options, blocker, options.world)
			if unit.population ~= "BOSS" and row and row.barricade then
				local inRange, hit = considerAttack(options, context, unit, blocker, row)
				if inRange then return hit or {} end
			end
		end
	end
	return { request = { unit = unit, goal = goal, target = ref } }
end

local function nextInterval(unit: Unit, actor: Target?, brain: Brain): number
	if brain.focus or unit.population == "BOSS" then return data.ai.priorityActiveIntervalMs end
	local gap = if actor then distance(unit.position, actor.position) else math.huge
	for _, tier in distanceTiers do
		if type(tier[1]) ~= "number" or gap <= tier[1] then return tier[2] end
	end
	return data.ai.priorityActiveIntervalMs
end

function Enemy.new(options: Options)
	assert(options.activeLimit == nil or Value.integer(options.activeLimit, 1, 9007199254740991), "prototype active capacity must be supplied")
	local world, map = options.world, options.map
	local brains: { [string]: Brain } = {}
	local phaseRevision: number? = nil
	local spawnAt = 0

	local function pollPath(context: Context, unit: Unit, brain: Brain)
		local pending = brain.pending
		if not pending then return end
		local result, waiting = world.takeScopedPath(context, unit.id)
		if waiting then return end
		brain.pending = nil
		if not result then return end
		if result.status == "FOUND" and #result.waypoints > 0
			and distance(result.waypoints[#result.waypoints].point, pending.goal) <= walker.rangeStuds then
			brain.noPathGoal, brain.rejectedTarget, brain.rejectedGeometry = nil, nil, nil
			brain.route = { goal = pending.goal, target = pending.target, nodes = result.waypoints,
				index = 1, movedAt = context.activeTimeMs, geometry = pending.geometry }
		else
			brain.route, brain.noPathGoal, brain.rejectedTarget, brain.rejectedGeometry =
				nil, pending.goal, pending.target, pending.geometry
		end
	end

	local function submitPath(context: Context, request: RouteNeed, brain: Brain)
		local unit, goal, targetRef = request.unit, request.goal, request.target
		local pending = brain.pending
		if pending then
			if samePoint(pending.goal, goal) and sameTarget(pending.target, targetRef) then return end
			world.invalidatePath(context, unit.id)
			brain.pending = nil
		end
		if context.activeTimeMs < brain.retryAt then return end
		brain.retryAt = context.activeTimeMs + data.ai.pathMinReplanMs
		local geometry = NavigationGeometry.capture(world, map.pathTerrainVersion, world.navigationVersion())
		local function validate(read: Read): boolean
			local current = Enemy.read(read, unit.id)
			if not current or current.hp <= 0 or not ids(read)[unit.id] or not samePoint(current.position, unit.position)
				or not NavigationGeometry.matches(read, map.pathTerrainVersion, world.navigationVersion(), geometry)
				or not open(read, map.regionAt(read, goal)) then return false end
			if targetRef then
				local target = get(options, targetRef, read)
				return target ~= nil and samePoint(approach(unit.position, target), goal)
			end
			return true
		end
		if world.requestScopedPath(context, unit.id, unit.position, goal, validate) then
			brain.pending = { goal = goal, target = targetRef, geometry = geometry }
		end
	end

	local function step(context: Context): (Player.DeathPlan?, string?, Code?)
		local denial = Player.check(world, context)
		if denial then return nil, nil, denial end
		if phaseRevision ~= context.phaseRevision then
			table.clear(brains)
			phaseRevision, spawnAt = context.phaseRevision, 0
		end
		-- Accept results against the dependencies captured by each request.
		for id, brain in brains do
			local unit = Enemy.read(world, id)
			if unit then
				pollPath(context, unit, brain)
			else
				world.invalidatePath(context, id)
				brains[id] = nil
			end
		end
		if context.activeTimeMs >= spawnAt then
			local spawns = planSpawns(options, context)
			if spawns then
				local _, failure = world.commit(context, spawns)
				if failure then return nil, nil, failure end
			end
			local _, elapsed = dayAt(context.activeTimeMs)
			local boundary = data.world.dayDurationMs
			if elapsed < data.world.daylightMs then
				boundary = data.world.daylightMs
			else
				for _, offset in difficulty.waveOffsetsMs do
					if data.world.daylightMs + offset > elapsed then
						boundary = data.world.daylightMs + offset
						break
					end
				end
			end
			spawnAt = context.activeTimeMs + math.min(data.ai.priorityActiveIntervalMs, boundary - elapsed)
		end
		local actor = playerTarget(world)
		local needs: { RouteNeed } = {}
		for _, id in Enemy.ids(world) do
			local unit = Enemy.read(world, id)
			if not unit then continue end
			if unit.impact then
				local death, operation, failure = drainImpact(options, context, id)
				if death or failure then return death, operation, failure end
				unit = assert(Enemy.read(world, id))
			end
			local brain = brains[id]
			if not brain then
				local ready: Brain = { nextThink = 0, retryAt = 0, roamOrdinal = 0 }
				brains[id] = ready
				brain = ready
			end
			if context.activeTimeMs >= brain.nextThink then
				brain.nextThink = context.activeTimeMs + nextInterval(unit, actor, brain)
				local route = brain.route
				local previousRoute: Route? = if route then table.clone(route) else nil
				local plan = think(options, context, unit, brain)
				if plan.death then return plan.death, plan.operationId, nil end
				if plan.batch then
					local _, failure = world.commit(context, plan.batch)
					if failure then
						brain.route = previousRoute
						return nil, nil, failure
					end
					if unit.population == "BOSS" then
						local death, operation, denied = drainImpact(options, context, id)
						if death or denied then return death, operation, denied end
					end
				elseif plan.request then
					table.insert(needs, plan.request)
				end
			end
		end
		for _, request in needs do submitPath(context, request, brains[request.unit.id]) end
		return nil, nil, nil
	end

	local combat = {
		candidates = function(read: Read, trace: Combat.Trace): { Combat.Target }
			local out: { Combat.Target } = {}
			local origin = point(trace.origin)
			for _, id in Enemy.ids(read) do
				local unit = assert(Enemy.read(read, id))
				local radius = map.hitRadius(read, id)
				if distance(origin, unit.position) <= trace.rangeStuds + radius
					and open(read, map.regionAt(read, unit.position))
					and (unit.population ~= "BOSS" or bossTargetable(options, read, unit, origin)) then
					local pos = unit.position
					local target: Combat.Target = { id = id, center = { pos.x, pos.y, pos.z }, radiusStuds = radius }
					table.insert(out, target)
				end
			end
			return out
		end,
		planDamage = function(read: Read, hits: { Combat.Hit }): (Batch?, Code?)
			local actor = Player.read(read)
			if not actor or actor.hp <= 0 then return nil, "INVALID_STATE" end
			return combatDamage(options, read, world.context(), hits, point(actor.position), true)
		end,
	}
	return table.freeze({
		step = step, combat = table.freeze(combat),
		planFacilityHits = function(read: Read, context: Context, actor: Point, hits: { Combat.Hit })
			return combatDamage(options, read, context, hits, actor, false)
		end,
		planRobotHit = function(read: Read, context: Context, actor: Point, targetId: string, amount: number)
			return combatDamage(options, read, context, { { targetId = targetId, damage = amount } }, actor, false)
		end,
		bossPhase = function(region: Region?): BossPhase return bossPhase(world, map, world.context().activeTimeMs, region or "A") end,
	})
end

return table.freeze(Enemy)
