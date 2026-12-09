--!strict

local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local sha256 = require("./Sha256")

local Codec = {}
export type Wire = { [string]: string | number | boolean | Wire }
local MAX_INTEGER = 9007199254740991

local function convert(value: Value.Data, decode: boolean): Value.Data?
	if type(value) == "string" then
		return if utf8.len(value) then value else nil
	elseif type(value) ~= "table" then
		return value
	end

	local result: Value.Dictionary = {}
	for key, child in value do
		local mapped: Value.Key
		if decode then
			if type(key) ~= "string" or utf8.len(key) == nil then
				return nil
			end
			local prefix = string.sub(key, 1, 2)
			if prefix == "~n" then
				local digits = string.sub(key, 3)
				local number = tonumber(digits)
				if number == nil or not Value.integer(number, 1, MAX_INTEGER) or string.format("%.0f", number) ~= digits then
					return nil
				end
				mapped = number
			elseif prefix == "~~" then
				mapped = string.sub(key, 2)
			elseif string.sub(key, 1, 1) == "~" then
				return nil
			else
				mapped = key
			end
		elseif type(key) == "number" then
			mapped = "~n" .. string.format("%.0f", key)
		elseif utf8.len(key) == nil then
			return nil
		else
			mapped = if string.sub(key, 1, 1) == "~" then "~" .. key else key
		end
		local converted = convert(child, decode)
		if converted == nil or result[mapped] ~= nil then
			return nil
		end
		result[mapped] = converted
	end
	return table.freeze(result)
end

function Codec.validText(value: Value.Data): boolean
	if type(value) == "string" then
		return utf8.len(value) ~= nil
	elseif type(value) == "table" then
		for key, child in value do
			if (type(key) == "string" and utf8.len(key) == nil) or not Codec.validText(child) then
				return false
			end
		end
	end
	return true
end

function Codec.pack(input: unknown): Wire?
	local safe = Value.snapshot(input)
	local wire = if safe ~= nil then convert(safe, false) else nil
	return if type(wire) == "table" then (wire :: unknown) :: Wire else nil
end

function Codec.unpack(input: unknown): Value.Dictionary?
	local safe = Value.snapshot(input)
	local decoded = if safe ~= nil then convert(safe, true) else nil
	return if type(decoded) == "table" then decoded else nil
end

local function stringBytes(value: string): number
	local bytes = #value + 2
	for i = 1, #value do
		local byte = string.byte(value, i)
		if byte == 34 or byte == 92 or byte == 8 or byte == 9 or byte == 10 or byte == 12 or byte == 13 then
			bytes += 1
		elseif byte < 32 then
			bytes += 5
		end
	end
	return bytes
end

local function jsonBytes(value: string | number | boolean | Wire): number
	if type(value) == "string" then
		return stringBytes(value)
	elseif type(value) == "number" then
		return #string.format("%.17g", value)
	elseif type(value) == "boolean" then
		return if value then 4 else 5
	end
	local bytes = 2
	local separator = 0
	for key, child in value do
		bytes += separator + stringBytes(key) + 1 + jsonBytes(child)
		separator = 1
	end
	return bytes
end

local function serialize(value: string | number | boolean | Wire, parts: { string })
	if type(value) == "table" then
		local keys: { string } = {}
		for key in value do
			table.insert(keys, key)
		end
		table.sort(keys)
		table.insert(parts, "{")
		for _, key in keys do
			serialize(key, parts)
			serialize(value[key], parts)
		end
		table.insert(parts, "}")
	elseif type(value) == "string" then
		table.insert(parts, string.format("s%d:", #value))
		table.insert(parts, value)
	elseif type(value) == "number" then
		table.insert(parts, string.format("n%.17g;", if value == 0 then 0 else value))
	else
		table.insert(parts, if value then "T" else "F")
	end
end

function Codec.fingerprint(input: unknown, purpose: "DEATH_EFFECTS"?): string?
	local wire = Codec.pack(input)
	if wire == nil then return nil end
	local parts = { if purpose == "DEATH_EFFECTS" then "STR-DEATH-EFFECTS-v1:" else "STR-NEW-RUN-v1:" }
	serialize(wire, parts)
	return sha256(table.concat(parts))
end

Codec.jsonBytes = jsonBytes

return table.freeze(Codec)
