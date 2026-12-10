--!strict

local Ids = require("@game/ReplicatedStorage/Shared/types/Ids")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local State = require("@game/ReplicatedStorage/Shared/types/State")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local RuntimeData = require("../config/RuntimeData")
local ChangeSet = require("../state/ChangeSet")
local Coordinator = require("../state/Coordinator")
local ServerState = require("../state/ServerState")

local Inventory = {}
local MAX_INTEGER = 9007199254740991
local BAG_ID = "bag"
local LOADOUT = "loadout"
local rules = RuntimeData.rules.inventory

type Code = Protocol.Code
type ReadPort = Coordinator.ReadPort
type Slot = State.EquipSlot
type Quantities = { [Ids.ContentId]: number }
export type Kind = "BAG" | "STORAGE" | "LOOT" | "DROP" | "JOB_INPUT" | "JOB_OUTPUT" | "BOSS_REWARD"
	| "ROBOT_CARGO" | "PRODUCTION" | "FUEL"
export type Location = { kind: "CONTAINER", containerId: Ids.ContainerId }
	| { kind: "EQUIPMENT", equipSlot: Slot }
	| { kind: "DEPLOYED" | "DESTROYED" }
export type Item = ServerState.ItemRecord & { location: Location }
export type Container = {
	containerId: Ids.ContainerId, kind: Kind, ownerRef: string, baseCapacity: number,
	orderedSlotItemRefs: { [number]: Ids.ItemId }, accepted: { [Ids.ContentId]: boolean }?,
	autoFilter: { [Ids.ContentId]: boolean }?,
}
type Loadout = {
	equipment: { [Slot]: Ids.ItemId }, quickslots: { [number]: Ids.ItemId },
	inventoryPass: boolean, storagePass: boolean,
}
export type Entitlement = "OWNED" | "NOT_OWNED" | "UNAVAILABLE"
export type Open = {
	read kind: "OPEN", read containerKind: Kind, read containerId: Ids.ContainerId, read ownerRef: string,
	read definitionId: Ids.ContentId?, read slots: number?,
}
export type Transfer = {
	read kind: "TRANSFER", read from: Ids.ContainerId, read to: Ids.ContainerId, read itemId: Ids.ItemId, read quantity: number,
	read toSlot: number?, read partial: boolean?, read automatic: boolean?,
}
export type Grant = {
	read kind: "GRANT", read to: Ids.ContainerId, read contentId: Ids.ContentId, read quantity: number,
	read robotId: Ids.RobotId?, read cost: Quantities?, read initialDurability: number?,
}
export type Operation = Open | Transfer | Grant
	| { read kind: "TAKE_ALL", read from: Ids.ContainerId, read to: Ids.ContainerId }
	| { read kind: "REMOVE_EMPTY_DROP", read containerId: Ids.ContainerId }
	| { read kind: "REMOVE_EMPTY_FACILITY_CONTAINER", read containerId: Ids.ContainerId, read facilityId: Ids.FacilityId }
	| { read kind: "EXPIRE_DROPPED_ROBOT", read containerId: Ids.ContainerId, read robotId: Ids.RobotId }
	| { read kind: "CONSUME", read sources: { Ids.ContainerId }, read materials: Quantities }
	| { read kind: "CONSUME_ITEM", read from: Ids.ContainerId, read itemId: Ids.ItemId, read quantity: number }
	| { read kind: "EQUIP", read itemId: Ids.ItemId, read slot: Slot }
	| { read kind: "UNEQUIP", read slot: Slot }
	| { read kind: "QUICKSLOT", read index: number, read itemId: Ids.ItemId? }
	| { read kind: "FILTER", read containerId: Ids.ContainerId, read allowed: { Ids.ContentId }? }
	| { read kind: "ENTITLEMENTS", read inventory: Entitlement, read storage: Entitlement }
	| { read kind: "WEAR", read itemId: Ids.ItemId, read by: number }
	| { read kind: "RESTORE", read itemId: Ids.ItemId }
	| { read kind: "RELOAD" | "FIRE", read itemId: Ids.ItemId, read rounds: number }
	| { read kind: "DEPLOY", read itemId: Ids.ItemId }
	| { read kind: "RECALL" | "DESTROY_ROBOT", read robotId: Ids.RobotId }
export type Outcome = { acceptedQuantity: number, remainingQuantity: number }
type ReadKey = (string) -> Value.Data?
type Change = { nextValue: Value.Data? }
type Draft = { read: ReadKey, write: (string, Value.Data?) -> () }

type Stats = {
	read maxDurability: number?, read inventorySlots: number?, read slots: number?,
	read cargoUnits: number?, read outputBufferUnits: number?, read outputContentIds: { string }?,
	read unusedFuelMaxUnits: number?, read fuelId: string?, read role: string?,
	read harvest: unknown, read explore: unknown, read repairRangeStuds: number?,
	read combat: { read ammoId: string?, read magazineCapacity: number?, read initialLoadedAmmo: number? }?,
}
type Definition = { read id: string, read category: string, read form: string, read stackLimit: unknown, read stats: Stats }
local definitions: { [string]: Definition } = {}
for _, raw in RuntimeData.content.definitions do
	local definition = (raw :: unknown) :: Definition
	definitions[definition.id] = definition
end

local inventoryBonus, storageBonus = 0, 0
for _, pass in RuntimeData.products.passes do
	local benefit = (pass.benefit :: unknown) :: { [string]: unknown }
	if pass.key == "PASS_INV_06" then
		inventoryBonus = benefit.inventoryBonusSlots :: number
	elseif pass.key == "PASS_STORAGE_12" then
		storageBonus = benefit.storageBonusSlots :: number
	end
end

local function validQuantity(quantity: number): boolean
	return Value.integer(quantity, 1, MAX_INTEGER)
end

local function itemKey(id: string): string return "item:" .. id end
local function containerKey(id: string): string return "container:" .. id end
local function robotKey(id: string): string return "robot:" .. id end
local function cargoId(id: string): string return "cargo:" .. id end

local function getItem(read: ReadKey, id: string): Item?
	return (read(itemKey(id)) :: unknown) :: Item?
end

local function getContainer(read: ReadKey, id: string): Container?
	return (read(containerKey(id)) :: unknown) :: Container?
end

local function getLoadout(read: ReadKey): Loadout
	local loaded = (read(LOADOUT) :: unknown) :: Loadout?
	return loaded or { equipment = {}, quickslots = {}, inventoryPass = false, storagePass = false }
end

local function writeItem(draft: Draft, item: Item)
	draft.write(itemKey(item.itemId), (item :: unknown) :: Value.Data)
end

local function writeContainer(draft: Draft, container: Container)
	draft.write(containerKey(container.containerId), (container :: unknown) :: Value.Data)
end

local function writeLoadout(draft: Draft, loadout: Loadout)
	draft.write(LOADOUT, (loadout :: unknown) :: Value.Data)
end

local function inContainer(item: Item, containerId: string): boolean
	return item.location.kind == "CONTAINER" and item.location.containerId == containerId
end

local function sortedKeys<T, V>(entries: { [T]: V }, less: (T, T) -> boolean): { T }
	local keys: { T } = {}
	for key in entries do
		table.insert(keys, key)
	end
	table.sort(keys, less)
	return keys
end

local function slots(container: Container): { number }
	return sortedKeys(container.orderedSlotItemRefs, function(a: number, b: number) return a < b end)
end

local function findSlot(container: Container, id: string): number?
	for slot, itemId in container.orderedSlotItemRefs do
		if itemId == id then
			return slot
		end
	end
	return nil
end

local function stackLimit(item: Item): number
	return definitions[item.contentId].stackLimit :: number
end

local function capacity(read: ReadKey, container: Container): number
	local loadout = getLoadout(read)
	if container.kind == "BAG" then
		local bagId = loadout.equipment.BAG
		local bag = if bagId then getItem(read, bagId) else nil
		local base = if bag then definitions[bag.contentId].stats.inventorySlots else container.baseCapacity
		return (base or container.baseCapacity) + (if loadout.inventoryPass then inventoryBonus else 0)
	elseif container.kind == "STORAGE" and loadout.storagePass then
		return container.baseCapacity + storageBonus
	end
	return container.baseCapacity
end

local function unitBased(container: Container): boolean
	return container.kind == "ROBOT_CARGO" or container.kind == "PRODUCTION" or container.kind == "FUEL"
end

local function usage(read: ReadKey, container: Container): number
	local used = 0
	local units = unitBased(container)
	for _, itemId in container.orderedSlotItemRefs do
		local item = assert(getItem(read, itemId), "container references missing item")
		assert(inContainer(item, container.containerId), "container and item location disagree")
		used += if units then item.quantity else 1
	end
	return used
end

local function freeSlot(refs: { [number]: Ids.ItemId }, limit: number): number?
	for slot = 1, limit do
		if refs[slot] == nil then
			return slot
		end
	end
	return nil
end

local function copyContainer(container: Container): Container
	local copy = table.clone(container)
	copy.orderedSlotItemRefs = table.clone(container.orderedSlotItemRefs)
	return copy
end

local function retargetQuickslots(draft: Draft, original: string, replacement: string?)
	local previous = getLoadout(draft.read)
	local quickslots: { [number]: Ids.ItemId }? = nil
	for index, itemId in previous.quickslots do
		if itemId == original then
			local updated = quickslots or table.clone(previous.quickslots)
			updated[index] = replacement
			quickslots = updated
		end
	end
	if quickslots then
		local changed = table.clone(previous)
		changed.quickslots = quickslots
		writeLoadout(draft, changed)
	end
end

local function openContainer(draft: Draft, op: Open): Code?
	if not Value.isId(op.containerId) or #op.containerId > 118 or not Value.isId(op.ownerRef) then
		return "BAD_REQUEST"
	end
	if getContainer(draft.read, op.containerId) then
		return "CONFLICT"
	end
	local definition = if op.definitionId then definitions[op.definitionId] else nil
	local base, accepted = op.slots, nil :: { [string]: boolean }?
	if op.containerKind == "BAG" then
		if op.containerId ~= BAG_ID then
			return "INVALID_TARGET"
		end
		base = rules.baseSlots
	elseif op.containerKind == "STORAGE" then
		base = if definition and definition.stats.role == "STORAGE" then definition.stats.slots else nil
	elseif op.containerKind == "ROBOT_CARGO" then
		local assignedItemId = draft.read(robotKey(op.ownerRef))
		local robot = if type(assignedItemId) == "string" then getItem(draft.read, assignedItemId) else nil
		if robot == nil or robot.location.kind ~= "DEPLOYED" or op.containerId ~= cargoId(op.ownerRef) then
			return "INVALID_TARGET"
		end
		base = definitions[robot.contentId].stats.cargoUnits
	elseif op.containerKind == "FUEL" then
		local fuel = if definition then definition.stats.fuelId else nil
		base = if definition and fuel then definition.stats.unusedFuelMaxUnits else nil
		if fuel then
			accepted = { [fuel] = true }
		end
	elseif op.containerKind == "PRODUCTION" then
		local outputs = if definition then definition.stats.outputContentIds else nil
		base = if definition and outputs then definition.stats.outputBufferUnits else nil
		if outputs then
			local allowed: { [string]: boolean } = {}
			for _, contentId in outputs do
				allowed[contentId] = true
			end
			accepted = allowed
		end
	end
	if base == nil or not validQuantity(base) then
		return "INVALID_TARGET"
	end
	writeContainer(draft, { containerId = op.containerId, kind = op.containerKind, ownerRef = op.ownerRef,
		baseCapacity = base, orderedSlotItemRefs = {}, accepted = accepted })
	return nil
end

local function mayReceive(container: Container, contentId: string, automatic: boolean?): boolean
	return (container.accepted == nil or container.accepted[contentId] == true)
		and (not automatic or container.autoFilter == nil or container.autoFilter[contentId] == true)
end

local function initialItem(id: string, definition: Definition, quantity: number, container: string): Item
	local combat = definition.stats.combat
	local item: Item = {
		itemId = id, contentId = definition.id, quantity = quantity,
		durability = definition.stats.maxDurability, loadedAmmo = if combat then combat.initialLoadedAmmo else nil,
		location = { kind = "CONTAINER", containerId = container },
	}
	return item
end

local function mintId(draft: Draft, newId: () -> string): string?
	local id = newId()
	if Value.isId(id) and #id <= 120 and getItem(draft.read, id) == nil then
		return id
	end
	return nil
end

local function consumeItem(draft: Draft, containerId: string, itemId: string, quantity: number): Code?
	local container, item = getContainer(draft.read, containerId), getItem(draft.read, itemId)
	if container == nil or item == nil or not inContainer(item, containerId) or item.robotId ~= nil then
		return "INVALID_TARGET"
	end
	if not validQuantity(quantity) then
		return "BAD_REQUEST"
	end
	if item.quantity < quantity then
		return "INSUFFICIENT_ITEMS"
	end
	if item.quantity == quantity then
		local nextContainer = copyContainer(container)
		local slot = assert(findSlot(container, itemId), "owned item missing its slot")
		nextContainer.orderedSlotItemRefs[slot] = nil
		writeContainer(draft, nextContainer)
		draft.write(itemKey(itemId), nil)
		retargetQuickslots(draft, itemId, nil)
	else
		local changed = table.clone(item)
		changed.quantity -= quantity
		writeItem(draft, changed)
	end
	return nil
end

local function consume(draft: Draft, sources: { string }, materials: Quantities): Code?
	local checked: { [string]: boolean } = {}
	for _, id in sources do
		if checked[id] or getContainer(draft.read, id) == nil then
			return "INVALID_TARGET"
		end
		checked[id] = true
	end
	for _, contentId in sortedKeys(materials, function(a: string, b: string) return a < b end) do
		local remaining = materials[contentId]
		if not validQuantity(remaining) or definitions[contentId] == nil then
			return "BAD_REQUEST"
		end
		for _, id in sources do
			local container = assert(getContainer(draft.read, id))
			for _, slot in slots(container) do
				local itemId = container.orderedSlotItemRefs[slot]
				local item = assert(getItem(draft.read, itemId))
				if item.contentId == contentId and item.robotId == nil then
					local count = math.min(remaining, item.quantity)
					local err = consumeItem(draft, id, itemId, count)
					if err then
						return err
					end
					remaining -= count
					if remaining == 0 then
						break
					end
				end
			end
			if remaining == 0 then
				break
			end
		end
		if remaining > 0 then
			return "INSUFFICIENT_ITEMS"
		end
	end
	return nil
end

type Insert = {
	quantity: number, toSlot: number?, sourceSlot: number?, keepId: boolean?,
}
type Placement = { count: number, firstMerge: string?, keptId: boolean }

local function insert(draft: Draft, destination: Container, item: Item, insertSpec: Insert, newId: () -> string): (Placement?, Code?)
	local limit = capacity(draft.read, destination)
	local used = usage(draft.read, destination)
	local currentSlot = insertSpec.sourceSlot
	local sameContainer = currentSlot ~= nil
	local units = unitBased(destination)
	local wanted = insertSpec.quantity
	local toSlot = insertSpec.toSlot
	if toSlot ~= nil and (not Value.integer(toSlot, 1, MAX_INTEGER) or toSlot == currentSlot or toSlot > limit) then
		return nil, "INVALID_TARGET"
	end
	if not sameContainer and used > limit then
		return nil, "INVENTORY_FULL"
	end
	if units and not sameContainer then
		wanted = math.min(wanted, limit - used)
	end
	local container = copyContainer(destination)
	local refs = container.orderedSlotItemRefs
	local maxStack = stackLimit(item)
	local candidates = if toSlot then { toSlot } else slots(container)
	local remaining = wanted
	local firstMerge: string? = nil
	for _, slot in candidates do
		if remaining == 0 then
			break
		end
		local existingId = refs[slot]
		local existing = if existingId and slot ~= currentSlot then getItem(draft.read, existingId) else nil
		if existing and existing.contentId == item.contentId and maxStack > 1 then
			local count = math.min(remaining, maxStack - existing.quantity)
			if count > 0 then
				local changed = table.clone(existing)
				changed.quantity += count
				writeItem(draft, changed)
				firstMerge = firstMerge or existing.itemId
				remaining -= count
			end
		end
	end

	local keptId = false
	while remaining > 0 do
		local count = math.min(remaining, maxStack)
		local reuse = insertSpec.keepId and wanted == item.quantity and count == remaining
		local canMakeSlot = units or used < limit or (sameContainer and reuse)
		local slot = if not canMakeSlot then nil else toSlot or freeSlot(refs, if units then used + 1 else limit)
		if slot == nil or refs[slot] ~= nil then
			break
		end
		local id = if reuse then item.itemId else mintId(draft, newId)
		if id == nil then
			return nil, "CONFLICT"
		end
		local placed = table.clone(item)
		placed.itemId = id
		placed.quantity = count
		placed.location = { kind = "CONTAINER", containerId = container.containerId }
		writeItem(draft, placed)
		refs[slot] = id
		used += if units then count else 1
		remaining -= count
		keptId = keptId or reuse == true
	end
	local count = wanted - remaining
	if count == 0 then
		return nil, "INVENTORY_FULL"
	end
	if keptId and currentSlot then
		refs[currentSlot] = nil
	end
	writeContainer(draft, container)
	return { count = count, firstMerge = firstMerge, keptId = keptId }, nil
end

local function transfer(draft: Draft, op: Transfer, newId: () -> string): (Outcome?, Code?)
	local source, destination = getContainer(draft.read, op.from), getContainer(draft.read, op.to)
	local item = getItem(draft.read, op.itemId)
	if source == nil or destination == nil or item == nil or not inContainer(item, op.from) then
		return nil, "INVALID_TARGET"
	end
	if not validQuantity(op.quantity) or op.quantity > item.quantity or (op.from == op.to and op.toSlot == nil) then
		return nil, "BAD_REQUEST"
	end
	if not mayReceive(destination, item.contentId, op.automatic) then
		return nil, "BLOCKED"
	end
	local fromSlot = assert(findSlot(source, item.itemId), "owned item missing its slot")
	local spec: Insert = {
		quantity = op.quantity, toSlot = op.toSlot, keepId = true,
		sourceSlot = if op.from == op.to then fromSlot else nil,
	}
	local moved, err = insert(draft, destination, item, spec, newId)
	if moved == nil then
		return nil, err
	end
	if moved.count < op.quantity and not op.partial then
		return nil, "INVENTORY_FULL"
	end

	if moved.count == item.quantity then
		if op.from ~= op.to or not moved.keptId then
			local updated = copyContainer(assert(getContainer(draft.read, op.from)))
			updated.orderedSlotItemRefs[fromSlot] = nil
			writeContainer(draft, updated)
		end
		if not moved.keptId then
			draft.write(itemKey(item.itemId), nil)
		end
		if op.from == BAG_ID and (op.to ~= BAG_ID or not moved.keptId) then
			retargetQuickslots(draft, item.itemId, if op.to == BAG_ID then moved.firstMerge else nil)
		end
	else
		local rest = table.clone(item)
		rest.quantity -= moved.count
		writeItem(draft, rest)
	end
	return { acceptedQuantity = moved.count, remainingQuantity = op.quantity - moved.count }, nil
end

local function takeAll(draft: Draft, from: string, to: string, newId: () -> string): (Outcome?, Code?)
	local source = getContainer(draft.read, from)
	if source == nil or from == to then
		return nil, "INVALID_TARGET"
	end
	local accepted, remaining = 0, 0
	for _, slot in slots(source) do
		local item = assert(getItem(draft.read, source.orderedSlotItemRefs[slot]))
		local moved, err = transfer(draft, {
			kind = "TRANSFER", from = from, to = to, itemId = item.itemId, quantity = item.quantity, partial = true,
		}, newId)
		if moved then
			accepted += moved.acceptedQuantity
			remaining += moved.remainingQuantity
		elseif err == "INVENTORY_FULL" then
			remaining += item.quantity
		else
			return nil, err
		end
	end
	if accepted == 0 then
		return nil, if remaining > 0 then "INVENTORY_FULL" else "INVALID_STATE"
	end
	if accepted > MAX_INTEGER or remaining > MAX_INTEGER then
		return nil, "BAD_REQUEST"
	end
	return { acceptedQuantity = accepted, remainingQuantity = remaining }, nil
end

local function grant(draft: Draft, op: Grant, newId: () -> string): Code?
	local container, definition = getContainer(draft.read, op.to), definitions[op.contentId]
	if container == nil or definition == nil or type(definition.stackLimit) ~= "number" then
		return "INVALID_TARGET"
	end
	if not validQuantity(op.quantity) or not mayReceive(container, op.contentId, false) then
		return "BAD_REQUEST"
	end
	local durability, maximum = op.initialDurability, definition.stats.maxDurability
	if durability ~= nil and (maximum == nil or not Value.integer(durability, 0, maximum)) then
		return "BAD_REQUEST"
	end
	local robot = op.robotId
	local robotDefinition = definition.form == "ROBOT_PORTABLE_OR_DEPLOYED"
	if robotDefinition ~= (robot ~= nil) or (robot and (not Value.isId(robot) or #robot > 110 or op.quantity ~= 1)) then
		return "BAD_REQUEST"
	end
	if robot and draft.read(robotKey(robot)) ~= nil then
		return "CONFLICT"
	end
	local isInstallItem = definition.form == "INSTALL_ITEM_OR_DEPLOYED"
	if isInstallItem ~= (op.cost ~= nil) then
		return "BAD_REQUEST"
	end
	if op.cost then
		if next(op.cost) == nil then
			return "BAD_REQUEST"
		end
		for contentId, amount in op.cost do
			if definitions[contentId] == nil or not validQuantity(amount) then
				return "BAD_REQUEST"
			end
		end
	end
	local template = initialItem("", definition, op.quantity, op.to)
	if durability ~= nil then
		template.durability = durability
	end
	template.constructionCostSnapshot = if op.cost then table.clone(op.cost) else nil
	template.robotId = robot
	if robot then
		local id = mintId(draft, newId)
		if id == nil then
			return "CONFLICT"
		end
		template.itemId = id
	end
	local placed, err = insert(draft, container, template, { quantity = op.quantity, keepId = robot ~= nil }, newId)
	if placed == nil then
		return err
	end
	if placed.count ~= op.quantity then
		return "INVENTORY_FULL"
	end
	if robot then
		draft.write(robotKey(robot), template.itemId)
	end
	return nil
end

local function planEquip(draft: Draft, slot: Slot, id: string?): Code?
	local bag = getContainer(draft.read, BAG_ID)
	if bag == nil then
		return "NOT_READY"
	end
	local loadout = getLoadout(draft.read)
	local previousId = loadout.equipment[slot]
	local current = if id then getItem(draft.read, id) else nil
	if id and (current == nil or not inContainer(current, BAG_ID)
		or definitions[current.contentId].category ~= slot or current.quantity ~= 1) then
		return "INVALID_TARGET"
	end
	if id == nil and previousId == nil then
		return "INVALID_STATE"
	end
	local priorCapacity = capacity(draft.read, bag)
	local priorUse = usage(draft.read, bag)
	local desired = copyContainer(bag)
	local nextLoadout = table.clone(loadout)
	nextLoadout.equipment = table.clone(loadout.equipment)
	nextLoadout.equipment[slot] = id
	writeLoadout(draft, nextLoadout)
	local newCapacity = capacity(draft.read, bag)
	local freed: number? = nil
	if current then
		freed = assert(findSlot(bag, current.itemId))
		desired.orderedSlotItemRefs[freed] = nil
		local equipped = table.clone(current)
		equipped.location = { kind = "EQUIPMENT", equipSlot = slot }
		writeItem(draft, equipped)
		retargetQuickslots(draft, current.itemId, nil)
	end

	local available = slots(desired)
	local finalCount = #available + (if previousId then 1 else 0)
	if finalCount > newCapacity and (newCapacity < priorCapacity or finalCount > priorUse) then
		return "INVENTORY_FULL"
	end
	if newCapacity < priorCapacity then
		local compacted: { [number]: string } = {}
		for _, occupied in available do
			table.insert(compacted, desired.orderedSlotItemRefs[occupied])
		end
		desired.orderedSlotItemRefs = compacted
		freed = nil
	end
	if previousId then
		local previous = assert(getItem(draft.read, previousId))
		local place = freed or freeSlot(desired.orderedSlotItemRefs, newCapacity)
		if place == nil then
			return "INVENTORY_FULL"
		end
		local returned = table.clone(previous)
		returned.location = { kind = "CONTAINER" :: "CONTAINER", containerId = BAG_ID }
		desired.orderedSlotItemRefs[place] = previousId
		writeItem(draft, returned)
	end
	writeContainer(draft, desired)
	return nil
end

local function setQuickslot(draft: Draft, index: number, itemId: string?): Code?
	if not Value.integer(index, 1, rules.quickslots) then
		return "BAD_REQUEST"
	end
	local item = if itemId then getItem(draft.read, itemId) else nil
	if itemId and (item == nil or not inContainer(item, BAG_ID)) then
		return "INVALID_TARGET"
	end
	local old = getLoadout(draft.read)
	if old.quickslots[index] ~= itemId then
		local nextLoadout = table.clone(old)
		nextLoadout.quickslots = table.clone(old.quickslots)
		nextLoadout.quickslots[index] = itemId
		writeLoadout(draft, nextLoadout)
	end
	return nil
end

local function setEntitlements(draft: Draft, inventory: Entitlement, storage: Entitlement)
	local previous = getLoadout(draft.read)
	local nextLoadout = table.clone(previous)
	if inventory ~= "UNAVAILABLE" then
		nextLoadout.inventoryPass = inventory == "OWNED"
	end
	if storage ~= "UNAVAILABLE" then
		nextLoadout.storagePass = storage == "OWNED"
	end
	if nextLoadout.inventoryPass ~= previous.inventoryPass or nextLoadout.storagePass ~= previous.storagePass then
		writeLoadout(draft, nextLoadout)
	end
end

local function setFilter(draft: Draft, id: string, allowed: { string }?): Code?
	local container = getContainer(draft.read, id)
	if container == nil or container.kind ~= "STORAGE" then
		return "INVALID_TARGET"
	end
	local filter: { [string]: boolean }? = nil
	if allowed then
		local set: { [string]: boolean } = {}
		for _, contentId in allowed do
			if definitions[contentId] == nil or set[contentId] then
				return "BAD_REQUEST"
			end
			set[contentId] = true
		end
		filter = set
	end
	local nextContainer = table.clone(container)
	nextContainer.autoFilter = filter
	writeContainer(draft, nextContainer)
	return nil
end

local function condition(draft: Draft, kind: "WEAR" | "RESTORE", itemId: string, by: number?): Code?
	local item = getItem(draft.read, itemId)
	local location = if item then item.location else nil
	if item == nil or item.durability == nil or location == nil then
		return "INVALID_TARGET"
	end
	local maximum = definitions[item.contentId].stats.maxDurability
	if maximum == nil then
		return "INVALID_TARGET"
	end
	local nextItem = table.clone(item)
	if kind == "WEAR" then
		if not inContainer(item, BAG_ID) and location.kind ~= "EQUIPMENT" then
			return "INVALID_TARGET"
		end
		if by == nil or not validQuantity(by) then
			return "BAD_REQUEST"
		end
		if item.durability == 0 then
			return "DURABILITY_ZERO"
		end
		nextItem.durability = math.max(item.durability - by, 0)
	else
		local source = if location.kind == "CONTAINER" then getContainer(draft.read, location.containerId) else nil
		if source == nil or source.kind ~= "JOB_INPUT" or item.durability == maximum then
			return "INVALID_STATE"
		end
		nextItem.durability = maximum
	end
	writeItem(draft, nextItem)
	return nil
end

local function ammunition(draft: Draft, operation: "FIRE" | "RELOAD", itemId: string, rounds: number): Code?
	local item = getItem(draft.read, itemId)
	if item == nil or item.loadedAmmo == nil or not inContainer(item, BAG_ID) then
		return "INVALID_TARGET"
	end
	local stats = definitions[item.contentId].stats.combat
	if stats == nil or stats.ammoId == nil or stats.magazineCapacity == nil then
		return "INVALID_TARGET"
	end
	if not validQuantity(rounds) then
		return "BAD_REQUEST"
	end
	if item.durability == 0 then
		return "DURABILITY_ZERO"
	end
	local nextItem = table.clone(item)
	if operation == "RELOAD" then
		if rounds > stats.magazineCapacity - item.loadedAmmo then
			return "INVALID_STATE"
		end
		local err = consume(draft, { BAG_ID }, { [stats.ammoId] = rounds })
		if err then
			return err
		end
		nextItem.loadedAmmo = item.loadedAmmo + rounds
	else
		if rounds > item.loadedAmmo then
			return "AMMO_EMPTY"
		end
		nextItem.loadedAmmo = item.loadedAmmo - rounds
	end
	writeItem(draft, nextItem)
	return nil
end

local function deploy(draft: Draft, id: string): Code?
	local bag, item = getContainer(draft.read, BAG_ID), getItem(draft.read, id)
	if bag == nil or item == nil or not inContainer(item, BAG_ID)
		or item.robotId == nil or draft.read(robotKey(item.robotId)) ~= id then
		return "INVALID_TARGET"
	end
	local nextBag = copyContainer(bag)
	local slot = assert(findSlot(bag, id))
	nextBag.orderedSlotItemRefs[slot] = nil
	writeContainer(draft, nextBag)
	local deployed = table.clone(item)
	deployed.location = { kind = "DEPLOYED" }
	writeItem(draft, deployed)
	retargetQuickslots(draft, id, nil)
	return nil
end

local function finishRobot(draft: Draft, kind: "RECALL" | "DESTROY_ROBOT", id: string, newId: () -> string): Code?
	local itemId = draft.read(robotKey(id))
	local item = if type(itemId) == "string" then getItem(draft.read, itemId) else nil
	if item == nil or item.location.kind ~= "DEPLOYED" then
		return "INVALID_TARGET"
	end
	local cargo = getContainer(draft.read, cargoId(id))
	if cargo and next(cargo.orderedSlotItemRefs) ~= nil then
		return "BLOCKED"
	end
	if kind == "RECALL" then
		local bag = getContainer(draft.read, BAG_ID)
		if bag == nil then
			return "NOT_READY"
		end
		local _, err = insert(draft, bag, item, { quantity = 1, keepId = true }, newId)
		if err then
			return err
		end
	else
		local destroyed = table.clone(item)
		destroyed.location = { kind = "DESTROYED" }
		writeItem(draft, destroyed)
	end
	if cargo then
		draft.write(containerKey(cargo.containerId), nil)
	end
	return nil
end

local function expireDroppedRobot(draft: Draft, containerId: string, id: string): Code?
	local container, itemId = getContainer(draft.read, containerId), draft.read(robotKey(id))
	local item = if type(itemId) == "string" then getItem(draft.read, itemId) else nil
	if not container or container.kind ~= "DROP" or not item or item.robotId ~= id
		or not inContainer(item, containerId) or getContainer(draft.read, cargoId(id)) then
		return "INVALID_TARGET"
	end
	local slot = findSlot(container, item.itemId)
	if not slot then return "CONFLICT" end
	local emptied = copyContainer(container)
	emptied.orderedSlotItemRefs[slot] = nil
	writeContainer(draft, emptied)
	draft.write(itemKey(item.itemId), nil)
	draft.write(robotKey(id), nil)
	return nil
end

local function apply(draft: Draft, operation: Operation, newId: () -> string): (Code?, Outcome?)
	if operation.kind == "OPEN" then
		return openContainer(draft, operation), nil
	elseif operation.kind == "TRANSFER" then
		local moved, err = transfer(draft, operation, newId)
		return err, moved
	elseif operation.kind == "TAKE_ALL" then
		local moved, err = takeAll(draft, operation.from, operation.to, newId)
		return err, moved
	elseif operation.kind == "EXPIRE_DROPPED_ROBOT" then
		return expireDroppedRobot(draft, operation.containerId, operation.robotId), nil
	elseif operation.kind == "REMOVE_EMPTY_DROP" or operation.kind == "REMOVE_EMPTY_FACILITY_CONTAINER" then
		local container = getContainer(draft.read, operation.containerId)
		if container == nil then return "INVALID_TARGET", nil end
		if operation.kind == "REMOVE_EMPTY_DROP" then
			if container.kind ~= "DROP" then return "INVALID_TARGET", nil end
		elseif container.ownerRef ~= operation.facilityId or not (container.kind == "STORAGE"
			or container.kind == "FUEL" or container.kind == "JOB_INPUT" or container.kind == "JOB_OUTPUT"
			or container.kind == "PRODUCTION") then
			return "INVALID_TARGET", nil
		end
		if next(container.orderedSlotItemRefs) ~= nil then
			return "INVALID_STATE", nil
		end
		draft.write(containerKey(operation.containerId), nil)
		return nil, nil
	elseif operation.kind == "GRANT" then
		return grant(draft, operation, newId), nil
	elseif operation.kind == "CONSUME" then
		return consume(draft, operation.sources, operation.materials), nil
	elseif operation.kind == "CONSUME_ITEM" then
		return consumeItem(draft, operation.from, operation.itemId, operation.quantity), nil
	elseif operation.kind == "EQUIP" then
		return planEquip(draft, operation.slot, operation.itemId), nil
	elseif operation.kind == "UNEQUIP" then
		return planEquip(draft, operation.slot, nil), nil
	elseif operation.kind == "QUICKSLOT" then
		return setQuickslot(draft, operation.index, operation.itemId), nil
	elseif operation.kind == "FILTER" then
		return setFilter(draft, operation.containerId, operation.allowed), nil
	elseif operation.kind == "ENTITLEMENTS" then
		setEntitlements(draft, operation.inventory, operation.storage)
		return nil, nil
	elseif operation.kind == "WEAR" then
		return condition(draft, "WEAR", operation.itemId, operation.by), nil
	elseif operation.kind == "RESTORE" then
		return condition(draft, "RESTORE", operation.itemId, nil), nil
	elseif operation.kind == "FIRE" or operation.kind == "RELOAD" then
		return ammunition(draft, operation.kind, operation.itemId, operation.rounds), nil
	elseif operation.kind == "DEPLOY" then
		return deploy(draft, operation.itemId), nil
	elseif operation.kind == "RECALL" or operation.kind == "DESTROY_ROBOT" then
		return finishRobot(draft, operation.kind, operation.robotId, newId), nil
	end
	return "BAD_REQUEST", nil
end

local function reader(read: ReadPort): ReadKey
	return function(key) return read.read("inventory", key) end
end

function Inventory.readItem(read: ReadPort, id: Ids.ItemId): Item?
	return getItem(reader(read), id)
end

function Inventory.readContainer(read: ReadPort, id: Ids.ContainerId): (Container?, number?, number?)
	local lookup = reader(read)
	local container = getContainer(lookup, id)
	if container == nil then
		return nil, nil, nil
	end
	return container, capacity(lookup, container), usage(lookup, container)
end

function Inventory.readEquipment(read: ReadPort, slot: Slot): Ids.ItemId?
	return getLoadout(reader(read)).equipment[slot]
end

function Inventory.readQuickslot(read: ReadPort, index: number): Ids.ItemId?
	return getLoadout(reader(read)).quickslots[index]
end

function Inventory.selectedItem(read: ReadPort): Item?
	local state = read.read("player", "state")
	if type(state) ~= "table" or type(state.selectedSlot) ~= "number" then
		return nil
	end
	local itemId = Inventory.readQuickslot(read, state.selectedSlot)
	return if itemId then Inventory.readItem(read, itemId) else nil
end

function Inventory.activeHand(read: ReadPort): Item?
	local item = Inventory.selectedItem(read)
	if not item then return nil end
	local definition = definitions[item.contentId]
	local stats = definition.stats
	if definition.form == "INVENTORY_ITEM"
		and (stats.harvest ~= nil or stats.explore ~= nil or stats.combat ~= nil or stats.repairRangeStuds ~= nil) then
		return item
	end
	return nil
end

function Inventory.readRobotLocation(read: ReadPort, id: Ids.RobotId): (State.RobotLocation?, Ids.ItemId?)
	local lookup = reader(read)
	local itemId = lookup(robotKey(id))
	local item = if type(itemId) == "string" then getItem(lookup, itemId) else nil
	if item == nil then
		return nil, nil
	end
	local location = item.location
	if location.kind == "DEPLOYED" or location.kind == "DESTROYED" then
		return location.kind, item.itemId
	elseif location.kind == "CONTAINER" then
		local container = getContainer(lookup, location.containerId)
		if container and container.kind == "BAG" then
			return "CARRIED", item.itemId
		elseif container and container.kind == "JOB_OUTPUT" then
			return "JOB_OUTPUT", item.itemId
		end
		return "STORED", item.itemId
	end
	return nil, nil
end

-- The caller commits this plan with any other owner plans at the captured revision.
function Inventory.plan(read: ReadPort, operations: { Operation }, newId: () -> string): (ChangeSet.Batch?, Code?, Outcome?)
	local revision = read.revision()
	local lookup = reader(read)
	local changes: { [string]: Change } = {}
	local draft: Draft = {
		read = function(key)
			local edit = changes[key]
			if edit then
				return edit.nextValue
			end
			return lookup(key)
		end,
		write = function(key, nextValue)
			changes[key] = { nextValue = nextValue }
		end,
	}
	local outcome: Outcome? = nil
	for _, operation in operations do
		local err, moved = apply(draft, operation, newId)
		if err then
			return nil, err, nil
		end
		if moved then
			outcome = moved
		end
	end

	local writes: { ChangeSet.Write } = {}
	for _, key in sortedKeys(changes, function(a: string, b: string) return a < b end) do
		local expected, nextValue = lookup(key), changes[key].nextValue
		if not Value.equal(expected, nextValue) then
			table.insert(writes, {
				scope = ("inventory" :: ChangeSet.Scope), key = key, expected = expected, nextValue = nextValue,
			})
		end
	end
	if #writes == 0 then
		return nil, nil, outcome
	end
	return { expectedRevision = revision, plans = { { owner = "Inventory", writes = writes } } }, nil, outcome
end

export type Access = {
	check: (ServerState.CommandContext, Container, "TAKE" | "PUT" | "FILTER") -> Code?,
	drop: ((ServerState.CommandContext, Item) -> Open?)?,
}
type Command = Protocol.Command

function Inventory.openBag(userId: Ids.UserId): Open
	return { kind = "OPEN", containerKind = "BAG", containerId = BAG_ID, ownerRef = "player:" .. userId }
end

local function requireAccess(
	read: ReadPort, access: Access, context: ServerState.CommandContext, id: string,
	category: "MANUAL" | "LOOT" | "BAG" | "STORAGE", mode: "TAKE" | "PUT" | "FILTER"
): Code?
	local container = getContainer(reader(read), id)
	if container == nil then
		return "INVALID_TARGET"
	end
	local kind = container.kind
	if category == "LOOT" then
		if kind ~= "LOOT" and kind ~= "DROP" and kind ~= "BOSS_REWARD" then
			return "INVALID_TARGET"
		end
	elseif (category == "BAG" and kind ~= "BAG") or (category == "STORAGE" and kind ~= "STORAGE")
		or (category == "MANUAL" and kind ~= "BAG" and kind ~= "STORAGE") then
		return "INVALID_TARGET"
	end
	if kind == "BAG" then
		return if container.ownerRef == "player:" .. context.actorUserId then nil else "NOT_OWNER"
	end
	return access.check(context, container, mode)
end

local function selectQuickslot(read: ReadPort, index: number): (ChangeSet.Batch?, Code?, Outcome?)
	if not Value.integer(index, 1, rules.quickslots) then
		return nil, "BAD_REQUEST", nil
	end
	local state = read.read("player", "state")
	if type(state) ~= "table" then
		return nil, "NOT_READY", nil
	end
	if state.selectedSlot == index then
		return nil, nil, nil
	end
	local selected = table.clone(state)
	selected.selectedSlot = index
	return {
		expectedRevision = read.revision(),
		plans = { { owner = "Player", writes = { { scope = "player", key = "state", expected = state, nextValue = selected } } } },
	}, nil, nil
end

local function planOne(read: ReadPort, operation: Operation, newId: () -> string, denied: Code?): (ChangeSet.Batch?, Code?, Outcome?)
	if denied then
		return nil, denied, nil
	end
	return Inventory.plan(read, { operation }, newId)
end

-- Ports resolve proximity, line of access and a valid drop site using server world state.
function Inventory.planCommand(
	read: ReadPort, context: ServerState.CommandContext, command: Command, access: Access, newId: () -> string
): (ChangeSet.Batch?, Code?, Outcome?)
	if context.actorUserId ~= context.worldOwnerUserId then
		return nil, "NOT_OWNER", nil
	end
	if context.phase ~= "ACTIVE" then
		return nil, "NOT_READY", nil
	end
	local bagAccess = requireAccess(read, access, context, BAG_ID, "BAG", "TAKE")
	if bagAccess then
		return nil, bagAccess, nil
	end
	if command.command == "Inventory.Move" then
		local payload = command.payload
		local denied: Code? = requireAccess(read, access, context, payload.fromContainerId, "MANUAL", "TAKE")
		if denied == nil then
			denied = requireAccess(read, access, context, payload.toContainerId, "MANUAL", "PUT")
		end
		local move: Transfer = { kind = "TRANSFER", from = payload.fromContainerId, to = payload.toContainerId,
			itemId = payload.itemId, quantity = payload.quantity, toSlot = payload.toSlot, partial = rules.allowPartialPickup }
		return planOne(read, move, newId, denied)
	elseif command.command == "Loot.Take" then
		local payload = command.payload
		local denied = requireAccess(read, access, context, payload.sourceContainerId, "LOOT", "TAKE")
		local take: Transfer = { kind = "TRANSFER", from = payload.sourceContainerId, to = BAG_ID, itemId = payload.itemId,
			quantity = payload.quantity, partial = rules.allowPartialPickup }
		return planOne(read, take, newId, denied)
	elseif command.command == "Loot.TakeAll" then
		local source = command.payload.sourceContainerId
		return planOne(read, { kind = "TAKE_ALL", from = source, to = BAG_ID }, newId,
			requireAccess(read, access, context, source, "LOOT", "TAKE"))
	elseif command.command == "Inventory.Equip" then
		return planOne(read, { kind = "EQUIP", itemId = command.payload.itemId, slot = command.payload.equipSlot }, newId, nil)
	elseif command.command == "Inventory.Unequip" then
		return planOne(read, { kind = "UNEQUIP", slot = command.payload.equipSlot }, newId, nil)
	elseif command.command == "Inventory.SetQuickslot" then
		return planOne(read, { kind = "QUICKSLOT", itemId = command.payload.itemId, index = command.payload.index }, newId, nil)
	elseif command.command == "Inventory.SelectQuickslot" then
		return selectQuickslot(read, command.payload.index)
	elseif command.command == "Inventory.Drop" then
		local item = Inventory.readItem(read, command.payload.itemId)
		local drop = access.drop
		if item == nil or not inContainer(item, BAG_ID) then
			return nil, "INVALID_TARGET", nil
		end
		local target = if drop then drop(context, item) else nil
		if target == nil or target.containerKind ~= "DROP" then
			return nil, "BLOCKED", nil
		end
		local move: Transfer = {
			kind = "TRANSFER", from = BAG_ID, to = target.containerId, itemId = item.itemId,
			quantity = command.payload.quantity,
		}
		return Inventory.plan(read, { target, move }, newId)
	end
	return nil, "BAD_REQUEST", nil
end

return table.freeze(Inventory)
