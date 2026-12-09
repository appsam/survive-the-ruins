--!strict

local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Data = require("../config/RuntimeData")

local Environment = {}

function Environment.localStudio(isStudio: boolean, isRunMode: boolean, universeId: number, placeId: number): boolean
	return isStudio and not isRunMode and universeId == 0 and placeId == 0
end

function Environment.validateData(): boolean
	local version, world, save = Data.content.schemaVersion, Data.rules.world, Data.rules.save
	return version == 1 and Protocol.VERSION == 1
		and Data.content.definitionVersion == Data.products.definitionVersion
		and Data.mapBuildings.mapVersion == Data.mapNodes.mapVersion
		and Data.mapBuildings.mapVersion == Data.mapLootSiteRefs.mapVersion
		and world.daylightMs + world.nightMs == world.dayDurationMs
		and save.autosaveMs > 0 and save.leaseRenewMs > 0 and save.leaseRenewMs < save.leaseMs
		and save.storageFailurePauseMs < save.leaseMs and save.recordTargetBytes < save.recordWarningBytes
end

return table.freeze(Environment)
