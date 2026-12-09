--!strict

local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local ChangeSet = require("../state/ChangeSet")
local Data = require("../config/RuntimeData")
local Port = require("../persistence/DataStorePort")
local ReceiptPort = require("../persistence/ReceiptPort")
local SaveCapture = require("../persistence/SaveCapture")
local Schema = require("../persistence/SaveSchema")
local WorldSession = require("../persistence/WorldSession")
local PathQueue = require("../simulation/PathQueue")
local SpatialIndex = require("../simulation/SpatialIndex")
local SaveService = require("../services/SaveService")
local WorldService = require("../services/WorldService")
local Inventory = require("../services/InventoryService")
local DropExpiry = require("../simulation/DropExpiry")
local CommandRouter = require("../network/CommandRouter")
local Environment = require("./Environment")

local ServerSession = {}
local REPLAY_CAPACITY = 64
local SNAPSHOT_INTERVAL_MS = 750

export type Options = {
	read userId: number, read store: Port.Store, read unixMs: () -> number, read activeMs: () -> number,
	read newId: () -> string, read computePath: PathQueue.Compute, read spawn: SpatialIndex.Point,
	read publish: (Protocol.SyncMessage) -> (),
	read navigationVersion: (() -> number)?,
	read onCommit: ((ChangeSet.Receipt) -> ())?,
		read resolveProduct: (number) -> ReceiptPort.Product?,
	read planners: { [string]: CommandRouter.Planner }?,
	read inventoryAccess: Inventory.Access?,
}
type Session = typeof(WorldSession.attach(nil :: never))
type Router = typeof(CommandRouter.new(nil :: never, nil :: never, 1))
type World = WorldService.World
type Failure = SaveService.Failure
export type CommitDelivery = "DELIVERED" | "FAILED"

function ServerSession.new(options: Options)
	assert(Environment.validateData(), "invalid common data versions or rules")
	local userId, newId = options.userId, options.newId
	local writer = SaveService.new({
		userId = userId, store = options.store, nowMs = options.unixMs,
		leaseId = newId(), validateCapture = SaveCapture.matches,
	})
	local session: Session? = nil
	local bound: World? = nil
	local router: Router? = nil
	local started, closing = false, false
	local generation = 0
	local lastSnapshotRequest: number? = nil
	local expireDrops = DropExpiry.new(newId)
	local onCommit = options.onCommit

	local function full(world: World): (Protocol.FullSync, WorldService.WorldContext)
		local context, time = world.context(), world.time()
		local player = world.read("player", "state")
		assert(type(player) == "table" and type(player.hp) == "number" and type(player.hunger) == "number"
			and type(player.selectedSlot) == "number", "invalid public player state")
		return Protocol.fullSync(context.sessionNonce, context.runId, world.revision(), {
			status = world.snapshot().status, day = time.day, activeTimeMs = time.activeTimeMs,
			player = { hp = player.hp, hunger = player.hunger, selectedSlot = player.selectedSlot },
		}), context
	end

	local function publish(world: World, handshake: boolean): boolean
		local snapshot, context = full(world)
		if world.checkAuthority(context) then
			return false
		end
		options.publish(if handshake then Protocol.sessionSync(generation, snapshot) else snapshot)
		return true
	end

	local function bindWorld(): boolean
		local current = session
		if current == nil or closing or not started then
			return false
		end
		local world = current.world()
		if bound == world then
			return true
		end
		local context, snapshot = world.context(), world.snapshot()
		if context.phase ~= "LOADING" or writer.status() ~= "READY" then
			return false
		end
		if snapshot.status == "ACTIVE" and Inventory.readContainer(world, "bag") == nil then
			local bag = Inventory.plan(world, { Inventory.openBag(userId) }, newId)
			if bag == nil or not world.initializeBag(context, bag) then
				return false
			end
		end
		if writer.stage(world.snapshot()) ~= nil then
			writer.abandon()
			world.pollAuthority()
			return false
		end
		local access: Inventory.Access = options.inventoryAccess or { check = function(): Protocol.Code? return "NOT_READY" end }
		local function inventory(context, command, read): CommandRouter.Decision
			local batch, failure, outcome = Inventory.planCommand(read, context, command, access, newId)
			if failure then return { kind = "REJECT", code = failure } end
			if batch == nil then return { kind = "READ" } end
			local result: Protocol.PublicResult? = if outcome then { acceptedQuantity = outcome.acceptedQuantity, remainingQuantity = outcome.remainingQuantity } else nil
			return { kind = "WRITE", batch = batch, result = result, partial = outcome ~= nil and outcome.remainingQuantity > 0 }
		end
		local planners: { [string]: CommandRouter.Planner } = {
			["Sync.Request"] = function(): CommandRouter.Decision return { kind = "READ" } end,
			["Inventory.Move"] = inventory, ["Inventory.Equip"] = inventory, ["Inventory.Unequip"] = inventory,
			["Inventory.SetQuickslot"] = inventory, ["Inventory.SelectQuickslot"] = inventory,
		}
		local supplied = options.planners
		if supplied then
			for command, planner in supplied do
				assert(planners[command] == nil, "common planner already registered")
				planners[command] = planner
			end
		end
		local nextRouter = CommandRouter.new(world, { planners = planners }, REPLAY_CAPACITY)
		if not world.transition(world.context(), snapshot.status) then
			return false
		end
		bound, router = world, nextRouter
		generation += 1
		lastSnapshotRequest = nil
		return publish(world, true)
	end

	local function requestSnapshot(actor: number): boolean
		local current, world = session, bound
		if actor ~= userId or closing or current == nil or world == nil or current.world() ~= world then
			return false
		end
		local context = world.context()
		if context.phase == "LOADING" or world.checkAuthority(context) then
			return false
		end
		local now = options.activeMs()
		if not Value.finite(now) or (lastSnapshotRequest and now - lastSnapshotRequest < SNAPSHOT_INTERVAL_MS) then
			return false
		end
		lastSnapshotRequest = now
		return publish(world, true)
	end

	local function deliver(receipt: ChangeSet.Receipt?): CommitDelivery?
		local consume = onCommit
		if receipt == nil or consume == nil then
			return nil
		end
		-- The router has already recorded the reply. Consumer errors cannot replay the committed plan.
		local thread = coroutine.create(consume)
		local ok = coroutine.resume(thread, receipt)
		if coroutine.status(thread) ~= "dead" then
			coroutine.close(thread)
			return "FAILED"
		end
		return if ok then "DELIVERED" else "FAILED"
	end

	local function acquire(): (boolean, Failure?)
		if closing then return false, "CLOSED" end
		if session then return true, nil end
		local saved, failure = writer.open(function()
			return WorldService.new({
				binding = { worldOwnerUserId = userId, worldId = newId(), runId = newId(),
					leaseId = newId(), leaseEpoch = 1, sessionNonce = newId() },
				rules = Data.rules.world, expansion = Data.rules.expansion, spawn = options.spawn,
				nowMs = options.activeMs, computePath = options.computePath, navigationVersion = options.navigationVersion,
			}).snapshot()
		end)
		if saved == nil then
			return false, failure
		end
		if closing then
			writer.close()
			return false, "CLOSED"
		end
		session = WorldSession.attach({
			writer = writer, rules = Data.rules.world, expansion = Data.rules.expansion, spawn = options.spawn,
			activeClockMs = options.activeMs, computePath = options.computePath, navigationVersion = options.navigationVersion,
			deferActivation = true,
			newNonce = newId, newDeathId = newId, newRunId = newId,
		})
		return true, nil
	end

	return table.freeze({
		acquire = acquire,
		world = function(): World? return if session then session.world() else nil end,
		activate = function(): boolean
			if session == nil or closing then return false end
			started = true
			if bindWorld() then return true end
			started = false
			return false
		end,
		watchdog = function()
			local current = session
			if current then
				current.pollAuthority()
				if bindWorld() then
					local world = current.world()
					local stepped = world.step()
					if stepped then expireDrops(world) end
				end
			end
		end,
		save = function(): (Schema.Record?, Failure?)
			local current = session
			if current == nil or closing or not started then
				return nil, if closing then "CLOSED" else "NOT_READY"
			end
			local saved, failure = current.tick()
			bindWorld()
			return saved, failure
		end,
		requestSnapshot = requestSnapshot,
		handle = function(actor: number, raw: unknown): (Protocol.CommandResult, CommitDelivery?)
			local current = router
			local world = bound
			if closing or current == nil or world == nil or session == nil or world ~= session.world() then
				return { v = Protocol.VERSION, ok = false, code = "NOT_READY" }, nil
			end
			local reply, receipt = current.handle(actor, raw)
			local delivery = deliver(receipt)
			if reply.ok and actor == userId then
				publish(world, false)
			end
			return reply, delivery
		end,
		beginDeath = function(cause: string): (Schema.Record?, Failure?)
			local current = session
			if closing or not started or current == nil then return nil, "NOT_READY" end
			local saved, failure = current.beginDeath(current.world().context(), newId(), cause)
			bindWorld()
			return saved, failure
		end,
		transition = function(request: WorldSession.TransitionRequest): (Schema.Record?, Failure?)
			local current = session
			if closing or not started or current == nil then return nil, "NOT_READY" end
			local saved, failure = current.transition(request)
			bindWorld()
			return saved, failure
		end,
		receive = function(receipt: ReceiptPort.Receipt): ReceiptPort.Decision
			if closing or not started or session == nil then return "NotProcessedYet" end
			return ReceiptPort.process(writer, receipt, options.resolveProduct)
		end,
		close = function(): (Schema.Record?, Failure?)
			closing = true
			local current = session
			if current then return current.close() end
			return writer.close()
		end,
	})
end

export type Controller = typeof(ServerSession.new(nil :: never))

return table.freeze(ServerSession)
