--!strict
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local GameplayView = require("@game/ReplicatedStorage/Shared/protocols/GameplayView")

-- Cursor revisions and fields belonging to other panels can change on every packet.
local dependencies: {[string]: {string}} = {
	Bag = {"items", "equipped", "quickslots", "durabilityCaps", "bagCapacity", "builds"},
	Loot = {"loot", "durabilityCaps", "bagCapacity"},
	Recipes = {"recipeBook", "freeCraft", "builds", "build"},
	Collect = {"collectOptions"},
	Shop = {"wardrobe", "offers"},
	Death = {"rightsStatus", "death"},
	Records = {"journal"}, Milestones = {"journal"},
}
local workshop: {[string]: {string}} = {
	Craft = {"station", "recipeBook", "freeCraft", "durabilityCaps"},
	Build = {"build", "builds"},
	Power = {"facility", "storage"},
	Robot = {"robot", "collectOptions"},
}

local function fieldsChanged(left: unknown, right: unknown, fields: {string}): boolean
	if left == right then return false end
	if left == nil or right == nil then return true end
	local a, b = left :: Value.Dictionary, right :: Value.Dictionary
	for _, field in fields do
		if not Value.equal(a[field], b[field]) then return true end
	end
	return false
end

local function jobChanged(a: GameplayView.View, b: GameplayView.View): boolean
	local p, n = a.jobProgress, b.jobProgress
	if not p or not n then return p ~= n end
	return math.ceil(p.remainingSeconds) ~= math.ceil(n.remainingSeconds)
		or fieldsChanged(p, n, {"stationId", "jobId", "status", "cancelReturn"})
end

local function powerChanged(a: GameplayView.View, b: GameplayView.View): boolean
	local p, n = a.power, b.power
	local pd = if p then p.windowEndMs - p.windowStartMs else 0
	local nd = if n then n.windowEndMs - n.windowStartMs else 0
	local prevValid = p ~= nil and pd > 0 and #p.meters > 0
	local nextValid = n ~= nil and nd > 0 and #n.meters > 0
	if not prevValid or not nextValid then return prevValid ~= nextValid end
	if not p or not n or #p.meters ~= #n.meters then return true end
	-- Stored/generated/consumed E and interval duration together determine the displayed rate.
	return pd ~= nd or not Value.equal((p.meters :: unknown) :: Value.Data, (n.meters :: unknown) :: Value.Data)
end

local function chargeReading(data: GameplayView.View): number?
	local robot, power = data.robot, data.power
	if not robot or not robot.chargeStage or not robot.chargeStationId or not power or power.windowEndMs <= power.windowStartMs then return nil end
	for _, meter in power.meters do
		if meter.facilityId == robot.chargeStationId then return meter.consumedE end
	end
	return nil
end

local function changed(page: string, filter: string, prior: GameplayView.View?, nextView: GameplayView.View): boolean
	if page == "Menu" or page == "Settings" or page == "Map" then return false end
	if not prior or prior.sessionNonce ~= nextView.sessionNonce or prior.runId ~= nextView.runId then return true end
	if page == "Facilities" then
		for tab, fields in workshop do
			if (filter == "All" or filter == tab) and fieldsChanged(prior, nextView, fields) then return true end
		end
		if (filter == "All" or filter == "Craft") and jobChanged(prior, nextView) then return true end
		if (filter == "All" or filter == "Power") and powerChanged(prior, nextView) then return true end
		if filter == "All" or filter == "Robot" then
			return fieldsChanged(prior.storage, nextView.storage, {"id"}) or chargeReading(prior) ~= chargeReading(nextView)
		end
		return false
	end
	local fields = dependencies[page]
	if fields and fieldsChanged(prior, nextView, fields) then return true end
	if page == "Collect" or page == "Destination" or page == "Shop" then
		if fieldsChanged(prior.robot, nextView.robot, {"id", "definitionId"}) then return true end
		if page == "Destination" then
			return fieldsChanged(prior.collectOptions, nextView.collectOptions, {"enabled", "storages"})
		end
	elseif page == "Bag" then
		return fieldsChanged(prior.storage, nextView.storage, {"id"})
	elseif page == "Loot" then
		return #prior.items ~= #nextView.items
	elseif page == "Recipes" then
		return fieldsChanged(prior.station, nextView.station, {"id", "jobId", "recipeId", "recipeName", "recipes"})
	end
	return false
end

return table.freeze({changed = changed})
