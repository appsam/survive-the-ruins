--!strict

local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")

local latest: Protocol.FullSync? = nil

return table.freeze({
	read = function(): Protocol.FullSync? return latest end,
	receive = function(message: Protocol.StateSync): boolean
		if message.v ~= Protocol.VERSION or message.kind ~= "FULL" then
			return false
		end
		local current = latest
		if current and current.sessionNonce == message.sessionNonce and current.runId == message.runId
			and current.stateRevision >= message.stateRevision then
			return false
		end
		local snapshot = message.fullSnapshot
		latest = Protocol.fullSync(message.sessionNonce, message.runId, message.stateRevision, {
			status = snapshot.runStatus, day = snapshot.day, activeTimeMs = snapshot.activeTimeMs,
			player = { hp = snapshot.hp, hunger = snapshot.hunger, selectedSlot = snapshot.selectedSlot },
		})
		return true
	end,
})
