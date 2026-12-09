--!strict

local SpatialIndex = require("./SpatialIndex")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

local PathQueue = {}
type Point = SpatialIndex.Point
export type Waypoint = { read point: Point, read jump: boolean }
export type Result = { read status: "FOUND" | "NO_PATH", read waypoints: { Waypoint } }
export type Complete = ({ Waypoint }?) -> ()
export type Cancel = () -> ()
export type Profile = "ROBOT_WALK"
export type Compute = (Point, Point, Complete, Profile?) -> Cancel?
type Entry = { isCurrent: () -> boolean, deadlineMs: number, result: Result?, cancel: Cancel? }
local NO_WAYPOINTS: { Waypoint } = {}
table.freeze(NO_WAYPOINTS)

-- A scoped validator must finish in this turn. A suspended coroutine is never resumed.
function PathQueue.validate(check: () -> boolean): boolean
	local thread = coroutine.create(check)
	local ok, result = coroutine.resume(thread)
	local finished = coroutine.status(thread) == "dead"
	if not finished then coroutine.close(thread) end
	return ok and finished and result == true
end

-- Pending requests and unread outcomes both have a bounded lifetime.
function PathQueue.new(compute: Compute, capacity: number, nowMs: () -> number, timeoutMs: number)
	assert(Value.integer(capacity, 1, 1024))
	assert(Value.integer(timeoutMs, 1, 9007199254740991))
	local entries: { [string]: Entry } = {}
	local count = 0

	local function invalidate(key: string)
		local entry = entries[key]
		if entry then
			entries[key] = nil
			count -= 1
			local cancel = entry.cancel
			if cancel then
				pcall(cancel)
			end
		end
	end

	local function expired(entry: Entry, now: number): boolean
		return now >= entry.deadlineMs or not entry.isCurrent()
	end

	local function expire()
		local now = nowMs()
		for key, entry in entries do
			if expired(entry, now) then
				invalidate(key)
			end
		end
	end

	local function submit(key: string, origin: Point, target: Point, isCurrent: () -> boolean, profile: Profile?): boolean
		if not Value.isId(key) then
			return false
		end
		expire()
		if not isCurrent() or (count >= capacity and entries[key] == nil) then
			return false
		end
		local start, goal = SpatialIndex.copyPoint(origin), SpatialIndex.copyPoint(target)
		invalidate(key)
		local entry: Entry = { isCurrent = isCurrent, deadlineMs = nowMs() + timeoutMs }
		entries[key] = entry
		count += 1

		local function finish(waypoints: { Waypoint }?)
			if entries[key] ~= entry or entry.result ~= nil then
				return
			end
			entry.cancel = nil
			if expired(entry, nowMs()) then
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

		local ok, cancel = pcall(compute, start, goal, finish, profile)
		if not ok then
			finish(nil)
		elseif cancel and entry.result == nil then
			if entries[key] == entry then
				entry.cancel = cancel
			else
				pcall(cancel)
			end
		end
		return true
	end

	local function take(key: string): (Result?, boolean)
		local entry = entries[key]
		if entry == nil then
			return nil, false
		end
		if expired(entry, nowMs()) then
			invalidate(key)
			return nil, false
		end
		local result = entry.result
		if result ~= nil then
			invalidate(key)
		end
		return result, result == nil
	end

	return table.freeze({
		submit = submit, invalidate = invalidate, take = take, expire = expire,
		clear = function()
			for key in entries do
				invalidate(key)
			end
		end,
	})
end

return table.freeze(PathQueue)
