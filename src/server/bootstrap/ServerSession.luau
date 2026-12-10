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
local Monetization = require("../services/MonetizationService")
local Player = require("../services/PlayerService")
local SharedState = require("@game/ReplicatedStorage/Shared/types/State")
local DropExpiry = require("../simulation/DropExpiry")
local CommandRouter = require("../network/CommandRouter")
local Environment = require("./Environment")

local ServerSession = {}
local REPLAY_CAPACITY = 64
local SNAPSHOT_INTERVAL_MS = 750

export type CharacterPreparation = {
	read position: SharedState.Position, read hp: number, read context: WorldService.WorldContext,
	read isCurrent: () -> boolean,
}
export type CompleteCharacter = (boolean, (() -> boolean)?) -> ()
export type PrepareCharacter = (CharacterPreparation, CompleteCharacter) -> ()
export type Gameplay = {
	read planners: { [string]: CommandRouter.Planner },
	read inventoryAccess: Inventory.Access,
	read beforeCommand: () -> (),
	read step: () -> (Player.DeathPlan?, string?),
	read speed: () -> number,
}
export type Options = {
	read userId: number, read store: Port.Store, read unixMs: () -> number, read activeMs: () -> number,
	read newId: () -> string, read computePath: PathQueue.Compute, read spawn: SpatialIndex.Point,
	read publish: (Protocol.SyncMessage) -> (),
	read prepareCharacter: PrepareCharacter,
	read navigationVersion: (() -> number)?,
	read onCommit: ((ChangeSet.Receipt) -> ())?,
	read resolveProduct: (number) -> ReceiptPort.Product?,
	read mockPurchase: Monetization.Purchase?,
	read resolveRevivePosition: ((SharedState.Position) -> SharedState.Position?)?,
	read survival: boolean?,
	read nextSessionGeneration: (() -> number)?,
	read gameplay: ((WorldService.World) -> Gameplay)?,
	read planners: { [string]: CommandRouter.Planner }?,
	read inventoryAccess: Inventory.Access?,
}
type Session = typeof(WorldSession.attach(nil :: never))
type Router = typeof(CommandRouter.new(nil :: never, nil :: never, 1))
type World = WorldService.World
type Failure = SaveService.Failure
type Preparation = { world: World, context: WorldService.WorldContext, ready: boolean, expiresAt: number, stillReady: (() -> boolean)?, retryAt: number? }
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
	local preparation: Preparation? = nil
	local gameplay: Gameplay? = nil
	local failedMount: { world: World, retryAt: number }? = nil
	local expireDrops = DropExpiry.new(newId)
	local onCommit = options.onCommit
	local monetization = Monetization.new(writer, newId, options.resolveProduct, options.mockPurchase)
	local publishedDeathRevision: number? = nil

	local function full(world: World): (Protocol.FullSync, WorldService.WorldContext)
		local context, time = world.context(), world.time()
		local stored = if context.phase == "DEAD_PENDING" then writer.read() else nil
		local death = if stored then monetization.view(stored) else nil
		local player = world.read("player", "state")
		assert(type(player) == "table" and type(player.hp) == "number" and type(player.hunger) == "number"
			and type(player.selectedSlot) == "number", "invalid public player state")
		return Protocol.fullSync(context.sessionNonce, context.runId, world.revision(), {
			status = world.snapshot().status, day = time.day, activeTimeMs = time.activeTimeMs,
			player = { hp = player.hp, hunger = player.hunger, selectedSlot = player.selectedSlot },
		}, death), context
	end

	local function publish(world: World, handshake: boolean): boolean
		local snapshot, context = full(world)
		if world.checkAuthority(context) then
			return false
		end
		publishedDeathRevision = if snapshot.fullSnapshot.death then snapshot.fullSnapshot.death.revision else nil
		options.publish(if handshake then Protocol.sessionSync(generation, snapshot) else snapshot)
		return true
	end

	local function durable(context: WorldService.WorldContext, command: Protocol.Command): Protocol.Code
		local activeSession, record = session, writer.read()
		if activeSession == nil or record == nil or writer.status() ~= "READY" then
			return "STORAGE_UNAVAILABLE"
		end
		if command.command == "Payment.RequestRevive" then
			return monetization.request(record, command.payload.deathId)
		end
		local request: WorldSession.TransitionRequest
		if command.command == "Payment.UseRevive" then
			local right = monetization.eligibleRight(record, command.payload.deathId, command.payload.reviveRightId)
			if right == nil then return "ENTITLEMENT_REQUIRED" end
			local revive: WorldSession.TransitionRequest = {
				kind = "REVIVE", id = newId(), runId = context.runId, deathId = command.payload.deathId, rightId = right,
			}
			request = revive
		elseif command.command == "Run.NewGame" then
			request = { kind = "NEW_RUN", id = newId(), runId = context.runId, deathId = command.payload.deathId }
		else
			return "BAD_REQUEST"
		end
		local saved, failure = activeSession.transition(request)
		if saved then return "OK" end
		if failure == "SESSION_LOST" then return "STALE_SESSION" end
		if failure == "CONFLICT" then return "CONFLICT" end
		if failure == "INVALID_OPERATION" then return "INVALID_STATE" end
		return "STORAGE_UNAVAILABLE"
	end

	-- Native character loading may yield. Only the current request can acknowledge readiness.
	local function fenced(world: World, context: WorldService.WorldContext): boolean
		local current = session
		return started and not closing and current ~= nil and current.world() == world
			and context.phase == "LOADING" and world.checkAuthority(context) == nil and writer.status() == "READY"
	end

	local function verifyReady(verify: (() -> boolean)?): boolean
		if verify == nil then return true end
		local ok, ready = pcall(verify)
		return ok and ready == true
	end

	local function characterReady(world: World, context: WorldService.WorldContext): boolean
		local previous = preparation
		if previous and not fenced(previous.world, previous.context) then
			previous = nil
			preparation = nil
		end
		if previous then
			if previous.ready then
				local verify = previous.stillReady
				if verifyReady(verify) then return true end
				previous.ready = false
				previous.retryAt = options.activeMs() + 1000
			end
			if options.activeMs() < (previous.retryAt or previous.expiresAt) then return false end
		end
		local player = assert(Player.read(world))
		local request: Preparation = { world = world, context = context, ready = false, expiresAt = options.activeMs() + 15000 }
		preparation = request
		local function isCurrent(): boolean
			return preparation == request and not request.ready and request.retryAt == nil
				and options.activeMs() < request.expiresAt and fenced(world, context)
		end
		local function complete(ready: boolean, stillReady: (() -> boolean)?)
			if not isCurrent() then return end
			if ready then
				request.ready, request.stillReady = true, stillReady
			else
				request.retryAt = options.activeMs() + 1000
			end
		end
		local ok = pcall(options.prepareCharacter, table.freeze({
			position = player.position, hp = player.hp, context = context, isCurrent = isCurrent,
		}), complete)
		if not ok then complete(false) end
		return request.ready and verifyReady(request.stillReady) and fenced(world, context)
	end

	local function bindWorld(): boolean
		local current = session
		if current == nil or closing or not started then
			return false
		end
		local world = current.world()
		local context, snapshot = world.context(), world.snapshot()
		if bound == world and context.phase ~= "LOADING" then return true end
		if context.phase ~= "LOADING" or writer.status() ~= "READY" then
			return false
		end
		if snapshot.status == "ACTIVE" and Inventory.readContainer(world, "bag") == nil then
			local bag = Inventory.plan(world, { Inventory.openBag(userId) }, newId)
			if bag == nil or not world.initializeBag(context, bag) then
				return false
			end
		end
		if snapshot.status == "ACTIVE" and not characterReady(world, context) then return false end
		if not fenced(world, context) then return false end
		if writer.stage(world.snapshot()) ~= nil then
			writer.abandon()
			world.pollAuthority()
			return false
		end
		if bound == world then
			if not world.transition(context, snapshot.status) then return false end
			preparation = nil
			return publish(world, true)
		end
		local factory = options.gameplay
		local live: Gameplay? = nil
		if factory then
			local prior = failedMount
			local now = options.activeMs()
			if prior and prior.world == world and now < prior.retryAt then return false end
			local ok, mounted = pcall(factory, world)
			if not ok then
				failedMount = { world = world, retryAt = now + 1000 }
				return false
			end
			failedMount, live = nil, mounted
		end
		local access: Inventory.Access = (if live then live.inventoryAccess else options.inventoryAccess) or { check = function(): Protocol.Code? return "NOT_READY" end }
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
		if live then
			for command, planner in live.planners do
				assert(planners[command] == nil, "gameplay planner already registered")
				planners[command] = planner
			end
		end
		local nextRouter = CommandRouter.new(world, { planners = planners, durable = durable }, REPLAY_CAPACITY)
		if not world.transition(context, snapshot.status) then
			return false
		end
		preparation = nil
		bound, router, gameplay = world, nextRouter, live
		generation = if options.nextSessionGeneration then options.nextSessionGeneration() else generation + 1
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
			deferActivation = true, resolveRevivePosition = options.resolveRevivePosition,
			newNonce = newId, newDeathId = newId, newRunId = newId,
		})
		return true, nil
	end

	local function applyPlayerPlan(current: Session, world: World, plan: Player.Plan)
		if plan.kind == "DEATH" then
			Player.dispatchDeath(world, plan.death, newId(), current.beginDeath)
			bindWorld()
		elseif world.commit(world.context(), plan.batch) then
			publish(world, false)
		end
	end

	local function publishPayment()
		local world, record = bound, writer.read()
		if world and record and world.context().phase == "DEAD_PENDING"
			and record.meta.storageRevision ~= publishedDeathRevision then
			publish(world, false)
		end
	end

	return table.freeze({
		acquire = acquire,
		rightsStatus = writer.rightsStatus,
		world = function(): World? return if session then session.world() else nil end,
		activate = function(): boolean
			if session == nil or closing then return false end
			started = true
			bindWorld()
			return true
		end,
		watchdog = function()
			local current = session
			if current then
				current.pollAuthority()
				if bindWorld() then
					local world = current.world()
					local stepped = world.step()
					if stepped then
						expireDrops(world)
						local live = gameplay
						if live and world.context().phase == "ACTIVE" then
							local death, operation = live.step()
							if death then
								Player.dispatchDeath(world, death, operation or newId(), current.beginDeath)
								bindWorld()
							end
						end
						if options.survival and world.context().phase == "ACTIVE" then
							local plan = Player.planSurvival(world, world.context())
							if plan then applyPlayerPlan(current, world, plan) end
						end
					end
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
			publishPayment()
			return saved, failure
		end,
		requestSnapshot = requestSnapshot,
		publishSnapshot = function(): boolean
			local world = bound
			return world ~= nil and not closing and session ~= nil and session.world() == world
				and world.context().phase == "ACTIVE" and publish(world, false)
		end,
		handle = function(actor: number, raw: unknown): (Protocol.CommandResult, CommitDelivery?)
			local current = router
			local world = bound
			if closing or current == nil or world == nil or session == nil or world ~= session.world() then
				return { v = Protocol.VERSION, ok = false, code = "NOT_READY" }, nil
			end
			local live = gameplay
			if live and actor == userId and world.context().phase == "ACTIVE" then live.beforeCommand() end
			local reply, receipt = current.handle(actor, raw)
			local delivery = deliver(receipt)
			if bindWorld() and bound == world and reply.ok and actor == userId then
				publish(world, false)
			end
			return reply, delivery
		end,
		damage = function(cause: string, amount: number): Protocol.Code?
			local current, world = session, bound
			if closing or current == nil or world == nil or current.world() ~= world then return "NOT_READY" end
			local plan, denied = Player.planDamage(world, world.context(), {
				id = newId(), cause = cause, amount = amount, revision = world.revision(),
			})
			if plan then applyPlayerPlan(current, world, plan) end
			return denied
		end,
		suspendCharacter = function(): boolean
			local current, world = session, bound
			if closing or current == nil or world == nil or current.world() ~= world then return false end
			return world.suspendCharacter(world.context())
		end,
		speed = function(): number
			local live = gameplay
			if live then return live.speed() end
			return Data.rules.world.initialSpeedStudsPerSec
		end,
		trackPosition = function(position: SharedState.Position, facing: number?)
			local world = bound
			if world == nil or closing or session == nil or session.world() ~= world
				or world.context().phase ~= "ACTIVE" then return end
			local state = Player.read(world)
			if state == nil then return end
			local x, y, z = position[1], position[2], position[3]
			if not Value.finite(x) or not Value.finite(y) or not Value.finite(z) then return end
			local old = state.position
			local direction = if facing ~= nil and Value.finite(facing) then facing else state.facing
			if (old[1] - x)^2 + (old[2] - y)^2 + (old[3] - z)^2 < 0.25
				and math.abs(state.facing - direction) < 0.01 then return end
			local nextState = table.clone(state)
			nextState.position, nextState.facing = position, direction
			world.commit(world.context(), { expectedRevision = world.revision(), plans = {
				{ owner = "Player", writes = {
					{ scope = "player", key = "state", expected = world.read("player", "state"), nextValue = (nextState :: unknown) :: Value.Data },
				} },
			} })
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
			local decision = monetization.receive(receipt)
			if decision == "PurchaseGranted" then publishPayment() end
			return decision
		end,
		close = function(): (Schema.Record?, Failure?)
			closing = true
			preparation, failedMount, gameplay = nil, nil, nil
			local current = session
			if current then return current.close() end
			return writer.close()
		end,
	})
end

export type Controller = typeof(ServerSession.new(nil :: never))

return table.freeze(ServerSession)
