--!strict
-- Field terminal layouts only. Circuit membership comes from the published settlement.
local Board = {}
export type Endpoint = {
	facilityId: string, definitionId: string, gridId: string?, generatedE: number?, consumedE: number?,
	storedE: number?, capacityE: number?, generationStatus: string?, chargerSupply: string?,
}
export type Circuit = {id: string?, meters: {Endpoint}}

function Board.circuits(meters: {Endpoint}): {Circuit}
	local groups: {[string]: Circuit} = {}
	local sorted: {Circuit} = {}
	local detached: {Endpoint} = {}
	for _, meter in meters do
		local id = meter.gridId
		if id == nil then
			table.insert(detached, meter)
		else
			local group = groups[id]
			if not group then
				local created: Circuit = {id = id, meters = {}}
				group = created
				groups[id] = created
				table.insert(sorted, created)
			end
			table.insert(group.meters, meter)
		end
	end
	table.sort(sorted, function(a: Circuit, b: Circuit) return (a.id :: string) < (b.id :: string) end)
	local function order(meter: Endpoint): number
		if meter.generatedE ~= nil then return 1 end
		if meter.storedE ~= nil then return 2 end
		return 3
	end
	for _, group in sorted do
		table.sort(group.meters, function(a: Endpoint, b: Endpoint)
			if order(a) ~= order(b) then return order(a) < order(b) end
			return a.facilityId < b.facilityId
		end)
	end
	table.sort(detached, function(a: Endpoint, b: Endpoint) return a.facilityId < b.facilityId end)
	for _, meter in detached do
		local solo: Circuit = {id=nil, meters={meter}}
		table.insert(sorted,solo)
	end
	return sorted
end

function Board.columns(width: number, count: number, minimum: number, limit: number): (number, number)
	local n = math.max(1, math.min(math.max(1, count), limit, math.floor((width + 6) / (minimum + 6))))
	return n, math.max(1, math.floor((width - (n-1)*6) / n))
end

-- A ratio is meaningful only for a published, finite storage capacity.
function Board.chargeFraction(stored: number?, capacity: number?): number?
	if stored==nil or capacity==nil or capacity<=0 or stored<0 or stored>capacity then return nil end
	if stored~=stored or capacity~=capacity or capacity==math.huge then return nil end
	return stored/capacity
end

return table.freeze(Board)
