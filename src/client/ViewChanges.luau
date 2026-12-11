--!strict
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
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

-- The active clock is published each second, owner views every 250 ms, and settlement
-- is scheduled every 50 active ms. Never use the arrival time as a settlement time.
local CLOCK_PERIOD_MS = 1000
local MAX_AGE_MS = CLOCK_PERIOD_MS + 250 + 50
type View = GameplayView.View
type Power = {windowStartMs: number, windowEndMs: number, meters: {GameplayView.Meter}}

local function validWindow(power: Power?): boolean
	return power ~= nil and type(power.meters) == "table" and #power.meters > 0
		and Value.integer(power.windowStartMs, 0, 9007199254740991)
		and Value.integer(power.windowEndMs, 0, 9007199254740991)
		and power.windowStartMs < power.windowEndMs
end

local function sameMeters(a: Power, b: Power): boolean
	if #a.meters ~= #b.meters then return false end
	for i, meter in a.meters do
		local other = b.meters[i]
		if meter.facilityId ~= other.facilityId or meter.gridId ~= other.gridId or meter.definitionId ~= other.definitionId then return false end
	end
	return true
end

-- Return the view safe to draw now, and the source to recheck on the next owner clock.
-- A view can legitimately arrive ahead of the separate FULL/DELTA clock. In that
-- case only a still-fresh, already confirmed reading for the same visible meters may stay.
local function confirmPower(raw: View, previous: View?, owner: Protocol.FullSync?, now: number?): (View, View?)
	local selected: Power? = nil
	local source: View? = nil
	local power = raw.power
	if owner and owner.runId == raw.runId and owner.sessionNonce == raw.sessionNonce
		and power and validWindow(power) then
		if now ~= nil and Value.integer(now, 0, 9007199254740991) then
			local age = now - power.windowEndMs
			if age >= 0 and age <= MAX_AGE_MS then
				return raw, raw
			elseif age < 0 and age >= -CLOCK_PERIOD_MS then
				source = raw
				local old = if previous then previous.power else nil
				if previous and previous.runId == raw.runId and previous.sessionNonce == raw.sessionNonce
					and old and validWindow(old) and old.windowEndMs <= now and now - old.windowEndMs <= MAX_AGE_MS
					and sameMeters(old, power) then selected = old end
			end
		end
	end
	if selected == raw.power then return raw, source end
	local visible = table.clone(raw)
	visible.power = selected
	return visible, source
end

-- Both views have been filtered at their respective authority times. Only expire,
-- recover or repaint changed values; advancing timestamps alone do not rebuild buttons.
local function powerChanged(a: View, b: View): boolean
	local p, n = a.power, b.power
	if not p or not n then return p ~= n end
	return p.windowEndMs - p.windowStartMs ~= n.windowEndMs - n.windowStartMs
		or not Value.equal((p.meters :: unknown) :: Value.Data, (n.meters :: unknown) :: Value.Data)
end

local function chargeReading(data: View): number?
	local robot, power = data.robot, data.power
	if not robot or not robot.chargeStage or not robot.chargeStationId or not power then return nil end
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
		if fieldsChanged(prior.station, nextView.station, {"id", "jobId", "ready", "recipeId", "recipeName", "recipes"}) then return true end
		local station = nextView.station
		if station and station.jobId then
			local function visible(job: typeof(nextView.jobProgress)): boolean
				return job ~= nil and job.jobId == station.jobId and job.stationId == station.id
			end
			local a, b = prior.jobProgress, nextView.jobProgress
			if visible(a) ~= visible(b) then return true end
			if visible(a) and a and b then
				return a.status ~= b.status or math.ceil(a.remainingSeconds) ~= math.ceil(b.remainingSeconds)
			end
		end
	end
	return false
end

return table.freeze({changed = changed, confirmPower = confirmPower, chargeReading = chargeReading})
