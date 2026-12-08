--!strict

local Runtime = require("../config/RuntimeData")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

local InventorySnapshot = {}
type Dict = Value.Dictionary
type Definition = {
	read form: string, read category: string, read stackLimit: unknown,
	read stats: { read maxDurability: number?, read combat: { read magazineCapacity: number? }? },
}
local MAX = 9007199254740991
local definitions: { [string]: Definition } = {}
for _, item in Runtime.content.definitions do
	definitions[item.id] = (item :: unknown) :: Definition
end
local kinds = {
	BAG = true, STORAGE = true, LOOT = true, DROP = true, JOB_INPUT = true, JOB_OUTPUT = true,
	BOSS_REWARD = true, ROBOT_CARGO = true, PRODUCTION = true, FUEL = true,
}
local equipmentSlots = { ARMOR = true, BAG = true, SHOE = true }

local function validFilter(data: Value.Data?): boolean
	if data == nil then
		return true
	end
	if type(data) ~= "table" then
		return false
	end
	for id, allowed in data do
		if type(id) ~= "string" or definitions[id] == nil or allowed ~= true then
			return false
		end
	end
	return true
end

function InventorySnapshot.valid(slice: { [string]: Value.Data }, userId: number): boolean
	local items: { [string]: Dict } = {}
	local containers: { [string]: Dict } = {}
	local robots: { [string]: string } = {}
	local loadout: Dict? = nil
	for key, value in slice do
		local prefix, id = string.match(key, "^(%a+):(.+)$")
		if key == "loadout" and type(value) == "table" then
			loadout = value
		elseif id and Value.isId(id) then
			if prefix == "item" and type(value) == "table" and value.itemId == id then
				items[id] = value
			elseif prefix == "container" and type(value) == "table" and value.containerId == id then
				containers[id] = value
			elseif prefix == "robot" and type(value) == "string" and Value.isId(value) then
				robots[id] = value
			else
				return false
			end
		else
			return false
		end
	end

	local located: { [string]: boolean } = {}
	local bagItems: { [string]: boolean } = {}
	for id, container in containers do
		local kind, refs = container.kind, container.orderedSlotItemRefs
		if type(kind) ~= "string" or kinds[kind] ~= true or type(refs) ~= "table"
			or not Value.isId(container.ownerRef) or not Value.integer(container.baseCapacity, 1, MAX)
			or not validFilter(container.accepted) or not validFilter(container.autoFilter) then
			return false
		end
		if kind == "BAG" and (id ~= "bag" or container.ownerRef ~= ("player:" .. tostring(userId))) then
			return false
		elseif kind == "ROBOT_CARGO" then
			local carrier = if type(container.ownerRef) == "string" then robots[container.ownerRef] else nil
			local item = if carrier then items[carrier] else nil
			if item == nil or type(item.location) ~= "table" or item.location.kind ~= "DEPLOYED"
				or id ~= "cargo:" .. tostring(container.ownerRef) then
				return false
			end
		end
		-- Owned items above the effective cap are valid after an entitlement revocation.
		for slot, itemId in refs do
			if not Value.integer(slot, 1, MAX) or type(itemId) ~= "string" or located[itemId] then
				return false
			end
			local item = items[itemId]
			local location = if item then item.location else nil
			if type(location) ~= "table" or location.kind ~= "CONTAINER" or location.containerId ~= id then
				return false
			end
			located[itemId] = true
			if kind == "BAG" then
				bagItems[itemId] = true
			end
		end
	end

	if loadout then
		local equipment, quickslots = loadout.equipment, loadout.quickslots
		if type(equipment) ~= "table" or type(quickslots) ~= "table"
			or type(loadout.inventoryPass) ~= "boolean" or type(loadout.storagePass) ~= "boolean" then
			return false
		end
		for slot, itemId in equipment do
			if type(slot) ~= "string" or equipmentSlots[slot] ~= true or type(itemId) ~= "string" or located[itemId] then
				return false
			end
			local item = items[itemId]
			local definition = if item and type(item.contentId) == "string" then definitions[item.contentId] else nil
			local location = if item then item.location else nil
			if definition == nil or definition.category ~= slot
				or type(location) ~= "table" or location.kind ~= "EQUIPMENT" or location.equipSlot ~= slot then
				return false
			end
			located[itemId] = true
		end
		for index, itemId in quickslots do
			if not Value.integer(index, 1, Runtime.rules.inventory.quickslots) or type(itemId) ~= "string" or not bagItems[itemId] then
				return false
			end
		end
	end

	for id, item in items do
		local definition = if type(item.contentId) == "string" then definitions[item.contentId] else nil
		if definition == nil or type(definition.stackLimit) ~= "number" or not Value.integer(item.quantity, 1, definition.stackLimit) then
			return false
		end
		local maximum = definition.stats.maxDurability
		local combat = definition.stats.combat
		local magazine = if combat then combat.magazineCapacity else nil
		if (if maximum then not Value.integer(item.durability, 0, maximum) else item.durability ~= nil)
			or (if magazine then not Value.integer(item.loadedAmmo, 0, magazine) else item.loadedAmmo ~= nil) then
			return false
		end
		local cost = item.constructionCostSnapshot
		if definition.form == "INSTALL_ITEM_OR_DEPLOYED" then
			if type(cost) ~= "table" or next(cost) == nil then
				return false
			end
			for contentId, quantity in cost do
				if type(contentId) ~= "string" or definitions[contentId] == nil or not Value.integer(quantity, 1, MAX) then
					return false
				end
			end
		elseif cost ~= nil then
			return false
		end
		local isRobot = definition.form == "ROBOT_PORTABLE_OR_DEPLOYED"
		if isRobot then
			if type(item.robotId) ~= "string" or robots[item.robotId] ~= id then
				return false
			end
		elseif item.robotId ~= nil then
			return false
		end
		local location = item.location
		if not located[id] and (not isRobot or type(location) ~= "table"
			or (location.kind ~= "DEPLOYED" and location.kind ~= "DESTROYED")) then
			return false
		end
	end
	for id, itemId in robots do
		if items[itemId] == nil or items[itemId].robotId ~= id then
			return false
		end
	end
	return true
end

return table.freeze(InventorySnapshot)
