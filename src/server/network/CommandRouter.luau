--!strict

local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local State = require("../state/ServerState")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local ChangeSet = require("../state/ChangeSet")
local Coordinator = require("../state/Coordinator")
local Schema = require("../security/CommandSchema")

type Context = State.CommandContext
type Reply = Protocol.CommandResult
type ResultData = Protocol.PublicResult
type Command = Protocol.Command

export type Decision =
	{ kind: "REJECT", code: Protocol.Code }
	| { kind: "READ", result: ResultData? }
	| { kind: "WRITE", batch: ChangeSet.Batch, result: ResultData?, partial: boolean? }
export type Planner = (Context, Command, Coordinator.ReadPort) -> Decision
export type Authority = Coordinator.ReadPort & {
	read context: () -> Context?,
	read checkAuthority: (Context) -> Protocol.Code?,
	read commit: (Context, ChangeSet.Batch) -> (ChangeSet.Receipt?, Protocol.Code?),
}
export type Ports = {
	planners: { [string]: Planner },
	durable: ((Context, Command) -> Protocol.Code)?,
	validateSetting: ((string, string | number | boolean) -> boolean)?,
	admit: ((Context, string) -> boolean)?,
}

type Cached = { name: string, payload: Value.Dictionary, reply: Reply }
type Session = { context: Context, newest: number, entries: { [number]: Cached }, order: { number } }

local Router = {}

local function sameSession(a: Context, b: Context): boolean
	return a.actorUserId == b.actorUserId and a.worldOwnerUserId == b.worldOwnerUserId
		and a.worldId == b.worldId and a.runId == b.runId and a.sessionNonce == b.sessionNonce
		and a.leaseId == b.leaseId and a.leaseEpoch == b.leaseEpoch
end

local function authorize(context: Context?, actor: number, command: Protocol.Header): Protocol.Code?
	if context == nil then
		return "NOT_READY"
	end
	if context.actorUserId ~= actor or context.worldOwnerUserId ~= actor then
		return "NOT_OWNER"
	end
	if command.runId ~= context.runId then
		return "STALE_RUN"
	end
	if command.sessionNonce ~= context.sessionNonce or context.phase == "SESSION_LOST" then
		return "STALE_SESSION"
	end
	return nil
end

local function phaseError(context: Context, name: string): Protocol.Code?
	local deathCommand = name == "Payment.RequestRevive" or name == "Payment.UseRevive" or name == "Run.NewGame"
	if context.phase == "ACTIVE" then
		return if deathCommand then "INVALID_STATE" else nil
	elseif context.phase == "DEAD_PENDING" then
		if name == "Sync.Request" or deathCommand then
			return nil
		end
		return "DEAD_PENDING"
	elseif context.phase == "PAUSED_STORAGE" then
		return "STORAGE_UNAVAILABLE"
	end
	return "NOT_READY"
end

local function response(command: Protocol.Header?, code: Protocol.Code, revision: number?, result: ResultData?): Reply
	return table.freeze({
		v = Protocol.VERSION, sessionNonce = if command then command.sessionNonce else nil,
		runId = if command then command.runId else nil, seq = if command then command.seq else nil,
		ok = code == "OK" or code == "PARTIAL", code = code, stateRevision = revision, result = result,
	})
end

local function publicResult(data: ResultData?): (boolean, ResultData?)
	if data == nil then
		return true, nil
	end
	if type(data) ~= "table" or getmetatable(data) ~= nil then
		return false, nil
	end
	for key in (data :: unknown) :: { [string]: unknown } do
		if key ~= "jobId" and key ~= "actionToken" and key ~= "acceptedQuantity" and key ~= "remainingQuantity" then
			return false, nil
		end
	end
	local cap = 9007199254740991
	if (data.jobId ~= nil and not Value.isId(data.jobId)) or (data.actionToken ~= nil and not Value.isId(data.actionToken))
		or (data.acceptedQuantity ~= nil and not Value.integer(data.acceptedQuantity, 1, cap))
		or (data.remainingQuantity ~= nil and not Value.integer(data.remainingQuantity, 0, cap)) then
		return false, nil
	end
	return true, table.freeze(table.clone(data))
end

function Router.new(store: Authority, ports: Ports, replayCapacity: number)
	assert(Value.integer(replayCapacity, 1, 1024), "replay capacity must be bounded")
	local session: Session? = nil
	local busy = false
	local read: Coordinator.ReadPort = table.freeze({ read = store.read, revision = store.revision })
	local planners = table.freeze(table.clone(ports.planners))

	local function run(context: Context, command: Command): (Reply, ChangeSet.Receipt?)
		local revision = store.revision()
		local name: string = command.command
		local header: Protocol.Header = command
		local blocked = phaseError(context, name)
		if blocked then
			return response(header, blocked, revision, nil), nil
		end
		if ports.admit and not ports.admit(context, name) then
			return response(header, "RATE_LIMITED", revision, nil), nil
		end
		-- The session port may yield. The router keeps its replay slot and single writer gate.
		if name == "Run.NewGame" or name == "Payment.UseRevive" or (name == "Payment.RequestRevive" and ports.durable) then
			local durable = ports.durable
			local code = if durable then durable(context, command) else "STORAGE_UNAVAILABLE"
			return response(header, code, revision, nil), nil
		end
		if command.command == "Settings.Update" then
			local validate = ports.validateSetting
			if validate == nil or not validate(command.payload.key, command.payload.value) then
				return response(header, "BAD_REQUEST", revision, nil), nil
			end
		end
		local planner = planners[name]
		if planner == nil then
			return response(header, "NOT_READY", revision, nil), nil
		end

		local thread = coroutine.create(planner)
		local ok, decision = coroutine.resume(thread, context, command, read)
		if coroutine.status(thread) ~= "dead" then
			coroutine.close(thread)
			return response(header, "INTERNAL_ERROR", store.revision(), nil), nil
		end
		if not ok or type(decision) ~= "table" then
			return response(header, "INTERNAL_ERROR", store.revision(), nil), nil
		end

		local latest = store.context()
		local invalid = authorize(latest, context.actorUserId, header)
		if latest == nil or invalid or not sameSession(context, latest)
			or latest.phaseRevision ~= context.phaseRevision then
			return response(header, invalid or "STALE_SESSION", nil, nil), nil
		end
		local stale = store.checkAuthority(context)
		if stale then
			return response(header, stale, nil, nil), nil
		end
		blocked = phaseError(latest, name)
		if blocked then
			return response(header, blocked, store.revision(), nil), nil
		end
		if revision ~= store.revision() then
			return response(header, "CONFLICT", store.revision(), nil), nil
		end

		local planned = (decision :: unknown) :: Decision
		if planned.kind == "REJECT" then
			local code = planned.code
			return response(header, if code == "OK" or code == "PARTIAL" then "INTERNAL_ERROR" else code, revision, nil), nil
		end
		local safe, result = publicResult(planned.result)
		if not safe then
			return response(header, "INTERNAL_ERROR", revision, nil), nil
		end
		if planned.kind == "READ" then
			return response(header, "OK", revision, result), nil
		end
		if name == "Sync.Request" or (planned.partial and (result == nil
			or result.acceptedQuantity == nil or result.remainingQuantity == nil or result.remainingQuantity <= 0)) then
			return response(header, "INTERNAL_ERROR", revision, nil), nil
		end
		local receipt, code = store.commit(context, planned.batch)
		if receipt == nil then
			return response(header, code or "INTERNAL_ERROR", store.revision(), nil), nil
		end
		return response(header, if planned.partial then "PARTIAL" else "OK", receipt.revision, result), receipt
	end

	local function handle(actorUserId: number, raw: unknown): (Reply, ChangeSet.Receipt?)
		local parsed, parseError = Schema.parse(raw)
		if parsed == nil then
			return response(nil, parseError or "BAD_REQUEST", nil, nil), nil
		end
		local command = parsed.command
		local header: Protocol.Header = command
		local contextRead, context = pcall(store.context)
		if not contextRead then
			return response(header, "INTERNAL_ERROR", nil, nil), nil
		end
		local denied = authorize(context, actorUserId, header)
		if denied or context == nil then
			return response(header, denied or "NOT_READY", nil, nil), nil
		end
		local stale = store.checkAuthority(context)
		if stale then
			return response(header, stale, nil, nil), nil
		end
		if busy then
			return response(header, "CONFLICT", store.revision(), nil), nil
		end

		local frozenContext: Context = table.freeze(table.clone(context))
		local previous = session
		local current: Session
		if previous == nil or previous.context.sessionNonce ~= context.sessionNonce then
			current = { context = frozenContext, newest = 0, entries = {}, order = {} }
			session = current
		elseif sameSession(previous.context, context) then
			current = previous
		else
			return response(header, "STALE_SESSION", nil, nil), nil
		end

		local seq = command.seq
		if seq <= current.newest then
			local entry = current.entries[seq]
			if entry == nil then
				return response(header, "STALE_REQUEST", store.revision(), nil), nil
			end
			if entry.name ~= command.command or not Value.equal(entry.payload, parsed.payload) then
				return response(header, "CONFLICT", store.revision(), nil), nil
			end
			return entry.reply, nil
		end

		current.newest = seq
		busy = true
		local success, outcome, receipt = pcall(run, frozenContext, command)
		busy = false
		local reply = if success then outcome else response(header, "INTERNAL_ERROR", store.revision(), nil)
		current.entries[seq] = { name = command.command, payload = parsed.payload, reply = reply }
		table.insert(current.order, seq)
		if #current.order > replayCapacity then
			local evicted = table.remove(current.order, 1)
			if evicted ~= nil then
				current.entries[evicted] = nil
			end
		end
		return reply, if success then receipt else nil
	end

	return table.freeze({ handle = handle })
end

return table.freeze(Router)
