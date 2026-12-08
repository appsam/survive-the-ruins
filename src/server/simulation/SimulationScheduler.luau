--!strict

local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

local Scheduler = {}
export type Due = { id: string, atMs: number }

function Scheduler.new()
	local deadlines: { [string]: number } = {}

	return table.freeze({
		set = function(id: string, activeDeadlineMs: number?)
			assert(Value.isId(id))
			assert(activeDeadlineMs == nil or Value.integer(activeDeadlineMs, 0, 9007199254740991))
			deadlines[id] = activeDeadlineMs
		end,
		due = function(activeTimeMs: number): { Due }
			local due: { Due } = {}
			for id, atMs in deadlines do
				if atMs <= activeTimeMs then
					table.insert(due, { id = id, atMs = atMs })
				end
			end
			table.sort(due, function(a: Due, b: Due)
				return a.atMs < b.atMs or (a.atMs == b.atMs and a.id < b.id)
			end)
			return due
		end,
	})
end

return table.freeze(Scheduler)
