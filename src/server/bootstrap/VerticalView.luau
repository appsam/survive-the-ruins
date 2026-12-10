--!strict
local Journal=require("../state/AccountJournal")

local Public = require("@game/ReplicatedStorage/Shared/protocols/GameplayView")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local State = require("@game/ReplicatedStorage/Shared/types/State")
local Building = require("../services/BuildingService")
local Craft = require("../services/CraftingService")
local Inventory = require("../services/InventoryService")
local Player = require("../services/PlayerService")
local Monetization = require("../services/MonetizationService")
local Combat = require("../services/CombatService")
local Resource = require("../services/ResourceService")
local Power = require("../services/PowerService")
local Robot = require("../services/RobotService")
local Data = require("../config/RuntimeData")
local Vertical = require("./VerticalWorld")
local World = require("../services/WorldService")
local Spatial = require("../simulation/SpatialIndex")

type View = Public.View
type Item = Public.Item
type Point = Spatial.Point
type Live = typeof(Vertical.new(nil :: never, nil :: never, nil :: never))
type Definition = { nameKo: string, category: string, form: string, stats: {
	capacityE:number?, maxDurability:number?, role: string?, outputContentIds: { string }?, gridCells: { number }?, equipSlot: State.EquipSlot?, useMs: number?, combat: { ammoId:string?, magazineCapacity: number? }?,
} }
local definitions: { [string]: Definition } = {}
local repairs: { [string]: string } = {}
for _, row in Data.content.definitions do definitions[row.id] = (row :: unknown) :: Definition end
for _, row in Data.repair.repairs do
	if row.mode == "BENCH" and type(row.stationTypeId) == "string" then repairs[row.contentId] = row.stationTypeId end
end
local builds: { Public.Build } = {}
local free: { Public.Recipe } = {}
local stationRecipes: { [string]: { Public.Recipe } } = {}
for _, row in Data.recipes.recipes do
	local def = definitions[row.outputId]
	if row.mode == "INSTANT_INVENTORY" then
		table.insert(free, { id = row.id, name = def.nameKo })
	elseif row.mode == "DIRECT_PLACEMENT" then
		local cells = assert(def.stats.gridCells)
		local grid = Data.rules.building.gridStuds
		table.insert(builds, { recipeId = row.id, contentId = row.outputId, name = def.nameKo, gridStuds = grid, width = cells[1] * grid, depth = cells[2] * grid })
	elseif type(row.stationTypeId) == "string" then
		local rows = stationRecipes[row.stationTypeId] or {}
		stationRecipes[row.stationTypeId] = rows
		table.insert(rows, { id = row.id, name = def.nameKo })
	end
end

local function item(row: Inventory.Item, slot: State.EquipSlot?): Item
	local def = definitions[row.contentId]
	local category = def.category
	local inferred: State.EquipSlot? = nil
	if category == "ARMOR" then inferred = "ARMOR" elseif category == "BAG" then inferred = "BAG"
	elseif category == "SHOE" then inferred = "SHOE" end
	return { id = row.itemId, contentId = row.contentId, name = def.nameKo, quantity = row.quantity, equipSlot = slot or inferred,
		usable = def.stats.useMs ~= nil, robot = row.robotId ~= nil, build = def.form == "INSTALL_ITEM_OR_DEPLOYED",
		durability = row.durability }
end
local function items(world: World.World, container: Inventory.Container?): { Item }
	local result: { Item } = {}
	if not container then return result end
	local indices: { number } = {}
	for slot in container.orderedSlotItemRefs do table.insert(indices, slot) end
	table.sort(indices)
	for _, slot in indices do
		local row = Inventory.readItem(world, container.orderedSlotItemRefs[slot])
		if row then table.insert(result, item(row, nil)) end
	end
	return result
end
local function dist(a: Point, b: Point): number
	return math.sqrt((a.x - b.x)^2 + (a.y - b.y)^2 + (a.z - b.z)^2)
end

local function read(world: World.World, map: Vertical.Geometry, live: Live, revision: number): View
	local context = world.context()
	local bag, capacity = Inventory.readContainer(world, "bag")
	local result: View = {
		version = Protocol.VERSION, runId = context.runId, sessionNonce = context.sessionNonce, viewRevision = revision,
		journal=Journal.view(world,context.activeTimeMs),
		items = items(world, bag), equipped = {}, bagCapacity = capacity or 0,
		quickslots = {}, freeCraft = free, builds = table.clone(builds),
	}
	result.wardrobe,result.offers=Monetization.cosmetics(world)
	for index = 1, Data.rules.inventory.quickslots do
		result.quickslots[index] = Inventory.readQuickslot(world, index) or ""
	end
	local slots: { State.EquipSlot } = { "BAG", "ARMOR", "SHOE" }
	for _, slot in slots do
		local id = Inventory.readEquipment(world, slot)
		local row = if id then Inventory.readItem(world, id) else nil
		if row then table.insert(result.equipped, item(row, slot)) end
	end
	local carried = assert(result.builds)
	if bag then
		for _, id in bag.orderedSlotItemRefs do
			local row = Inventory.readItem(world, id)
			if not row then continue end
			local def = definitions[row.contentId]
			local cells = def.stats.gridCells
			if def.form == "INSTALL_ITEM_OR_DEPLOYED" and cells then
				local grid = Data.rules.building.gridStuds
				table.insert(carried, { recipeId = "", itemId = id, contentId = row.contentId, name = def.nameKo, gridStuds = grid,
					width = grid * cells[1], depth = grid * cells[2] })
			end
		end
	end
	local function counts(container: Inventory.Container?): {[string]:number}
		local totals: {[string]:number} = {}
		if container then
			for _, id in container.orderedSlotItemRefs do
				local it = Inventory.readItem(world,id)
				if it then totals[it.contentId] = (totals[it.contentId] or 0) + it.quantity end
			end
		end
		return totals
	end
	local available = counts(bag)
	local caps: {[string]:number} = {}
	for _, group in {result.items,result.equipped} do
		for _, it in group do
			local original = Inventory.readItem(world,it.id)
			if original then caps[it.id] = definitions[original.contentId].stats.maxDurability end
		end
	end
	result.durabilityCaps = caps
	local hand = Inventory.activeHand(world)
	local combat = if hand then definitions[hand.contentId].stats.combat else nil
	if hand and combat and combat.magazineCapacity then
		result.weaponDetail = {reserve=available[combat.ammoId or ""] or 0, reloading=Combat.isReloading(world,context)}
		result.weapon = { id = hand.itemId, loaded = hand.loadedAmmo or 0, capacity = combat.magazineCapacity }
	end
	local owner = Player.read(world)
	if not owner or context.phase ~= "ACTIVE" then return result end
	local at = { x = owner.position[1], y = owner.position[2], z = owner.position[3] }
	local lootRange = Data.rules.craft.accessStuds
	for _, site in map.sites do
		if dist(at, site.point) < lootRange and map.clear(at, site.point, site.id) then
			local handle, container = live.readLootSource(world, site.id)
			if handle then
				lootRange = dist(at, site.point)
				result.loot = { id = handle, siteId = site.id, kind = "SITE", name = site.id, items = items(world, container) }
			end
		end
	end
	for _, id in Resource.dropIds(world.snapshot().slices.resources) do
		local drop = assert(Resource.readDrop(world, id))
		local p = { x = drop.position[1], y = drop.position[2], z = drop.position[3] }
		if dist(at, p) < lootRange and map.clear(at, p, id) then
			lootRange = dist(at, p)
			result.loot = { id = id, kind = drop.kind or "DROP", name = if drop.kind == "BOSS" then "보스 보상" else "떨어진 물품",
				items = items(world, Inventory.readContainer(world, id)) }
		end
	end
	local stationRange = Data.rules.craft.accessStuds
	local storageRange, facilityRange = stationRange, stationRange
	local supply = live.power()
	local meters: {Public.Meter} = {}
	if supply then
		result.power = {windowStartMs=supply.fromActiveMs, windowEndMs=supply.throughActiveMs, meters=meters}
	end
	for _, id in Building.ids(world) do
		local f = assert(Building.read(world, id))
		local p = { x = f.x, y = f.y, z = f.z }
		local length = dist(at, p)
		if not map.clear(at, p, id) then continue end
		local def = definitions[f.definitionId]
		if supply and f.hp > 0 then
			local gen, use = supply.generation[id], supply.consumption[id]
			local role = def.stats.role
			if gen or use or role == "BATTERY" or role == "CHARGER" then
				table.insert(meters, {
					facilityId=id, definitionId=f.definitionId,
					gridId=if role == "BATTERY" then id elseif gen then gen.batteryId elseif use then use.batteryId else nil,
					generatedE=if gen then gen.units / Power.unitsPerE else nil,
					consumedE=if use then use.units / Power.unitsPerE else nil,
					storedE=if role == "BATTERY" then Power.readBattery(world,id) / Power.unitsPerE else nil,
					capacityE=def.stats.capacityE, generationStatus=if gen then gen.status else nil,
					chargerSupply=if role == "CHARGER" then (if use then use.status else "IDLE") else nil,
				})
			end
		end
		if length < facilityRange then
			facilityRange = length
			local supplied = live.power()
			local consumption = if supplied then supplied.consumption[id] else nil
			result.facility = { id = id, definitionId = f.definitionId, role = def.stats.role or "", hp = f.hp,
				lightOn = if def.stats.role == "LIGHT" then f.lightEnabled == true else nil,
				production = def.stats.outputContentIds,
				battery = if def.stats.role == "BATTERY" then Power.readBattery(world, id) / Power.unitsPerE else nil,
				fuel = if def.stats.role == "OIL_GENERATOR" then Power.readOil(world, id) else nil,
				powered = if consumption then consumption.status == "POWERED" else nil }
		end
		if f.storageContainerId and length < storageRange then
			storageRange = length
			result.storage = { id = f.storageContainerId, facilityId = id, definitionId = f.definitionId,
				items = items(world, Inventory.readContainer(world, f.storageContainerId)) }
		end
		local recipes = stationRecipes[f.definitionId]
		if recipes and length < stationRange then
			stationRange = length
			local job = Craft.readJob(world, id)
			result.jobProgress = nil
			if job then
				local refunds: {Public.Refund}? = nil
				if job.status ~= "READY" then
					local rows: {Public.Refund} = {}
					for key, qty in job.consumed do
						table.insert(rows, {contentId=key, quantity=qty, destination="bag"})
					end
					table.sort(rows,function(a: Public.Refund,b: Public.Refund) return a.contentId < b.contentId end)
					local repair = if job.repairItemId then Inventory.readItem(world,job.repairItemId) else nil
					if repair then
						table.insert(rows,{contentId=repair.contentId, quantity=1, destination="bag", itemId=repair.itemId})
					end
					refunds = rows
				end
				result.jobProgress = {stationId=id, jobId=job.jobId, status=job.status,
					remainingSeconds=job.remainingActiveMs/1000, cancelReturn=refunds}
			end
			local repairItems: { Item } = {}
			if bag then
				for _, itemId in bag.orderedSlotItemRefs do
					local row = Inventory.readItem(world, itemId)
					if row and repairs[row.contentId] == f.definitionId then table.insert(repairItems, item(row, nil)) end
				end
			end
			result.station = { id = id, definitionId = f.definitionId, name = def.nameKo, light = false, recipeId = recipes[1].id,
				recipeName = recipes[1].name, recipes = recipes, repairItems = repairItems,
				jobId = if job then job.jobId else nil, ready = if job then job.status == "READY" else nil }
		end
	end
	local robotRange = Data.rules.robot.interactionRangeStuds
	for _, id in Robot.ids(world) do
		local robot = assert(Robot.readRobot(world, id))
		local p = robot.position
		if p and dist(at, p) < robotRange and map.clear(at, p, nil) then
			robotRange = dist(at, p)
			local charge = robot.charge
			result.robot = { storageWaitReason=Robot.storageWaitReason(world, robot),
				chargeStationId=if charge then charge.stationId else nil,
				chargeStage=if not charge then nil elseif charge.dockedAt then "DOCKED"
					elseif charge.arrivedAt then "QUEUED" elseif charge.stationId then "APPROACH" else "REQUESTED", id = id, customName = robot.name, name = robot.name or definitions[robot.definitionId].nameKo,
				hp = robot.hp, mode = robot.mode, status = robot.activity, definitionId = robot.definitionId,
				resourceId=robot.resourceId,storageId=robot.storageId,targetId=robot.producerType or robot.barrierId, cargo=items(world,Inventory.readContainer(world,"cargo:" .. id)),
				enabled = robot.enabled, energy = math.round(Power.readRobotEnergy(world, id, robot.definitionId) / Power.unitsPerE) }
		end
	end
	local bot = result.robot
	if bot then
		local options = {enabled=bot.definitionId=="BOT-01" or bot.definitionId=="BOT-02" or bot.definitionId=="BOT-05",
			producers={} :: {{definitionId:string,outputs:{string}}},storages={} :: {{id:string,name:string,definitionId:string?}}}
		local seen: {[string]:boolean} = {}
		for _,id in Building.ids(world) do
			local f=assert(Building.read(world,id))
			if f.hp<=0 then continue end
			if f.storageContainerId then table.insert(options.storages,{id=f.storageContainerId,definitionId=f.definitionId,name=definitions[f.definitionId].nameKo}) end
			local outputs=definitions[f.definitionId].stats.outputContentIds
			if outputs and not seen[f.definitionId] then
				seen[f.definitionId]=true
				table.insert(options.producers,{definitionId=f.definitionId,outputs=outputs})
			end
		end
		result.collectOptions=options
	end
	local book = {}
	local stored: {[string]:number} = if result.storage then counts(Inventory.readContainer(world,result.storage.id)) else {}
	for _,recipe in Data.recipes.recipes do
		local ingredients: {{contentId:string, required:number, bag:number, storage:number?}} = {}
		for _,pair in recipe.materials do
			local content = pair[1] :: string
			table.insert(ingredients,{contentId=content, required=pair[2] :: number, bag=available[content] or 0, storage=stored[content] or 0})
		end
		table.insert(book,{id=recipe.id,outputId=recipe.outputId,stationTypeId=if type(recipe.stationTypeId)=="string" then recipe.stationTypeId else nil,
			durationSeconds=recipe.durationMs/1000,ingredients=ingredients})
	end
	result.recipeBook=book
	return result
end

return table.freeze({ read = read })
