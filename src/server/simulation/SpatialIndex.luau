--!strict

local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

local SpatialIndex = {}
export type Point = { read x: number, read y: number, read z: number }
type Entry = { point: Point, cell: string }
type Bucket = { [string]: boolean }

function SpatialIndex.copyPoint(point: Point): Point
	assert(Value.finite(point.x) and Value.finite(point.y) and Value.finite(point.z), "invalid world position")
	return table.freeze({ x = point.x, y = point.y, z = point.z })
end

function SpatialIndex.new(cellSize: number)
	assert(Value.finite(cellSize) and cellSize >= 1)
	local entries: { [string]: Entry } = {}
	local cells: { [string]: Bucket } = {}
	local size = 0

	local function cellKey(x: number, z: number): string
		return tostring(x + 0) .. ":" .. tostring(z + 0)
	end

	local function remove(id: string)
		local previous = entries[id]
		if previous == nil then
			return
		end
		local bucket = cells[previous.cell]
		bucket[id] = nil
		if next(bucket) == nil then
			cells[previous.cell] = nil
		end
		entries[id] = nil
		size -= 1
	end

	local function set(id: string, position: Point)
		assert(Value.isId(id))
		local point = SpatialIndex.copyPoint(position)
		local cell = cellKey(math.floor(point.x / cellSize), math.floor(point.z / cellSize))
		remove(id)
		local bucket = cells[cell]
		if bucket == nil then
			bucket = {}
			cells[cell] = bucket
		end
		bucket[id] = true
		entries[id] = { cell = cell, point = point }
		size += 1
	end

	local function query(center: Point, radius: number): { string }
		local point = SpatialIndex.copyPoint(center)
		assert(Value.finite(radius) and radius >= 0)
		local matches: { string } = {}
		local function consider(id: string, position: Point)
			local x, y, z = math.abs(point.x - position.x), math.abs(point.y - position.y), math.abs(point.z - position.z)
			if radius == 0 then
				if x == 0 and y == 0 and z == 0 then
					table.insert(matches, id)
				end
			elseif (x / radius)^2 + (y / radius)^2 + (z / radius)^2 <= 1 then
				table.insert(matches, id)
			end
		end

		local minX, maxX = math.floor((point.x - radius) / cellSize), math.floor((point.x + radius) / cellSize)
		local minZ, maxZ = math.floor((point.z - radius) / cellSize), math.floor((point.z + radius) / cellSize)
		local cellCount = (maxX - minX + 1) * (maxZ - minZ + 1)
		if cellCount <= size and math.max(math.abs(minX), math.abs(maxX), math.abs(minZ), math.abs(maxZ)) < 2^53 then
			for x = minX, maxX do
				for z = minZ, maxZ do
					local bucket = cells[cellKey(x, z)]
					if bucket then
						for id in bucket do
							consider(id, entries[id].point)
						end
					end
				end
			end
		else
			for id, entry in entries do
				consider(id, entry.point)
			end
		end
		table.sort(matches)
		return matches
	end

	return table.freeze({ set = set, remove = remove, query = query })
end

return table.freeze(SpatialIndex)
