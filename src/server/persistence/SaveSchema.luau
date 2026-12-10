--!strict

local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local ChangeSet = require("../state/ChangeSet")
local Coordinator = require("../state/Coordinator")
local Runtime = require("../config/RuntimeData")
local SharedState = require("@game/ReplicatedStorage/Shared/types/State")
local Codec = require("./Codec")
local State = require("../state/ServerState")
local InventorySnapshot = require("./InventorySnapshot")

local Schema = {}
export type RuntimeSnapshot = Coordinator.WorldSnapshot
export type Lease = State.Lease
export type Stamp = State.OperationStamp
export type DeathState = State.DeathState
export type Right = State.Right
export type Receipt = State.StoredReceipt
export type Meta = State.ProfileMeta
export type Account = State.ProfileAccount
export type Payment = State.ProfilePayment
export type Run = State.RunState
export type Record = State.Profile
export type Error = "CORRUPT" | "UNSUPPORTED_VERSION"

local MAX = 9007199254740991
local accountScopes = { meta = true, accountPlayer = true, accountEntitlements = true, payment = true }
local statuses = { LOCKED = true, WORKING = true, REGEN_DELAY = true, REGEN = true, OPEN = true }

local function integer(value: unknown, minimum: number?): boolean
	return Value.integer(value, minimum or 0, MAX)
end

local function slice(value: unknown): boolean
	if type(value) ~= "table" then
		return false
	end
	for key in value do
		if not Value.isId(key) then
			return false
		end
	end
	return true
end

local function optionalSlice(value: unknown): boolean
	return value == nil or slice(value)
end

local function position(data: unknown): boolean
	if type(data) ~= "table" or getmetatable(data) ~= nil or #data ~= 3 then
		return false
	end
	local coordinates = data :: Value.Dictionary
	for key, coordinate in coordinates do
		if not Value.integer(key, 1, 3) or not Value.finite(coordinate) then
			return false
		end
	end
	return Value.finite(coordinates[1]) and Value.finite(coordinates[2]) and Value.finite(coordinates[3])
end

function Schema.revivePosition(data: unknown): SharedState.Position?
	if not position(data) then return nil end
	local coordinates = data :: SharedState.Position
	return table.freeze({ coordinates[1], coordinates[2], coordinates[3] })
end

local productTiers: { [string]: number } = {}
local validTiers: { [number]: boolean } = {}
for _, product in Runtime.products.developerProducts do
	productTiers[product.key] = product.baseTier
	validTiers[product.baseTier] = true
end

function Schema.reviveTier(tier: number): boolean
	return Value.integer(tier, 1, MAX) and validTiers[tier] == true
end

function Schema.productMatches(key: string, tier: number): boolean
	return Value.isId(key) and productTiers[key] ~= nil and productTiers[key] == tier
end

local function validDeath(value: Value.Data?): boolean
	return type(value) == "table" and Value.isId(value.deathId) and integer(value.day, 1)
		and type(value.requiredReviveTier) == "number" and validTiers[value.requiredReviveTier] == true
		and position(value.position) and Value.isId(value.cause)
end

function Schema.requiredReviveTier(snapshot: RuntimeSnapshot): number
	local day = math.floor(snapshot.activeTimeMs / Runtime.rules.world.dayDurationMs) + 1
	local progress = snapshot.slices.runProgress
	local count = if progress then progress.revivalCount else nil
	local column = math.min(if type(count) == "number" then count else 0, Runtime.products.successfulReviveCountMaxPriceIndex) + 1
	for index, band in Runtime.products.dayBands do
		local first, last = band[1], band[2]
		if type(first) == "number" and day >= first and (type(last) ~= "number" or day <= last) then
			return Runtime.products.priceMatrix[index][column]
		end
	end
	error("canonical revive day bands do not cover the active day")
end

function Schema.makeDeath(snapshot: RuntimeSnapshot, deathId: string, cause: string, tier: number): State.DeathRecord?
	local player = snapshot.slices.player
	local row = if player then player.state else nil
	if type(row) ~= "table" or not position(row.position) then
		return nil
	end
	local death: State.DeathRecord = {
		deathId = deathId, cause = cause, requiredReviveTier = tier,
		day = math.floor(snapshot.activeTimeMs / Runtime.rules.world.dayDurationMs) + 1,
		position = (row.position :: unknown) :: SharedState.Position,
	}
	return death
end

local function validRun(run: Run, userId: number, deaths: { [string]: DeathState }): boolean
	if not Value.isId(run.runId) or not integer(run.activeTimeMs) or not integer(run.worldRevision)
		or (run.status ~= "ACTIVE" and run.status ~= "DEAD_PENDING") or type(run.slices) ~= "table" then
		return false
	end
	for scope, data in run.slices do
		if ChangeSet.owners[scope] == nil or accountScopes[scope] or not slice(data) then
			return false
		end
	end
	local playerSlice = run.slices.player
	local player = if playerSlice then playerSlice.state else nil
	if type(player) ~= "table" or player.userId ~= userId or not position(player.position)
		or not integer(player.hp) or not integer(player.hunger) or not Value.finite(player.facing)
		or not Value.integer(player.selectedSlot, 1, Runtime.rules.inventory.quickslots)
		or not integer(player.reviveImmunityUntilActiveMs) then
		return false
	end
	local regions = run.slices.regions
	if regions == nil then
		return false
	end
	for _, id in { "S", "A", "B", "C", "D" } do
		local region = regions[id]
		if type(region) ~= "table" or region.id ~= id or type(region.status) ~= "string" or not statuses[region.status] then
			return false
		end
		if id == "A" or id == "B" then
			local scheduled = region.status == "WORKING" or region.status == "REGEN_DELAY" or region.status == "REGEN"
			if not integer(region.maxHp, 1) or not Value.integer(region.hp, 0, region.maxHp :: number)
				or not integer(region.requiredGrade, 1)
				or (region.status == "OPEN") ~= (region.hp == 0)
				or (if scheduled then not integer(region.nextAtMs) or not integer(region.firstHealAtMs)
					else region.nextAtMs ~= nil or region.firstHealAtMs ~= nil) then
				return false
			end
		elseif region.status ~= (if id == "S" then "OPEN" else "LOCKED") or region.nextAtMs ~= nil then
			return false
		end
	end
	local progress = run.slices.runProgress
	if progress and progress.revivalCount ~= nil and not integer(progress.revivalCount) then
		return false
	end
	local death = if progress then progress.death else nil
	if run.status == "DEAD_PENDING" then
		if not validDeath(death) or type(death) ~= "table" or type(death.deathId) ~= "string" or death.day ~= math.floor(run.activeTimeMs / Runtime.rules.world.dayDurationMs) + 1 or player.hp ~= 0 then
			return false
		end
		local pending = deaths[death.deathId]
		if pending == nil or pending.runId ~= run.runId or pending.outcome ~= "PENDING" then
			return false
		end
	elseif death ~= nil or player.hp == 0 then
		return false
	end
	return InventorySnapshot.valid(run.slices.inventory or {}, userId)
end

local function validFingerprint(value: unknown): boolean
	return value == nil or (type(value) == "string" and #value == 64 and string.match(value, "^[0-9a-f]+$") ~= nil)
end

local function validHistory(meta: Meta, payment: Payment): boolean
	if type(meta.operations) ~= "table" or type(meta.deaths) ~= "table"
		or type(payment.receipts) ~= "table" or type(payment.rights) ~= "table" then
		return false
	end
	if meta.lastDurableOperationId ~= nil and (not Value.isId(meta.lastDurableOperationId)
		or meta.operations[meta.lastDurableOperationId] == nil) then
		return false
	end
	local starts: { [string]: boolean } = {}
	local resolutions: { [string]: boolean } = {}
	local usedRights: { [string]: boolean } = {}
	for id, operation in meta.operations do
		if not Value.isId(id) or type(operation) ~= "table"
			or (operation.position ~= nil and (operation.kind ~= "REVIVE" or not position(operation.position)))
			or (operation.kind ~= "DEATH" and operation.kind ~= "REVIVE" and operation.kind ~= "NEW_RUN"
				and operation.kind ~= "RECEIPT") then
			return false
		end
		if operation.kind == "RECEIPT" then
			local receipt = if operation.key then payment.receipts[operation.key] else nil
			if type(receipt) ~= "table" or operation.reference ~= receipt.productKey or operation.amount ~= receipt.tier then
				return false
			end
		else
			local deathId = operation.deathId
			if type(deathId) ~= "string" or not Value.isId(deathId) or not Value.isId(operation.runId) then
				return false
			end
			local death = meta.deaths[deathId]
			if type(death) ~= "table" or death.runId ~= operation.runId then
				return false
			end
			if operation.kind == "DEATH" then
				local payload = (operation.death :: unknown) :: Value.Data?
				if starts[deathId] or not validDeath(payload) or type(payload) ~= "table" or payload.deathId ~= deathId
					or not validFingerprint(operation.fingerprint) then
					return false
				end
				starts[deathId] = true
			else
				if resolutions[deathId] then
					return false
				end
				if operation.kind == "REVIVE" then
					local key = operation.key
					local right = if key then payment.rights[key] else nil
					if key == nil or usedRights[key] or type(right) ~= "table" or right.status ~= "USED" or death.outcome ~= "REVIVED" then
						return false
					end
					usedRights[key] = true
				elseif death.outcome ~= "NEW_RUN" or not Value.isId(operation.reference) or operation.reference == operation.runId then
					return false
				elseif not validFingerprint(operation.fingerprint) then
					return false
				end
				resolutions[deathId] = true
			end
		end
	end
	for id, death in meta.deaths do
		if not Value.isId(id) or type(death) ~= "table" or not Value.isId(death.runId)
			or not starts[id] or (death.outcome == "PENDING") == (resolutions[id] == true) then
			return false
		end
	end
	for purchaseId, receipt in payment.receipts do
		if not Value.isId(purchaseId) or type(receipt) ~= "table" or not Value.isId(receipt.productKey)
			or not Value.isId(receipt.rightId) or not Schema.productMatches(receipt.productKey, receipt.tier) then
			return false
		end
		local right = payment.rights[receipt.rightId]
		if type(right) ~= "table" or right.purchaseId ~= purchaseId or right.tier ~= receipt.tier then
			return false
		end
	end
	for rightId, right in payment.rights do
		if type(right) ~= "table" or not Value.isId(rightId) or not Value.isId(right.purchaseId)
			or (right.status ~= "UNUSED" and right.status ~= "USED")
			or (right.status == "USED") ~= (usedRights[rightId] == true) then
			return false
		end
		local receipt = payment.receipts[right.purchaseId]
		if type(receipt) ~= "table" or receipt.rightId ~= rightId then
			return false
		end
	end
	return true
end

local function validate(data: Value.Dictionary, userId: number): (Record?, Error?)
	if type(data.meta) ~= "table" or type(data.account) ~= "table" or type(data.payment) ~= "table"
		or type(data.run) ~= "table" then
		return nil, "CORRUPT"
	end
	local record = (data :: unknown) :: Record
	local meta, account, payment = record.meta, record.account, record.payment
	if not integer(meta.schemaVersion, 1) or not integer(meta.definitionVersion, 1) or not integer(meta.mapVersion, 1) then
		return nil, "CORRUPT"
	end
	-- An older schema needs an explicit reviewed migration before its lease can be acquired.
	if meta.schemaVersion ~= Runtime.content.schemaVersion or meta.definitionVersion ~= Runtime.content.definitionVersion
		or meta.mapVersion ~= Runtime.mapBuildings.mapVersion then
		return nil, "UNSUPPORTED_VERSION"
	end
	local lease = meta.lease
	if not integer(userId, 1) or account.userId ~= userId or not Value.isId(account.worldId)
		or not integer(meta.storageRevision) or not integer(meta.lastSaveAtUnixMs)
		or (meta.lastWriteId ~= nil and not Value.isId(meta.lastWriteId))
		or type(lease) ~= "table" or not Value.isId(lease.leaseId) or not integer(lease.epoch)
		or not integer(lease.expiresAtUnixMs) or not optionalSlice(meta.runtime) or not optionalSlice(account.player)
		or not optionalSlice(account.entitlements) or not optionalSlice(payment.runtime) or not validHistory(meta, payment)
		or not validRun(record.run, userId, meta.deaths) then
		return nil, "CORRUPT"
	end
	local progress = record.run.slices.runProgress
	local death = if progress then progress.death else nil
	for id, entry in meta.deaths do
		if entry.outcome == "PENDING" and (type(death) ~= "table" or death.deathId ~= id) then
			return nil, "CORRUPT"
		end
	end
	return record, nil
end

function Schema.seal(input: Record, userId: number): (Record?, Error?)
	local safe = Value.snapshot(input)
	if type(safe) ~= "table" or not Codec.validText(safe) then
		return nil, "CORRUPT"
	end
	return validate(safe, userId)
end

function Schema.decode(wire: unknown, userId: number): (Record?, Error?)
	local data = Codec.unpack(wire)
	if data == nil then
		return nil, "CORRUPT"
	end
	local record, failure = validate(data, userId)
	if record and (record.meta.storageRevision == 0 or record.meta.lease.epoch == 0 or record.meta.lastWriteId == nil) then
		return nil, "CORRUPT"
	end
	if record then
		local old = record.meta.runtime
		local version = if old then old.accountRecordVersion else nil
		if version ~= nil and version ~= 1 then return nil,"UNSUPPORTED_VERSION" end
		if version == nil then
			-- All verified v1 records have durable operation identities, including older Runs.
			local metrics: ChangeSet.Slice = table.clone(old or {})
			local deaths,revives,best = 0,0,0
			for _,stamp in record.meta.operations do
				if stamp.kind=="DEATH" and stamp.death then
					deaths+=1
					best=math.max(best,stamp.death.day-1)
				elseif stamp.kind=="REVIVE" then revives+=1 end
			end
			metrics.accountRecordVersion=1
			metrics.lifetimeDeaths=deaths
			metrics.successfulRevives=revives
			metrics.bestCompletedDays=math.max(best, math.floor(record.run.activeTimeMs/Runtime.rules.world.dayDurationMs))
			local migrated=table.clone(record)
			migrated.meta=table.clone(record.meta)
			migrated.meta.runtime=metrics
			return Schema.seal(migrated,userId)
		end
	end
	return record, failure
end

function Schema.run(snapshot: RuntimeSnapshot): Run
	local slices: Coordinator.Slices = {}
	for scope, values in snapshot.slices do
		if not accountScopes[scope] then
			slices[scope] = values
		end
	end
	return { runId = snapshot.runId, status = snapshot.status, activeTimeMs = snapshot.activeTimeMs,
		worldRevision = snapshot.revision, slices = slices }
end

function Schema.runtime(record: Record): RuntimeSnapshot
	local slices = table.clone(record.run.slices)
	local meta, account, entitlements, payment = record.meta.runtime, record.account.player, record.account.entitlements, record.payment.runtime
	if meta then slices.meta = meta end
	if account then slices.accountPlayer = account end
	if entitlements then slices.accountEntitlements = entitlements end
	if payment then slices.payment = payment end
	table.freeze(slices)
	local snapshot: RuntimeSnapshot = {
		userId = record.account.userId, worldId = record.account.worldId, runId = record.run.runId,
		status = record.run.status, activeTimeMs = record.run.activeTimeMs, revision = record.run.worldRevision, slices = slices,
	}
	table.freeze(snapshot)
	return snapshot
end

function Schema.capture(record: Record, snapshot: RuntimeSnapshot): (Record?, Error?)
	if snapshot.userId ~= record.account.userId or snapshot.worldId ~= record.account.worldId
		or snapshot.runId ~= record.run.runId or snapshot.status ~= record.run.status
		or not integer(snapshot.revision) or not integer(snapshot.activeTimeMs) or type(snapshot.slices) ~= "table"
		or snapshot.revision < record.run.worldRevision or snapshot.activeTimeMs < record.run.activeTimeMs then
		return nil, "CORRUPT"
	end
	local nextRecord = table.clone(record)
	nextRecord.run = Schema.run(snapshot)
	nextRecord.account = table.clone(record.account)
	nextRecord.account.player = snapshot.slices.accountPlayer
	nextRecord.account.entitlements = snapshot.slices.accountEntitlements
	nextRecord.payment = table.clone(record.payment)
	nextRecord.payment.runtime = snapshot.slices.payment
	nextRecord.meta = table.clone(record.meta)
	nextRecord.meta.runtime = snapshot.slices.meta
	return Schema.seal(nextRecord, record.account.userId)
end

function Schema.initial(snapshot: RuntimeSnapshot): (Record?, Error?)
	if snapshot.status ~= "ACTIVE" or snapshot.activeTimeMs ~= 0 or type(snapshot.slices) ~= "table" then
		return nil, "CORRUPT"
	end
	local record: Record = {
		account = { userId = snapshot.userId, worldId = snapshot.worldId },
		payment = { receipts = {}, rights = {} },
		meta = { schemaVersion = Runtime.content.schemaVersion, definitionVersion = Runtime.content.definitionVersion,
			mapVersion = Runtime.mapBuildings.mapVersion, storageRevision = 0, lastSaveAtUnixMs = 0,
			lease = { leaseId = "unassigned", epoch = 0, expiresAtUnixMs = 0 }, operations = {}, deaths = {} },
		run = Schema.run(snapshot),
	}
	return Schema.capture(record, snapshot)
end

return table.freeze(Schema)
