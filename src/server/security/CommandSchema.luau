--!strict

local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

local Schema = {}

type Rule = (unknown) -> boolean
type Shape = { [string]: Rule }
type Object = { [string]: unknown }
export type Parsed = { command: Protocol.Command, payload: Value.Dictionary }

local MAX_INTEGER = 9007199254740991

local function optional(rule: Rule): Rule
	return function(value)
		return value == nil or rule(value)
	end
end

local function enumOf(values: { string }): Rule
	local allowed: { [string]: boolean } = {}
	for _, value in values do
		allowed[value] = true
	end
	return function(value)
		return type(value) == "string" and allowed[value] == true
	end
end

local function object(value: unknown): Object?
	if type(value) == "table" and getmetatable(value) == nil then
		return value :: Object
	end
	return nil
end

local function matches(value: Object, shape: Shape): boolean
	for key in value do
		if type(key) ~= "string" or shape[key] == nil then
			return false
		end
	end
	for key, rule in shape do
		if not rule(value[key]) then
			return false
		end
	end
	return true
end

local function list(value: unknown, limit: number, rule: Rule, unique: boolean): boolean
	if type(value) ~= "table" or getmetatable(value) ~= nil then
		return false
	end
	local items = value :: { [number]: unknown }
	local count = #items
	if count > limit then
		return false
	end
	local seen: { [unknown]: boolean } = {}
	local visited = 0
	for index, item in items do
		if not Value.integer(index, 1, count) or not rule(item) or (unique and seen[item]) then
			return false
		end
		if unique then
			seen[item] = true
		end
		visited += 1
	end
	return visited == count
end

local function quantity(value: unknown): boolean
	return Value.integer(value, 1, MAX_INTEGER)
end

local function revision(value: unknown): boolean
	return Value.integer(value, 0, MAX_INTEGER)
end

local function grid(value: unknown): boolean
	return Value.integer(value, -MAX_INTEGER, MAX_INTEGER)
end

local function rotation(value: unknown): boolean
	return value == 0 or value == 90 or value == 180 or value == 270
end

local function quickslot(value: unknown): boolean
	return Value.integer(value, 1, 5)
end

local function position(value: unknown): boolean
	return list(value, 3, Value.finite, false) and #(value :: { unknown }) == 3
end

local function contentId(value: unknown): boolean
	return Value.isId(value) and string.match(value :: string, "^[A-Z]+%-%d+$") ~= nil
end

local function recipeId(value: unknown): boolean
	return Value.isId(value) and string.match(value :: string, "^RECIPE%-[A-Z]+%-%d+$") ~= nil
end

local function boolean(value: unknown): boolean
	return type(value) == "boolean"
end

local function affirmed(value: unknown): boolean
	return value == true
end

local function displayName(value: unknown): boolean
	return type(value) == "string" and #value > 0 and #value <= 128
		and utf8.len(value) ~= nil and string.find(value, "%c") == nil
end

local function settingScalar(value: unknown): boolean
	return type(value) == "boolean" or Value.finite(value) or displayName(value)
end

local id = Value.isId
local optId = optional(id)
local equip = enumOf({ "ARMOR", "SHOE", "BAG" })
local action = enumOf({ "ATTACK", "HARVEST", "EXPLORE", "USE", "REPAIR" })
local actionToken: Shape = { actionToken = id }
local stationJob: Shape = { stationId = id, jobId = id }
local robot: Shape = { robotId = id }

local payloads: { [string]: Shape } = {
	["Sync.Request"] = { lastKnownStateRevision = optional(revision) },
	["Inventory.Move"] = { fromContainerId = id, itemId = id, toContainerId = id, quantity = quantity, toSlot = optional(quantity) },
	["Inventory.Drop"] = { itemId = id, quantity = quantity },
	["Inventory.Equip"] = { itemId = id, equipSlot = equip },
	["Inventory.Unequip"] = { equipSlot = equip },
	["Inventory.SetQuickslot"] = { index = quickslot, itemId = optId, clear = optional(affirmed) },
	["Inventory.SelectQuickslot"] = { index = quickslot },
	["Loot.Open"] = { lootSiteId = id },
	["Loot.Take"] = { sourceContainerId = id, itemId = id, quantity = quantity },
	["Loot.TakeAll"] = { sourceContainerId = id },
	["Action.Begin"] = { intent = action, targetId = optId, itemId = optId },
	["Action.KeepAlive"] = actionToken,
	["Action.End"] = actionToken,
	["Combat.Reload"] = { weaponItemId = id },
	["Craft.Instant"] = { recipeId = recipeId },
	["Craft.Start"] = { stationId = id, recipeId = recipeId },
	["Craft.StartRepair"] = { stationId = id, itemId = id },
	["Craft.Cancel"] = stationJob,
	["Craft.Claim"] = stationJob,
	["Build.PlaceDirect"] = { recipeId = recipeId, gridX = grid, gridZ = grid, rotation = rotation },
	["Build.PlaceItem"] = { itemId = id, gridX = grid, gridZ = grid, rotation = rotation },
	["Build.BeginDemolish"] = { facilityId = id },
	["Build.CancelDemolish"] = actionToken,
	["Facility.SetProduction"] = { facilityId = id, resourceContentId = contentId },
	["Facility.SetLight"] = { facilityId = id, enabled = boolean },
	["Facility.TransferFuel"] = { facilityId = id, direction = enumOf({ "DEPOSIT", "WITHDRAW" }), quantity = quantity },
	["Storage.SetFilter"] = {
		facilityId = id, allowAll = optional(affirmed),
		allowedContentIds = optional(function(value)
			return list(value, 137, contentId, true)
		end),
	},
	["Robot.Place"] = { robotItemId = id, position = position },
	["Robot.Configure"] = { robotId = id, mode = id, targetId = optId, resourceId = optId, storageId = optId, displayName = optional(displayName) },
	["Robot.Start"] = robot,
	["Robot.Stop"] = robot,
	["Robot.TakeCargo"] = { robotId = id, quantity = optional(quantity), itemId = optId },
	["Robot.RequestCharge"] = robot,
	["Robot.BeginRecall"] = robot,
	["Robot.CancelRecall"] = actionToken,
	["Payment.RequestRevive"] = { deathId = id },
	["Payment.UseRevive"] = { deathId = id, reviveRightId = id },
	["Payment.RequestPass"] = { internalProductKey = id },
	["Skin.Select"] = { targetKind = enumOf({ "PLAYER", "ROBOT" }), targetId = optId, themeId = id },
	["Run.NewGame"] = { deathId = id, confirmed = affirmed },
	["Settings.Update"] = { key = id, value = settingScalar },
}

local envelope: Shape = {
	v = revision, sessionNonce = id, runId = id, seq = quantity, command = id,
	payload = function(value) return object(value) ~= nil end,
}

local function consistent(name: string, payload: Object): boolean
	if name == "Inventory.SetQuickslot" then
		return (payload.itemId ~= nil) ~= (payload.clear == true)
	elseif name == "Storage.SetFilter" then
		return (payload.allowedContentIds ~= nil) ~= (payload.allowAll == true)
	elseif name == "Skin.Select" then
		return (payload.targetKind == "ROBOT") == (payload.targetId ~= nil)
	elseif name == "Robot.TakeCargo" then
		return payload.quantity ~= nil or payload.itemId ~= nil
	elseif name == "Action.Begin" then
		if payload.intent == "ATTACK" then
			return payload.targetId == nil
		end
		return payload.targetId == nil or payload.itemId == nil
	end
	return true
end

function Schema.parse(input: unknown): (Parsed?, Protocol.Code?)
	local request = object(input)
	if request == nil or not matches(request, envelope) then
		return nil, "BAD_REQUEST"
	end
	if request.v ~= Protocol.VERSION then
		return nil, "UNSUPPORTED_VERSION"
	end
	local name = request.command :: string
	local shape = payloads[name]
	local payload = object(request.payload)
	if shape == nil or payload == nil or not matches(payload, shape) or not consistent(name, payload) then
		return nil, "BAD_REQUEST"
	end
	local snapshot = Value.snapshot(request)
	if type(snapshot) ~= "table" then
		return nil, "BAD_REQUEST"
	end
	local command = (snapshot :: unknown) :: Protocol.Command
	return { command = command, payload = snapshot.payload :: Value.Dictionary }, nil
end

return table.freeze(Schema)
