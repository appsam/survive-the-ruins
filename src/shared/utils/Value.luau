--!strict

local Value = {}

export type Key = string | number
export type Data = string | number | boolean | Dictionary
export type Dictionary = { [Key]: Data }

local MAX_SAFE_INTEGER = 9007199254740991

function Value.finite(value: unknown): boolean
	return type(value) == "number" and value > -math.huge and value < math.huge
end

function Value.integer(value: unknown, minimum: number, maximum: number): boolean
	return type(value) == "number"
		and value >= minimum
		and value <= math.min(maximum, MAX_SAFE_INTEGER)
		and math.floor(value) == value
end

function Value.isId(value: unknown): boolean
	return type(value) == "string" and #value <= 128 and string.match(value, "^[%w_][%w_.:%-]*$") ~= nil
end

local function copy(value: unknown, active: { [Dictionary]: boolean }, depth: number): Data?
	if type(value) == "string" or type(value) == "boolean" then
		return value
	end
	if type(value) == "number" then
		return if Value.finite(value) then value else nil
	end
	if type(value) ~= "table" or getmetatable(value) ~= nil or depth >= 32 then
		return nil
	end

	local source = value :: Dictionary
	if active[source] then
		return nil
	end
	active[source] = true
	local result: Dictionary = {}
	for key, item in source do
		if type(key) ~= "string" and not Value.integer(key, 1, MAX_SAFE_INTEGER) then
			return nil
		end
		local child = copy(item, active, depth + 1)
		if child == nil then
			return nil
		end
		result[key] = child
	end
	active[source] = nil
	return table.freeze(result)
end

-- A nil result means the input is not inert, finite data.
function Value.snapshot(value: unknown): Data?
	return copy(value, {}, 0)
end

-- Call only with snapshotted trees or scalars.
function Value.equal(left: Data?, right: Data?): boolean
	if left == right then
		return true
	end
	if type(left) ~= "table" or type(right) ~= "table" then
		return false
	end
	for key, item in left do
		if not Value.equal(item, right[key]) then
			return false
		end
	end
	for key in right do
		if left[key] == nil then
			return false
		end
	end
	return true
end

return table.freeze(Value)
