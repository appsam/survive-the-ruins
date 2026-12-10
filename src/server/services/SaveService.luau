--!strict

local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local Runtime = require("../config/RuntimeData")
local Schema = require("../persistence/SaveSchema")
local Durable = require("../persistence/DurableOperations")
local Codec = require("../persistence/Codec")
local DataStorePort = require("../persistence/DataStorePort")

local SaveCapture = require("../persistence/SaveCapture")

local SaveService = {}
local rules = Runtime.rules.save
local MAX = 9007199254740991
local RETRY_MS = { 2000, 4000, 8000, 15000 }

export type RuntimeAuthority = "READY" | "PAUSED_STORAGE" | "SESSION_LOST"
export type Status = "LOADING" | "READY" | "PAUSED_STORAGE" | "SESSION_LOST" | "CLOSED"
export type Failure = Schema.Error | Durable.Error | "UNAVAILABLE" | "BUSY" | "RETRY_PENDING" | "LOCKED"
	| "SESSION_LOST" | "NOT_READY" | "CLOSED"
export type Options = {
	read store: DataStorePort.Store, read userId: number, read leaseId: string, read nowMs: () -> number,
	read validateCapture: SaveCapture.Validate?,
}
type Kind = "ACQUIRE" | "SAVE" | "RENEW" | "OPERATION" | "CLOSE"
type Pending = {
	kind: Kind, id: string, startedAt: number, base: Schema.Record?, body: Schema.Record,
	generation: number?, operation: Value.Dictionary?, receipt: boolean?,
}

local function sameVersion(a: Schema.Record, b: Schema.Record): boolean
	return a.meta.storageRevision == b.meta.storageRevision
		and a.meta.lease.leaseId == b.meta.lease.leaseId and a.meta.lease.epoch == b.meta.lease.epoch
end

local function validTime(ms: number): boolean
	return Value.integer(ms, 0, MAX - rules.leaseMs)
end

function SaveService.new(options: Options)
	assert(Value.integer(options.userId, 1, MAX) and Value.isId(options.leaseId) and #options.leaseId <= 96)
	local store, userId, leaseId, nowMs = options.store, options.userId, options.leaseId, options.nowMs
	local validateCapture = options.validateCapture or SaveCapture.matches
	local key = "user:" .. string.format("%.0f", userId)
	local confirmed: Schema.Record? = nil
	local staged: Schema.RuntimeSnapshot? = nil
	local pending: Pending? = nil
	local status: Status = "LOADING"
	local inFlight = false
	local writeNumber, generation, retry, retryAt = 0, 0, 0, 0
	local nextSave, nextRenew = 0, 0
	local sizeBytes: number? = nil

	local stopAt: number? = nil
	local abandoned = false
	local authorityObserver: (() -> ())? = nil

	local function health(): Status
		local saved, attempt = confirmed, pending
		local now = nowMs()
		if saved and status ~= "CLOSED" and status ~= "SESSION_LOST" then
			local expires = saved.meta.lease.expiresAtUnixMs
			local pauseAt = if attempt then attempt.startedAt + rules.storageFailurePauseMs else expires
			if not validTime(now) then
				status, stopAt = "SESSION_LOST", nil
			elseif now >= expires then
				status, stopAt = "SESSION_LOST", math.min(expires, pauseAt)
			elseif now >= pauseAt then
				status, stopAt = "PAUSED_STORAGE", pauseAt
			end
		end
		return status
	end

	local function runtimeAuthority(): (RuntimeAuthority, number?)
		local current = health()
		if current == "READY" then
			return "READY", nil
		end
		local now = nowMs()
		return if current == "PAUSED_STORAGE" then "PAUSED_STORAGE" else "SESSION_LOST",
			if stopAt and validTime(now) then math.max(0, now - stopAt) else nil
	end

	local function checkResponseAuthority(): Status
		local current = health()
		local observer = authorityObserver
		if observer and (current == "PAUSED_STORAGE" or current == "SESSION_LOST") then
			observer()
		end
		return current
	end

	local function abandon()
		abandoned = true
		status = "SESSION_LOST"
	end

	local function unavailable(): (Schema.Record?, Failure?)
		retry = math.min(retry + 1, #RETRY_MS)
		retryAt = nowMs() + RETRY_MS[retry]
		health()
		return nil, "UNAVAILABLE"
	end

	local function readFresh(): (Schema.Record?, Failure?)
		local ok, raw = pcall(store.getFresh, key)
		if not ok then
			return nil, "UNAVAILABLE"
		end
		if raw == nil then
			return nil, nil
		end
		return Schema.decode(raw, userId)
	end

	local function queue(kind: Kind, base: Schema.Record?, body: Schema.Record, captured: number?, operation: Value.Dictionary?): Pending
		writeNumber += 1
		retry, retryAt = 0, 0
		return { kind = kind, id = leaseId .. "." .. writeNumber, startedAt = nowMs(), base = base, body = body,
			generation = captured, operation = operation }
	end

	local function transform(attempt: Pending, previous: unknown, at: number): Codec.Wire?
		if not validTime(at) then
			return nil
		end
		local base = attempt.base
		local current = if previous ~= nil then Schema.decode(previous, userId) else nil
		if base then
			if current == nil or not sameVersion(current, base) then
				return nil
			end
		elseif previous ~= nil then
			return nil
		end
		local old = if current then current.meta else nil
		local revision = if old then old.storageRevision else 0
		local epoch = if old then old.lease.epoch else 0
		if revision >= MAX or epoch >= MAX then
			return nil
		end
		if attempt.kind == "ACQUIRE" then
			if old and at < old.lease.expiresAtUnixMs then
				return nil
			end
			epoch += 1
		elseif old == nil or old.lease.leaseId ~= leaseId or at >= old.lease.expiresAtUnixMs then
			return nil
		end
		local record = table.clone(attempt.body)
		local meta = table.clone(record.meta)
		record.meta = meta
		meta.storageRevision = revision + 1
		meta.lastWriteId = attempt.id
		if attempt.kind == "SAVE" or attempt.kind == "OPERATION" or attempt.kind == "CLOSE" then
			meta.lastSaveAtUnixMs = at
		end
		meta.lease = { leaseId = leaseId, epoch = epoch,
			expiresAtUnixMs = if attempt.kind == "CLOSE" then 0 else at + rules.leaseMs }
		return Codec.pack(record)
	end

	local function committed(attempt: Pending, record: Schema.Record?): boolean
		return record ~= nil and record.meta.lastWriteId == attempt.id and record.meta.lease.leaseId == leaseId
			and record.meta.storageRevision == (if attempt.base then attempt.base.meta.storageRevision else 0) + 1
			and record.meta.lease.epoch == (if attempt.base then attempt.base.meta.lease.epoch else 0)
				+ (if attempt.kind == "ACQUIRE" then 1 else 0)
	end

	local function accept(attempt: Pending, record: Schema.Record): (Schema.Record?, Failure?)
		local now = nowMs()
		if status == "SESSION_LOST" or not validTime(now)
			or (attempt.kind ~= "CLOSE" and now >= record.meta.lease.expiresAtUnixMs) then
			status, pending = "SESSION_LOST", nil
			return nil, "SESSION_LOST"
		end
		confirmed = record
		pending, retry, retryAt = nil, 0, 0
		nextRenew = record.meta.lease.expiresAtUnixMs - rules.leaseMs + rules.leaseRenewMs
		if attempt.kind == "ACQUIRE" or attempt.kind == "SAVE" or attempt.kind == "OPERATION" then
			nextSave = now + rules.autosaveMs
		end
		if attempt.generation == generation then
			staged = nil
		end
		status = if attempt.kind == "CLOSE" then "CLOSED" else "READY"
		stopAt = nil
		local wire = Codec.pack(record)
		if wire then
			local ok, bytes = pcall(store.measure, wire)
			sizeBytes = if ok and Value.integer(bytes, 0, MAX) then bytes else nil
		end
		return record, nil
	end

	local function pump(): (Schema.Record?, Failure?)
		local currentHealth = health()
		if currentHealth == "SESSION_LOST" or currentHealth == "CLOSED" then
			return nil, if currentHealth == "CLOSED" then "CLOSED" else "SESSION_LOST"
		end
		if inFlight then
			return nil, "BUSY"
		end
		local attempt = pending
		if attempt == nil then
			return confirmed, nil
		end
		if nowMs() < retryAt then
			return nil, "RETRY_PENDING"
		end
		inFlight = true
		local ok, wire = pcall(store.update, key, function(previous, at)
			return if abandoned then nil else transform(attempt, previous, at)
		end)
		if checkResponseAuthority() == "SESSION_LOST" then
			inFlight, pending = false, nil
			return nil, "SESSION_LOST"
		end
		local record = if ok and wire ~= nil then Schema.decode(wire, userId) else nil
		local failure: Failure? = nil
		if not committed(attempt, record) then
			record, failure = readFresh()
		end
		-- While the network call was suspended, a heartbeat may have revoked this server's authority.
		if checkResponseAuthority() == "SESSION_LOST" then
			inFlight, pending = false, nil
			return nil, "SESSION_LOST"
		end
		if record and committed(attempt, record) then
			local result, rejected = accept(attempt, record)
			inFlight = false
			return result, rejected
		end
		inFlight = false
		if failure == "UNAVAILABLE" then
			return unavailable()
		elseif failure then
			pending = nil
			if attempt.kind ~= "ACQUIRE" then
				status = "SESSION_LOST"
			end
			return nil, failure
		end

		local base = attempt.base
		local same = if base then record ~= nil and sameVersion(base, record) else record == nil
		if same then
			return unavailable()
		end
		pending = nil
		if attempt.kind == "ACQUIRE" then
			return nil, if record and nowMs() < record.meta.lease.expiresAtUnixMs then "LOCKED" else "CONFLICT"
		end
		status = "SESSION_LOST"
		return nil, "SESSION_LOST"
	end

	local function open(create: () -> Schema.RuntimeSnapshot): (Schema.Record?, Failure?)
		if inFlight then
			return nil, "BUSY"
		end
		if confirmed or pending then
			return pump()
		end
		if not validTime(nowMs()) then
			return nil, "UNAVAILABLE"
		elseif nowMs() < retryAt then
			return nil, "RETRY_PENDING"
		end
		inFlight = true
		local saved, failure = readFresh()
		if failure then
			inFlight = false
			if failure == "UNAVAILABLE" then
				return unavailable()
			end
			return nil, failure
		end

		local body = saved
		if saved then
			if nowMs() < saved.meta.lease.expiresAtUnixMs then
				inFlight = false
				return nil, "LOCKED"
			end
		else
			local ok, snapshot = pcall(create)
			if ok and type(snapshot) == "table" and snapshot.userId == userId then
				body = Schema.initial(snapshot)
			end
		end
		inFlight = false
		if body == nil then
			return nil, "CORRUPT"
		end
		pending = queue("ACQUIRE", saved, body, nil, nil)
		return pump()
	end

	local function stage(snapshot: Schema.RuntimeSnapshot): Failure?
		local currentHealth = health()
		local saved, queued = confirmed, pending
		if currentHealth == "SESSION_LOST" or currentHealth == "CLOSED" then
			return if currentHealth == "CLOSED" then "CLOSED" else "SESSION_LOST"
		end
		if saved == nil then
			return "NOT_READY"
		elseif validateCapture(snapshot, "DEATH", saved.meta.lease.leaseId, saved.meta.lease.epoch) then
			return "INVALID_OPERATION"
		elseif queued and ((queued.kind == "OPERATION" and not queued.receipt) or queued.kind == "CLOSE") then
			return "BUSY"
		end
		if staged and (snapshot.revision < staged.revision or snapshot.activeTimeMs < staged.activeTimeMs) then
			return "CONFLICT"
		end
		local captured, failure = Schema.capture(saved, snapshot)
		if captured == nil then
			return failure or "CORRUPT"
		end
		generation += 1
		staged = Schema.runtime(captured)
		return nil
	end

	local function tick(): (Schema.Record?, Failure?)
		local currentHealth = health()
		local saved = confirmed
		if pending or currentHealth == "SESSION_LOST" or currentHealth == "CLOSED" then
			return pump()
		end
		if saved == nil then
			return nil, "NOT_READY"
		elseif nowMs() >= nextSave and staged then
			local captured, failure = Schema.capture(saved, staged)
			if captured == nil then
				return nil, failure or "CORRUPT"
			end
			pending = queue("SAVE", saved, captured, generation, nil)
		elseif nowMs() >= nextRenew then
			pending = queue("RENEW", saved, saved, nil, nil)
		end
		return pump()
	end

	local function submit(operation: Durable.Operation, capturedDeath: Schema.RuntimeSnapshot?): (Schema.Record?, Failure?)
		local currentHealth = health()
		local queued, saved = pending, confirmed
		if inFlight then
			return nil, "BUSY"
		elseif currentHealth == "SESSION_LOST" or currentHealth == "CLOSED" then
			return pump()
		elseif saved == nil then
			return nil, "NOT_READY"
		end
		local previous = saved.meta.operations[operation.id]
		if operation.kind == "NEW_RUN" and previous == nil
			and not validateCapture(operation.nextRun, "NEW_RUN", saved.meta.lease.leaseId, saved.meta.lease.epoch) then
			return nil, "INVALID_OPERATION"
		elseif operation.kind == "DEATH" and (capturedDeath == nil or capturedDeath.runId ~= operation.runId
			or capturedDeath.userId ~= saved.account.userId or capturedDeath.worldId ~= saved.account.worldId
			or not validateCapture(capturedDeath, "DEATH", saved.meta.lease.leaseId, saved.meta.lease.epoch)) then
			return nil, "INVALID_OPERATION"
		end
		local request = Value.snapshot(operation)
		if type(request) ~= "table" then
			return nil, "INVALID_OPERATION"
		end
		if queued then
			if queued.operation == nil then
				return nil, "BUSY"
			elseif not Value.equal(request, queued.operation) then
				return nil, if request.id == queued.operation.id then "CONFLICT" else "BUSY"
			end
			return pump()
		end
		if currentHealth == "PAUSED_STORAGE" then
			return nil, "UNAVAILABLE"
		end
		local base: Schema.Record? = saved
		if operation.kind == "DEATH" and capturedDeath and previous == nil then
			if staged and (staged.revision > capturedDeath.revision or staged.activeTimeMs > capturedDeath.activeTimeMs) then
				return nil, "CONFLICT"
			end
			local death = operation.death
			local expected = Schema.makeDeath(capturedDeath, death.deathId, death.cause, death.requiredReviveTier)
			if not Value.equal(Value.snapshot(expected), Value.snapshot(death)) then
				return nil, "CORRUPT"
			end
			base = Schema.capture(saved, capturedDeath)
		elseif staged then
			base = Schema.capture(saved, staged)
		end
		if base == nil then
			return nil, "CORRUPT"
		end
		local candidate, failure = Durable.plan(base, (request :: unknown) :: Durable.Operation)
		if failure == "ALREADY_APPLIED" then
			return saved, nil
		elseif candidate == nil then
			return nil, failure
		end
		local attempt = queue("OPERATION", saved, candidate, generation, request)
		attempt.receipt = operation.kind == "RECEIPT"
		pending = attempt
		return pump()
	end

	local function close(): (Schema.Record?, Failure?)
		if inFlight then
			return nil, "BUSY"
		end
		if health() == "SESSION_LOST" then
			return nil, "SESSION_LOST"
		elseif status == "CLOSED" then
			return confirmed, nil
		end
		local queued = pending
		if queued then
			local result, failure = pump()
			if failure or queued.kind == "CLOSE" then
				return result, failure
			end
		end
		local saved = confirmed
		if saved == nil then
			return nil, "NOT_READY"
		end
		local body = if staged then Schema.capture(saved, staged) else saved
		if body == nil then
			return nil, "CORRUPT"
		end
		pending = queue("CLOSE", saved, body, generation, nil)
		return pump()
	end

	return table.freeze({
		open = open, stage = stage, tick = tick, submit = submit, close = close,
		status = health, runtimeAuthority = runtimeAuthority, abandon = abandon,
		observeAuthority = function(observer: () -> ())
			assert(authorityObserver == nil, "writer already has a runtime session")
			authorityObserver = observer
		end,
		read = function(): Schema.Record? return confirmed end,
		rightsStatus = function(): {state:string, revision:number?}
			local current = health()
			local state = if retry > 0 or current == "PAUSED_STORAGE" or current == "SESSION_LOST" or current == "CLOSED" then "UNAVAILABLE"
				elseif current ~= "READY" or not confirmed or (pending and pending.kind == "OPERATION") then "PENDING"
				else "CONFIRMED"
			return {state=state, revision=if confirmed then confirmed.meta.storageRevision else nil}
		end,
		isDirty = function(): boolean return staged ~= nil end,
		transitionPending = function(): boolean return pending ~= nil and pending.kind == "OPERATION" end,
		size = function(): (number?, "TARGET" | "ABOVE_TARGET" | "WARNING"?)
			if sizeBytes == nil then return nil, nil end
			return sizeBytes, if sizeBytes >= rules.recordWarningBytes then "WARNING"
				elseif sizeBytes > rules.recordTargetBytes then "ABOVE_TARGET" else "TARGET"
		end,
	})
end

export type Writer = typeof(SaveService.new({} :: Options))

return table.freeze(SaveService)
