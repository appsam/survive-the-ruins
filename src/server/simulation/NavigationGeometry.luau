--!strict

local Coordinator = require("../state/Coordinator")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

type Read = Coordinator.ReadPort
type Version = (Read) -> number

-- Facilities change footprint on placement/removal. Barrier HP changes leave navigation intact.
export type Stamp = { terrain: number, engine: number, facilities: Value.Data?, aOpen: boolean, bOpen: boolean }

local function open(read: Read, region: string): boolean
	local record = read.read("regions", region)
	return type(record) == "table" and record.status == "OPEN"
end

local function capture(read: Read, terrainVersion: Version, engine: number): Stamp
	return {
		terrain = terrainVersion(read), engine = engine, facilities = read.read("facilities", "ids"),
		aOpen = open(read, "A"), bOpen = open(read, "B"),
	}
end

local function matches(read: Read, terrainVersion: Version, engine: number, stamp: Stamp): boolean
	return stamp.engine == engine and stamp.terrain == terrainVersion(read) and stamp.facilities == read.read("facilities", "ids")
		and stamp.aOpen == open(read, "A") and stamp.bOpen == open(read, "B")
end

return table.freeze({ capture = capture, matches = matches })
