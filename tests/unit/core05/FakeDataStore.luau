--!strict

local Codec = require("@game/ServerScriptService/Server/persistence/Codec")
local DataStorePort = require("@game/ServerScriptService/Server/persistence/DataStorePort")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

local Fake = {}

function Fake.new(now: () -> number)
	local values: { [string]: unknown } = {}
	local controls = {
		failReads = 0, failWrites = 0, loseResponses = 0, writes = 0, updates = 0, reads = 0,
		pauseBeforeUpdate = false, pauseAfterUpdate = false, retryTransform = false,
	}
	local port: DataStorePort.Store = {
		getFresh = function(key)
			controls.reads += 1
			if controls.failReads > 0 then
				controls.failReads -= 1
				error("injected read failure")
			end
			return values[key]
		end,
		update = function(key, transform)
			controls.updates += 1
			if controls.pauseBeforeUpdate then
				controls.pauseBeforeUpdate = false
				coroutine.yield()
			end
			if controls.failWrites > 0 then
				controls.failWrites -= 1
				error("injected update failure")
			end
			local previous = values[key]
			if controls.retryTransform then
				controls.retryTransform = false
				transform(previous, now())
			end
			local nextValue = transform(previous, now())
			if nextValue == nil then
				return nil
			end
			local saved = Value.snapshot(nextValue)
			values[key] = saved
			controls.writes += 1
			if controls.pauseAfterUpdate then
				controls.pauseAfterUpdate = false
				coroutine.yield()
			end
			if controls.loseResponses > 0 then
				controls.loseResponses -= 1
				error("injected response loss after commit")
			end
			return saved
		end,
		measure = Codec.jsonBytes,
	}
	return {
		port = port, controls = controls,
		seed = function(key: string, value: unknown) values[key] = value end,
		raw = function(key: string): unknown return values[key] end,
	}
end

return Fake
