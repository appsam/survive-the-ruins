--!strict
local ChangeSet = require("./ChangeSet")
local Coordinator = require("./Coordinator")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
type Read = Coordinator.ReadPort
type Batch = ChangeSet.Batch

local function new(read: Read)
	local pending: { [ChangeSet.Scope]: { [string]: ChangeSet.Write } } = {}
	local edits: { { scope: ChangeSet.Scope, key: string } } = {}
	local revision = read.revision()
	local view: Read = {
		revision = function() return revision end,
		read = function(scope, key)
			local scopeWrites = pending[scope]
			local latest = if scopeWrites then scopeWrites[key] else nil
			return if latest then latest.nextValue else read.read(scope, key)
		end,
	}
	local events: { ChangeSet.Event } = {}
	local function add(candidate: Batch): boolean
		if candidate.expectedRevision ~= revision or candidate.operationId ~= nil then return false end
		for _, plan in candidate.plans do
			for _, write in plan.writes do
				local scope, key = write.scope, write.key
				if ChangeSet.owners[scope] ~= plan.owner or view.read(scope, key) ~= write.expected then return false end
				local scopeWrites = pending[scope]
				if scopeWrites == nil then
					scopeWrites = {}
					pending[scope] = scopeWrites
				end
				if scopeWrites[key] == nil then table.insert(edits, { scope = scope, key = key }) end
				scopeWrites[key] = { scope = scope, key = key, expected = read.read(scope, key), nextValue = write.nextValue }
			end
		end
		if candidate.events then table.move(candidate.events, 1, #candidate.events, #events + 1, events) end
		return true
	end
	local function finish(): Batch
		local plans: { ChangeSet.Plan } = {}
		local owners: { [ChangeSet.Owner]: { ChangeSet.Write } } = {}
		for _, edit in edits do
			local write = pending[edit.scope][edit.key]
			local owner = ChangeSet.owners[edit.scope]
			local writes = owners[owner]
			if writes == nil then
				writes = {}
				owners[owner] = writes
				local plan: ChangeSet.Plan = { owner = owner, writes = writes }
				table.insert(plans, plan)
			end
			if not Value.equal(write.expected, write.nextValue) then table.insert(writes, write) end
		end
		return { expectedRevision = revision, plans = plans, events = if #events > 0 then events else nil }
	end
	return { view = view, add = add, finish = finish }
end

return table.freeze({ new = new })
