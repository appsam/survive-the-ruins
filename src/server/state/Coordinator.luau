--!strict

local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local State = require("./ServerState")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local ChangeSet = require("./ChangeSet")

type Scope = ChangeSet.Scope
export type Slice = ChangeSet.Slice
export type Slices = ChangeSet.Slices
export type Snapshot = { read revision: number, read slices: Slices }
export type WorldSnapshot = Snapshot & {
	read userId: number, read worldId: string, read runId: string,
	read status: "ACTIVE" | "DEAD_PENDING", read activeTimeMs: number,
}

export type ReadPort = {
	read revision: () -> number,
	read read: (Scope, string) -> Value.Data?,
}
type CheckWrite = (ChangeSet.Write, Value.Data?) -> Protocol.Code?
type Prepared = { snapshot: Snapshot, receipt: ChangeSet.Receipt }
export type Store = ReadPort & {
	read snapshot: () -> Snapshot,
	read matches: (State.WorldFence) -> boolean,
	read preview: (State.WorldFence, ChangeSet.Batch, CheckWrite) -> (Slices?, Protocol.Code?),
	read commit: (State.WorldFence, ChangeSet.Batch) -> (ChangeSet.Receipt?, Protocol.Code?),
}

local MAX_INTEGER = 9007199254740991
local Coordinator = {}

local function plainArray(value: unknown): boolean
	-- A metatable can run code in an iterator or index operation.
	if type(value) ~= "table" or getmetatable(value) ~= nil then
		return false
	end
	local sequence = value :: { unknown }
	local length = #sequence
	local count = 0
	for key in sequence do
		if not Value.integer(key, 1, length) then
			return false
		end
		count += 1
	end
	return count == length
end

function Coordinator.new(fence: State.WorldFence, revision: number, initial: Slices): Store
	assert(Value.integer(revision, 0, MAX_INTEGER), "invalid initial world revision")
	local binding = table.freeze(table.clone(fence))
	local slices: Slices = {}
	for scope, values in initial do
		assert(ChangeSet.owners[scope] ~= nil, "unknown state scope")
		local contents = Value.snapshot(values)
		assert(type(contents) == "table", "initial state must be inert data")
		slices[scope] = (contents :: unknown) :: Slice
	end
	local head: Snapshot = table.freeze({ revision = revision, slices = table.freeze(slices) })

	local function matches(current: State.WorldFence): boolean
		return current.worldId == binding.worldId
			and current.worldOwnerUserId == binding.worldOwnerUserId
			and current.runId == binding.runId
			and current.leaseId == binding.leaseId
			and current.leaseEpoch == binding.leaseEpoch
	end

	local function prepare(
		current: State.WorldFence, batch: ChangeSet.Batch, checkWrite: CheckWrite?
	): (Prepared?, Protocol.Code?)
		if current.runId ~= binding.runId then
			return nil, "STALE_RUN"
		end
		if not matches(current) then
			return nil, "STALE_SESSION"
		end
		if type(batch) ~= "table" or getmetatable(batch) ~= nil or not plainArray(batch.plans) then
			return nil, "INTERNAL_ERROR"
		end
		if batch.expectedRevision ~= head.revision then
			return nil, "CONFLICT"
		end
		if head.revision >= MAX_INTEGER or (batch.operationId ~= nil and not Value.isId(batch.operationId)) then
			return nil, "INTERNAL_ERROR"
		end

		local changed: Slices = {}
		local touched: { [Scope]: { [string]: boolean } } = {}
		for _, plan in batch.plans do
			if type(plan) ~= "table" or getmetatable(plan) ~= nil or not plainArray(plan.writes) then
				return nil, "INTERNAL_ERROR"
			end
			for _, write in plan.writes do
				if type(write) ~= "table" or getmetatable(write) ~= nil or not Value.isId(write.key) then
					return nil, "INTERNAL_ERROR"
				end
				local owner = ChangeSet.owners[write.scope]
				if owner == nil or owner ~= plan.owner then
					return nil, "NOT_OWNER"
				end
				local original = head.slices[write.scope]
				local old = if original then original[write.key] else nil
				if old ~= write.expected then
					return nil, "CONFLICT"
				end

				local draft = changed[write.scope]
				if draft == nil then
					draft = if original then table.clone(original) else {}
					changed[write.scope] = draft
					touched[write.scope] = {}
				end
				local keys = touched[write.scope]
				if keys[write.key] then
					return nil, "CONFLICT"
				end
				keys[write.key] = true
				local nextValue = if write.nextValue ~= nil then Value.snapshot(write.nextValue) else nil
				if write.nextValue ~= nil and nextValue == nil then
					return nil, "INTERNAL_ERROR"
				end
				local denied = if checkWrite then checkWrite(write, nextValue) else nil
				if denied then
					return nil, denied
				end
				draft[write.key] = nextValue
			end
		end

		local events: { ChangeSet.Event } = {}
		local ids: { [string]: boolean } = {}
		if batch.events ~= nil then
			if not plainArray(batch.events) then
				return nil, "INTERNAL_ERROR"
			end
			for _, event in batch.events do
				if type(event) ~= "table" or getmetatable(event) ~= nil
					or not Value.isId(event.id) or not Value.isId(event.kind) then
					return nil, "INTERNAL_ERROR"
				end
				if ids[event.id] then
					return nil, "CONFLICT"
				end
				ids[event.id] = true
				table.insert(events, table.freeze({ id = event.id, kind = event.kind }))
			end
		end
		if next(changed) == nil then
			return nil, "INVALID_STATE"
		end

		local nextSlices: Slices = table.clone(head.slices)
		for scope, values in changed do
			nextSlices[scope] = table.freeze(values)
		end
		local nextRevision = head.revision + 1
		local receipt = table.freeze({
			revision = nextRevision, events = table.freeze(events), operationId = batch.operationId,
		})
		local snapshot = table.freeze({ revision = nextRevision, slices = table.freeze(nextSlices) })
		return { snapshot = snapshot, receipt = receipt }, nil
	end

	local function commit(current: State.WorldFence, batch: ChangeSet.Batch): (ChangeSet.Receipt?, Protocol.Code?)
		local prepared, denied = prepare(current, batch, nil)
		if not prepared then
			return nil, denied
		end
		head = prepared.snapshot
		return prepared.receipt, nil
	end

	return table.freeze({
		revision = function() return head.revision end,
		snapshot = function() return head end,
		read = function(scope: Scope, key: string): Value.Data?
			local slice = head.slices[scope]
			return if slice then slice[key] else nil
		end,
		matches = matches,
		preview = function(current: State.WorldFence, batch: ChangeSet.Batch, checkWrite: CheckWrite): (Slices?, Protocol.Code?)
			local prepared, denied = prepare(current, batch, checkWrite)
			return if prepared then prepared.snapshot.slices else nil, denied
		end,
		commit = commit,
	})
end

return table.freeze(Coordinator)
