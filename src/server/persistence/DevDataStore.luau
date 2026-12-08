--!strict

local Codec = require("./Codec")
local DataStorePort = require("./DataStorePort")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

local DevDataStore = {}
local MAX = 9007199254740991
local STORE = "SurviveTheRuins_DEV_v1"

export type Options = {
	read environment: string, read allowDataStore: boolean,
	read devUniverseId: number, read devPlaceId: number,
}
export type GetOptions = { UseCache: boolean }
export type RobloxStore = {
	read GetAsync: (RobloxStore, string, GetOptions) -> unknown,
	read UpdateAsync: (RobloxStore, string, (unknown) -> Codec.Wire?) -> unknown,
}
export type Host = {
	read universeId: number, read placeId: number,
	read getDataStore: (name: string, scope: string) -> RobloxStore,
	read newGetOptions: () -> GetOptions,
	read unixMs: () -> number,
	read jsonEncode: (Codec.Wire) -> string,
}

-- Bind this port to the running place identity and Roblox services at the DEV composition root.
function DevDataStore.open(options: Options, host: Host): (DataStorePort.Store?, "DEV_ACCESS_DISABLED"?)
	if options.environment ~= "DEV" or not options.allowDataStore
		or not Value.integer(options.devUniverseId, 1, MAX) or not Value.integer(options.devPlaceId, 1, MAX)
		or host.universeId ~= options.devUniverseId or host.placeId ~= options.devPlaceId then
		return nil, "DEV_ACCESS_DISABLED"
	end
	local store = host.getDataStore(STORE, "dev:" .. string.format("%.0f", host.universeId))
	local result: DataStorePort.Store = {
		getFresh = function(key)
			local settings = host.newGetOptions()
			settings.UseCache = false
			return store:GetAsync(key, settings)
		end,
		update = function(key, transform)
			return store:UpdateAsync(key, function(previous)
				return transform(previous, host.unixMs())
			end)
		end,
		measure = function(record)
			return #host.jsonEncode(record)
		end,
	}
	return table.freeze(result), nil
end

return table.freeze(DevDataStore)
