--!strict

local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

local function new()
	local latest: Protocol.FullSync? = nil
	local generation = 0
	local clockMs: number? = nil

	-- A snapshot request returns a SESSION handshake even if the owner revision is unchanged.
	local function confirms(message: Protocol.SyncMessage): boolean
		if not latest or message.v ~= Protocol.VERSION or message.kind == "DELTA" then
			return false
		end
		local full: Protocol.FullSync
		if message.kind == "SESSION" then
			if message.generation ~= generation then return false end
			full = message.snapshot
		else
			full = message
		end
		return Value.equal((full :: unknown) :: Value.Data, (latest :: unknown) :: Value.Data)
	end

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
				-- The host also publishes a FULL at each active second. Its state
				-- revision can be unchanged when settlement has not committed.
				local time = full.fullSnapshot.activeTimeMs
				if full.runId == current.runId and full.sessionNonce == current.sessionNonce
					and full.stateRevision == current.stateRevision and Value.integer(time, 0, 9007199254740991) then
					clockMs = math.max(clockMs or 0, time)
				end
				return false, false
			end
		end
		local snapshot = full.fullSnapshot
		local sameOwner = current ~= nil and full.runId == current.runId and full.sessionNonce == current.sessionNonce
		clockMs = if Value.integer(snapshot.activeTimeMs, 0, 9007199254740991)
			then math.max(if sameOwner then clockMs or 0 else 0, snapshot.activeTimeMs) else nil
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
		activeTimeMs = function(): number? return clockMs end,
		read = function(): Protocol.FullSync?
			return latest
		end,
		receive = function(message: Protocol.SyncMessage): boolean
			local accepted = receiveWithGap(message)
			return accepted
		end,
		receiveWithGap = receiveWithGap,
		confirms = confirms,
	})
end

local state = new()
return table.freeze({ new = new, activeTimeMs = state.activeTimeMs, read = state.read, receive = state.receive, receiveWithGap = state.receiveWithGap, confirms = state.confirms })
