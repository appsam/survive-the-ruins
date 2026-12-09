--!strict

local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

local function new()
	local latest: Protocol.FullSync? = nil
	local generation = 0

	local function receiveWithGap(message: Protocol.SyncMessage): (boolean, boolean)
		if message.v ~= Protocol.VERSION then
			return false, false
		end
		local current = latest
		local full: Protocol.FullSync
		local nextGeneration = generation
		if message.kind == "SESSION" then
			if
				not Value.integer(message.generation, 1, 9007199254740991)
				or message.generation < generation
				or message.snapshot.kind ~= "FULL"
				or message.snapshot.v ~= Protocol.VERSION
			then
				return false, false
			end
			full, nextGeneration = message.snapshot, message.generation
			if nextGeneration > generation and current and current.sessionNonce == full.sessionNonce then
				return false, false
			end
		elseif message.kind == "DELTA" then
			if current == nil then
				return false, false
			end
			local decision = Protocol.classifySync({
				sessionNonce = current.sessionNonce,
				runId = current.runId,
				stateRevision = current.stateRevision,
				deathRevision = if current.fullSnapshot.death then current.fullSnapshot.death.revision else nil,
			}, message)
			if decision ~= "APPLY" then
				return false, decision == "REQUEST_SNAPSHOT"
			end
			local old, delta = current.fullSnapshot, message.delta
			full = Protocol.fullSync(current.sessionNonce, current.runId, message.stateRevision, {
				status = delta.runStatus or old.runStatus,
				day = delta.day or old.day,
				activeTimeMs = delta.activeTimeMs or old.activeTimeMs,
				player = {
					hp = delta.hp or old.hp,
					hunger = delta.hunger or old.hunger,
					selectedSlot = delta.selectedSlot or old.selectedSlot,
				},
			}, if (delta.runStatus or old.runStatus) == "DEAD_PENDING" then old.death else nil)
		else
			full = message
		end
		if nextGeneration == generation then
			if current == nil then
				return false, false
			end
			local cursor: Protocol.ClientCursor = {
				sessionNonce = current.sessionNonce,
				runId = current.runId,
				stateRevision = current.stateRevision,
				deathRevision = if current.fullSnapshot.death then current.fullSnapshot.death.revision else nil,
			}
			if Protocol.classifySync(cursor, full) ~= "APPLY" then
				return false, false
			end
		end
		local snapshot = full.fullSnapshot
		latest = Protocol.fullSync(full.sessionNonce, full.runId, full.stateRevision, {
			status = snapshot.runStatus,
			day = snapshot.day,
			activeTimeMs = snapshot.activeTimeMs,
			player = { hp = snapshot.hp, hunger = snapshot.hunger, selectedSlot = snapshot.selectedSlot },
		}, snapshot.death)
		generation = nextGeneration
		return true, false
	end

	return table.freeze({
		read = function(): Protocol.FullSync?
			return latest
		end,
		receive = function(message: Protocol.SyncMessage): boolean
			local accepted = receiveWithGap(message)
			return accepted
		end,
		receiveWithGap = receiveWithGap,
	})
end

local state = new()
return table.freeze({ new = new, read = state.read, receive = state.receive, receiveWithGap = state.receiveWithGap })
