--!strict

local Resource = require("../services/ResourceService")
local WorldService = require("../services/WorldService")
local Coordinator = require("../state/Coordinator")

local function new(newId: () -> string): (WorldService.World) -> ()
	local lastWorld: WorldService.World? = nil
	local lastResources: Coordinator.Slice? = nil
	local nextCheck = math.huge

	return function(world: WorldService.World)
		local context = world.context()
		if context.phase ~= "ACTIVE" or world.checkAuthority(context) then return end
		local records = world.snapshot().slices.resources
		if not records then
			lastWorld, lastResources, nextCheck = world, nil, math.huge
			return
		end
		if lastWorld == world and lastResources == records and context.activeTimeMs < nextCheck then return end
		lastWorld, lastResources, nextCheck = world, records, math.huge
		local due: { string } = {}
		for key, row in records do
			if string.sub(key, 1, 5) == "drop:" and type(row) == "table"
				and type(row.expiresAtMs) == "number" and row.kind ~= "BOSS" then
				if row.expiresAtMs <= context.activeTimeMs then
					table.insert(due, string.sub(key, 6))
				else
					nextCheck = math.min(nextCheck, row.expiresAtMs)
				end
			end
		end
		table.sort(due)
		for _, id in due do
			context = world.context()
			if context.phase ~= "ACTIVE" then return end
			local plan, failure = Resource.planExpireDrop(world, context, id, newId)
			if plan then
				local _, denied = world.commit(context, plan)
				failure = denied
			end
			if failure then
				-- Retry invalidated plans on active time without holding up other drops.
				nextCheck = math.min(nextCheck, context.activeTimeMs + 1000)
			end
		end
	end
end

return table.freeze({ new = new })
