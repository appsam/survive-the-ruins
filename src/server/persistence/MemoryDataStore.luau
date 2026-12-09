--!strict

local Codec = require("./Codec")
local Port = require("./DataStorePort")

-- A fresh instance is created per Studio server process. Records survive player rejoin in that process.
return function(unixMs: () -> number): Port.Store
	local rows: { [string]: Codec.Wire } = {}
	local store: Port.Store = {
		getFresh = function(key) return rows[key] end,
		update = function(key, transform)
			local nextValue = transform(rows[key], unixMs())
			if nextValue then
				rows[key] = nextValue
			end
			return nextValue
		end,
		measure = Codec.jsonBytes,
	}
	return table.freeze(store)
end
