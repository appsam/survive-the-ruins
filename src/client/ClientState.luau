--!strict

local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

local function new()
	local latest: Protocol.FullSync? = nil
	local generation = 0

	local function receive(message: Protocol.SyncMessage): boolean
		if message.v ~= Protocol.VERSION or message.kind == "DELTA" then
			return false
		end
		local current = latest
		local full: Protocol.FullSync
		local nextGeneration = generation
		if message.kind == "SESSION" then
			if not Value.integer(message.generation, 1, 9007199254740991) or message.generation < generation
				or message.snapshot.kind ~= "FULL" or message.snapshot.v ~= Protocol.VERSION then
				return false
			end
			full, nextGeneration = message.snapshot, message.generation
			if nextGeneration > generation and current and current.sessionNonce == full.sessionNonce then
				return false
			end
		else
			full = message
		end
		if nextGeneration == generation then
			if current == nil then
				return false
			end
			local cursor: Protocol.ClientCursor = {
				sessionNonce = current.sessionNonce, runId = current.runId, stateRevision = current.stateRevision,
			}
			if Protocol.classifySync(cursor, full) ~= "APPLY" then
				return false
			end
		end
		local snapshot = full.fullSnapshot
		latest = Protocol.fullSync(full.sessionNonce, full.runId, full.stateRevision, {
			status = snapshot.runStatus, day = snapshot.day, activeTimeMs = snapshot.activeTimeMs,
			player = { hp = snapshot.hp, hunger = snapshot.hunger, selectedSlot = snapshot.selectedSlot },
		})
		generation = nextGeneration
		return true
	end

	return table.freeze({ read = function(): Protocol.FullSync? return latest end, receive = receive })
end

local state = new()
return table.freeze({ new = new, read = state.read, receive = state.receive })
