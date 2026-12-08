--!strict

local SpatialIndex = require("./SpatialIndex")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

local PathQueue = {}
type Point = SpatialIndex.Point
export type Waypoint = { read point: Point, read jump: boolean }
export type Result = { read status: "FOUND" | "NO_PATH", read waypoints: { Waypoint } }
export type Complete = ({ Waypoint }?) -> ()
export type Compute = (Point, Point, Complete) -> ()
type Entry = { isCurrent: () -> boolean, result: Result? }
local NO_WAYPOINTS: { Waypoint } = {}
table.freeze(NO_WAYPOINTS)

-- In-flight work and completed unread results are bounded independently.
function PathQueue.new(compute: Compute, capacity: number)
	assert(Value.integer(capacity, 1, 1024))
	local entries: { [string]: Entry } = {}
	local count = 0
	local inFlight = 0

	local function invalidate(key: string)
		if entries[key] ~= nil then
			entries[key] = nil
			count -= 1
		end
	end

	local function submit(key: string, origin: Point, target: Point, isCurrent: () -> boolean): boolean
		if not Value.isId(key) or inFlight >= capacity then
			return false
		end
		if count >= capacity and entries[key] == nil then
			for existingKey, entry in entries do
				if not entry.isCurrent() then
					invalidate(existingKey)
				end
			end
			if count >= capacity then
				return false
			end
		end
		local start, goal = SpatialIndex.copyPoint(origin), SpatialIndex.copyPoint(target)
		invalidate(key)
		local entry: Entry = { isCurrent = isCurrent }
		entries[key] = entry
		count += 1
		inFlight += 1
		local completed = false
		local function finish(waypoints: { Waypoint }?)
			if completed then
				return
			end
			completed = true
			inFlight -= 1
			if entries[key] ~= entry then
				return
			end
			if not isCurrent() then
				invalidate(key)
				return
			end
			local ok, frozenPoints = pcall(function(): { Waypoint }
				local points: { Waypoint } = {}
				if waypoints then
					for _, waypoint in waypoints do
						assert(type(waypoint.jump) == "boolean")
						table.insert(points, table.freeze({
							point = SpatialIndex.copyPoint(waypoint.point), jump = waypoint.jump,
						}))
					end
				end
				return table.freeze(points)
			end)
			local result: Result = {
				status = if ok and #frozenPoints > 0 then "FOUND" else "NO_PATH",
				waypoints = if ok then frozenPoints else NO_WAYPOINTS,
			}
			entry.result = table.freeze(result)
		end
		if not pcall(compute, start, goal, finish) then
			finish(nil)
		end
		return true
	end

	local function take(key: string): Result?
		local entry = entries[key]
		if entry == nil then
			return nil
		end
		if not entry.isCurrent() then
			invalidate(key)
			return nil
		end
		local result = entry.result
		if result ~= nil then
			invalidate(key)
		end
		return result
	end

	return table.freeze({
		submit = submit, invalidate = invalidate, take = take,
		clear = function()
			table.clear(entries)
			count = 0
		end,
	})
end

return table.freeze(PathQueue)
