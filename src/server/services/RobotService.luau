--!strict

local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Ids = require("@game/ReplicatedStorage/Shared/types/Ids")
local State = require("@game/ReplicatedStorage/Shared/types/State")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")
local Data = require("../config/RuntimeData")
local WorldService = require("./WorldService")
local Power = require("./PowerService")
local Inventory = require("./InventoryService")
local ChangeSet = require("../state/ChangeSet")
local Coordinator = require("../state/Coordinator")
local NavigationGeometry = require("../simulation/NavigationGeometry")
local PathQueue = require("../simulation/PathQueue")
local SpatialIndex = require("../simulation/SpatialIndex")

local Robot = {}
local rules = Data.rules.robot
local sliceMs = Data.rules.power.tickCandidateMs
local MAX_INTEGER = 9007199254740991
local INDEX = "ids"
local BAG = "bag"
local NODE_INTERVAL_MS = 1000
local PATH_TIMEOUT_MS = 5000 -- Matches the frozen WorldService path expiry.
local ENDPOINT_TOLERANCE = 2
local WORK_REACH_STUDS = 4
local CLEARANCE_OFFSETS = { { 0, 1 }, { 0, -1 }, { 1, 0 }, { -1, 0 }, { 1, 1 }, { -1, 1 }, { 1, -1 }, { -1, -1 } }

type Point = SpatialIndex.Point
type Context = WorldService.WorldContext
type World = typeof(WorldService.new((nil :: unknown) :: WorldService.Options))
type Read = Coordinator.ReadPort
type Batch = ChangeSet.Batch
type Code = Protocol.Code
type Mode = "HARVEST" | "EXPLORE" | "DEFEND" | "FOLLOW"
type GoalKind = "NODE" | "STORAGE" | "ENEMY" | "FOLLOW" | "ANCHOR" | "BARRIER" | "CHARGE" | "DOCK" | "UNDOCK"
type Action = { read damage: number, read intervalMs: number }
type Definition = {
	read maxHP: number, read maxEnergyE: number, read moveStudsPerSec: number, read moveEPerMin: number,
	read cargoUnits: number?, read harvestDPS: number?,
	read explore: (Action & { read grade: number })?,
	read combat: (Action & { read rangeStuds: number, read maxTargets: number })?,
}
local definitions: { [string]: Definition } = {}
local producerOutputs: { [string]: { string } } = {}
local stackLimits: { [string]: number } = {}
for _, item in Data.content.definitions do
	if item.category == "ROBOT" then
		definitions[item.id] = (item.stats :: unknown) :: Definition
	end
	local output = if item.stats then ((item.stats :: unknown) :: { outputContentIds: { string }? }).outputContentIds else nil
	if output then producerOutputs[item.id] = output end
	if type(item.stackLimit) == "number" then
		stackLimits[item.id] = item.stackLimit
	end
end

type Route = {
	kind: GoalKind, target: string, destination: Point, waypoints: { PathQueue.Waypoint }, index: number,
}
type Charge = { stationId: string?, requested: boolean, arrivedAt: number?, dockedAt: number?, selectedAt: number? }
type Recall = { token: string, dueAt: number, nonce: string, phaseRevision: number }
export type Record = {
	id: string, definitionId: string, hp: number, position: Point?, anchor: Point?, mode: Mode,
	enabled: boolean, activity: State.RobotActivity, name: string?, producerType: string?, resourceId: string?, storageId: string?,
	unloading: boolean?, barrierId: Ids.RegionId?, barrierSlot: number?, nodeId: string?, enemyId: string?,
	route: Route?, charge: Charge?, recall: Recall?, lastDamageAt: number?, actionAt: number?,
	lastStepAt: number, repairRevision: number?, following: boolean?, catchingUp: boolean?,
}
type Reservation = { robotId: string, generation: number, progressAt: number }

export type Pickup = { itemId: string, quantity: number }
type DropItem = Pickup & { from: string }
export type Node = {
	read id: string, read generation: number, read point: Point, read contentId: string,
	read remainder: Pickup?,
}
export type Storage = { read containerId: string, read point: Point }
export type Enemy = { read id: string, read point: Point, read lastPlayerHitAt: number? }
export type Station = { read id: string, read waitPoint: Point, read dockPoint: Point, read powered: boolean }
export type Barrier = { read point: Point, read workPoints: { Point } }
-- Same signatures and plan ownership as ResourceService. Inventory changes travel in its batch.
export type ResourcePlans = {
	read planRobotHarvest: (Read, Context, string, string, number) -> (Batch?, Code?, Inventory.Outcome?),
	read planRobotTake: (Read, Context, string, string, number?, Pickup) -> (Batch?, Code?, Inventory.Outcome?),
	read planRobotDeliver: (Read, Context, string, string, Pickup) -> (Batch?, Code?, Inventory.Outcome?),
	read planDrop: (Read, Context, "DESTROYED", State.Position, { DropItem }) -> (Batch?, Code?, string?),
}

export type Ports = {
	read newId: () -> string,
	read player: (Read) -> Point?,
	read placeable: (Read, Point) -> boolean,
	-- Sweep the robot footprint and check ground and unlocked regions for every traversed segment.
	read traversable: (Read, Point, Point, boolean) -> boolean,
	-- Monotonic version of the host's navigation geometry, including changes outside Coordinator.
	read pathTerrainVersion: (Read) -> number,
	-- Submit to the same scoped queue that takeScopedPath reads, with the ground robot profile.
	read requestWalkPath: ((Context, string, Point, Point, WorldService.PathValidator) -> boolean)?,
	read visible: (Read, Point, Point) -> boolean,
	read nodes: (Read, string) -> { Node },
	read producers: ((Read, string, string) -> { Node })?,
	read resource: ResourcePlans,
	read storage: (Read, string) -> Storage?,
	read enemies: (Read) -> { Enemy },
	read hitEnemy: (Read, Context, string, number, string) -> (Batch?, Code?),
	read stations: (Read, string) -> { Station },
	read barrier: (Read, Ids.RegionId) -> Barrier?,
}

local function pointDistance(a: Point, b: Point): number
	local x, y, z = a.x - b.x, a.y - b.y, a.z - b.z
	return math.sqrt(x*x + y*y + z*z)
end

local function horizontal(a: Point, b: Point): number
	local x, z = a.x - b.x, a.z - b.z
	return math.sqrt(x*x + z*z)
end

local function validPoint(point: Point): boolean
	return Value.finite(point.x) and Value.finite(point.y) and Value.finite(point.z)
end

local function key(id: string): string return "robot:" .. id end
local function reserveKey(id: string): string return "node:" .. id end
local function cargoId(id: string): string return "cargo:" .. id end

function Robot.readRobot(read: Read, id: string): Record?
	return (read.read("robots", key(id)) :: unknown) :: Record?
end

function Robot.ids(read: Read): { string }
	local stored = read.read("robots", INDEX)
	return if stored then table.clone((stored :: unknown) :: { string }) else {}
end

local function reservation(read: Read, nodeId: string): Reservation?
	return (read.read("robots", reserveKey(nodeId)) :: unknown) :: Reservation?
end

local function write(read: Read, writes: { ChangeSet.Write }, recordKey: string, value: Value.Data?)
	local expected = read.read("robots", recordKey)
	if not Value.equal(expected, value) then
		local entry: ChangeSet.Write = { scope = "robots", key = recordKey, expected = expected, nextValue = value }
		table.insert(writes, entry)
	end
end

local function robotWrite(read: Read, writes: { ChangeSet.Write }, robot: Record)
	-- Only commits that write this robot invalidate its repair hold, even within the same active millisecond.
	robot.repairRevision = read.revision() + 1
	write(read, writes, key(robot.id), (robot :: unknown) :: Value.Data)
end

local function releaseNode(read: Read, writes: { ChangeSet.Write }, robot: Record)
	local nodeId = robot.nodeId
	if nodeId then
		local owned = reservation(read, nodeId)
		if owned and owned.robotId == robot.id then
			write(read, writes, reserveKey(nodeId), nil)
		end
		robot.nodeId = nil
	end
end

local function clearWork(read: Read, writes: { ChangeSet.Write }, robot: Record)
	releaseNode(read, writes, robot)
	robot.enemyId, robot.barrierSlot, robot.route, robot.actionAt = nil, nil, nil, nil
	robot.following, robot.catchingUp = nil, nil
end

local function batch(read: Read, writes: { ChangeSet.Write }, plan: ChangeSet.Plan?): Batch
	local plans: { ChangeSet.Plan } = {}
	if #writes > 0 then
		table.insert(plans, { owner = ("Robot" :: ChangeSet.Owner), writes = writes })
	end
	if plan and #plan.writes > 0 then table.insert(plans, plan) end
	return { expectedRevision = read.revision(), plans = plans }
end

local function compose(target: Batch, other: Batch): Code?
	if other.expectedRevision ~= target.expectedRevision then return "CONFLICT" end
	for _, plan in other.plans do table.insert(target.plans, plan) end
	if other.events then
		local events = target.events or {}
		for _, event in other.events do table.insert(events, event) end
		target.events = events
	end
	return nil
end

local function draftPlans(read: Read)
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

local function destroyInventory(read: Read, id: string, drop: Batch?, newId: () -> string): (Batch?, Code?)
	local draft = draftPlans(read)
	if drop and not draft.add(drop) then return nil, "CONFLICT" end
	local plan, err = Inventory.plan(draft.view, { { kind = "DESTROY_ROBOT", robotId = id } }, newId)
	if not plan then return nil, err end
	if not draft.add(plan) then return nil, "CONFLICT" end
	return draft.finish(), nil
end

local function ownsInventoryRobot(read: Read, robot: Record, location: State.RobotLocation): boolean
	local current, itemId = Inventory.readRobotLocation(read, robot.id)
	local item = if itemId then Inventory.readItem(read, itemId) else nil
	return current == location and item ~= nil and item.robotId == robot.id and item.contentId == robot.definitionId
end

-- Crafting adds this batch to the first Inventory GRANT using the same ID and definition.
function Robot.planCreate(read: Read, id: string, definitionId: string): (Batch?, Code?)
	local definition = definitions[definitionId]
	if definition == nil or not Value.isId(id) or #id > 110 then return nil, "INVALID_TARGET" end
	if Robot.readRobot(read, id) or Inventory.readRobotLocation(read, id) then return nil, "CONFLICT" end
	local energy, err = Power.planInitializeRobot(read, id, definitionId)
	if energy == nil then return nil, err end
	local robot: Record = {
		id = id, definitionId = definitionId, hp = definition.maxHP, lastStepAt = 0,
		mode = if definition.combat then "DEFEND" else "HARVEST", activity = "IDLE", enabled = false,
	}
	local ids = Robot.ids(read)
	table.insert(ids, id)
	table.sort(ids)
	local writes: { ChangeSet.Write } = {}
	robotWrite(read, writes, robot)
	write(read, writes, INDEX, (ids :: unknown) :: Value.Data)
	return batch(read, writes, energy), nil
end

-- Resource verifies the deadline and combines these plans with the Inventory draft.
function Robot.planExpirePortable(read: Read, dropId: string, expired: { string }): (Batch?, Code?)
	local ids, writes = Robot.ids(read), {} :: { ChangeSet.Write }
	for _, id in expired do
		local robot = Robot.readRobot(read, id)
		local index = table.find(ids, id)
		local _, itemId = Inventory.readRobotLocation(read, id)
		local item = if itemId then Inventory.readItem(read, itemId) else nil
		if not robot or not index or robot.hp <= 0 or robot.position or robot.enabled or robot.charge
			or not item or item.robotId ~= id or item.contentId ~= robot.definitionId
			or item.location.kind ~= "CONTAINER" or item.location.containerId ~= dropId then
			return nil, "CONFLICT"
		end
		table.remove(ids, index)
		write(read, writes, key(id), nil)
	end
	write(read, writes, INDEX, (ids :: unknown) :: Value.Data)
	local energy, err = Power.planRetireRobots(read, expired)
	if not energy then return nil, err end
	return batch(read, writes, energy), nil
end

local function firstCargo(read: Read, id: string): (Inventory.Item?, number, number)
	local cargo, cap, used = Inventory.readContainer(read, cargoId(id))
	if not cargo then return nil, 0, 0 end
	local first = math.huge
	local ref: string? = nil
	for slot, itemId in cargo.orderedSlotItemRefs do
		if slot < first then first, ref = slot, itemId end
	end
	return if ref then Inventory.readItem(read, ref) else nil, cap or 0, used or 0
end

local function storageRoom(read: Read, id: string, contentId: string): number
	local box, slots, used = Inventory.readContainer(read, id)
	if box == nil or box.kind ~= "STORAGE" or slots == nil or used == nil or used > slots
		or (box.autoFilter and not box.autoFilter[contentId]) then return 0 end
	local stack = stackLimits[contentId] or 0
	local room = (slots - used) * stack
	for _, itemId in box.orderedSlotItemRefs do
		local item = Inventory.readItem(read, itemId)
		if item and item.contentId == contentId then room += stack - item.quantity end
	end
	return room
end

type Goal = {
	from: Point, to: Point, target: string, generation: number?, dynamic: boolean?, chargingRoute: boolean?,
	valid: ((Read, Goal) -> boolean)?,
}
type Path = { list: { PathQueue.Waypoint }, distance: number }
type Request = { id: string, goal: Goal, submitted: boolean, done: boolean, path: Path? }
type Search = { context: Context, requests: { Request }, validate: (Read, Goal?) -> boolean, resolvedAt: number? }

local function samePoint(a: Point, b: Point): boolean
	return a.x == b.x and a.y == b.y and a.z == b.z
end

local function destinationMatches(goal: Goal, point: Point): boolean
	return if goal.dynamic then pointDistance(goal.to, point) <= ENDPOINT_TOLERANCE else samePoint(goal.to, point)
end

local function sameGoals(search: Search, goals: { Goal }): boolean
	if #search.requests ~= #goals then return false end
	for i, request in search.requests do
		local old, current = request.goal, goals[i]
		if old.target ~= current.target or old.generation ~= current.generation
			or not samePoint(old.from, current.from) or not destinationMatches(old, current.to) then
			return false
		end
	end
	return true
end

local function validatedPath(
	goal: Goal, result: PathQueue.Result, traversable: ((Point, Point, boolean) -> boolean)?
): Path?
	if result.status ~= "FOUND" or #result.waypoints == 0 then return nil end
	local endpoint = result.waypoints[#result.waypoints].point
	if not validPoint(endpoint) or pointDistance(endpoint, goal.to) > ENDPOINT_TOLERANCE then return nil end

	local last = goal.from
	local distance = 0
	local list: { PathQueue.Waypoint } = {}
	local function append(point: Point, jump: boolean)
		local segment = pointDistance(last, point)
		if segment > 0 then
			table.insert(list, { point = point, jump = jump })
			distance += segment
			last = point
		end
	end

	for i, waypoint in result.waypoints do
		local point = waypoint.point
		if not validPoint(point) or waypoint.jump then return nil end
		if traversable and not samePoint(last, point) and not traversable(last, point, waypoint.jump) then
			if waypoint.jump then return nil end
			-- Native navmesh corners can clip the robot's footprint. Keep the detour local and on the same height.
			local nextWaypoint = result.waypoints[i + 1]
			local nextPoint = if nextWaypoint then nextWaypoint.point else goal.to
			local nextJump = nextWaypoint ~= nil and nextWaypoint.jump
			local detour: Point? = nil
			local fallback: Point? = nil
			for clearance = 1, 2 do
				for _, offset in CLEARANCE_OFFSETS do
					local corner = { x = point.x + offset[1] * clearance, y = point.y, z = point.z + offset[2] * clearance }
					if traversable(last, corner, false) then
						if traversable(corner, nextPoint, nextJump) then detour = corner; break end
						fallback = fallback or corner
					end
				end
				if detour then break end
			end
			local adjusted = detour or fallback
			if not adjusted then return nil end
			point = adjusted
		end
		append(point, waypoint.jump)
	end
	if not samePoint(last, goal.to) then
		if traversable and not traversable(last, goal.to, false) then return nil end
		append(goal.to, false)
	end
	return { list = list, distance = distance }
end

local function activeError(world: World, context: Context): Code?
	local err = world.checkAuthority(context)
	if err then return err end
	if context.phase ~= "ACTIVE" then return "NOT_READY" end
	return if context.activeTimeMs == world.time().activeTimeMs then nil else "CONFLICT"
end

-- Building reads the per-robot revision here and combines the returned HP write with its inventory plan.
function Robot.newRepairPort(world: World)
	local function stopped(read: Read, id: string): Record?
		local robot = Robot.readRobot(read, id)
		if not robot or robot.id ~= id or robot ~= Robot.readRobot(world, id) then return nil end
		local definition, position = definitions[robot.definitionId], robot.position
		if not definition or not Value.integer(robot.hp, 1, definition.maxHP) or not position or not validPoint(position)
			or robot.enabled or robot.charge or robot.route or robot.recall
			or (robot.activity ~= "MANUAL_STOP" and robot.activity ~= "IDLE" and robot.activity ~= "DEPLETED")
			or not ownsInventoryRobot(read, robot, "DEPLOYED") then return nil end
		return robot
	end

	local function readStopped(read: Read, id: string): { definitionId: string, hp: number, position: State.Position, damageRevision: number }?
		local robot = stopped(read, id)
		if not robot then return nil end
		local point = assert(robot.position)
		return { definitionId = robot.definitionId, hp = robot.hp, position = { point.x, point.y, point.z },
			damageRevision = robot.repairRevision or 0 }
	end

	local function planRestore(read: Read, context: Context, id: string, expectedHP: number, maxHP: number): (ChangeSet.Plan?, Code?)
		local denied = activeError(world, context)
		if denied then return nil, denied end
		if read.revision() ~= world.revision() then return nil, "CONFLICT" end
		local robot = stopped(read, id)
		if not robot then return nil, "INVALID_TARGET" end
		if robot.hp ~= expectedHP then return nil, "CONFLICT" end
		if maxHP ~= definitions[robot.definitionId].maxHP or robot.hp >= maxHP then return nil, "INVALID_STATE" end
		local repaired = table.clone(robot)
		repaired.hp = maxHP
		local writes: { ChangeSet.Write } = {}
		robotWrite(read, writes, repaired)
		return { owner = "Robot", writes = writes }, nil
	end

	return { readStopped = readStopped, planRestore = planRestore }
end

function Robot.new(world: World, ports: Ports)
	local requestPath = ports.requestWalkPath or world.requestScopedPath
	local searches: { [string]: Search } = {}
	local function traversable(from: Point, to: Point, jump: boolean): boolean
		return ports.traversable(world, from, to, jump)
	end

	local function deployed(context: Context, id: string): (Record?, Code?)
		local err = activeError(world, context)
		if err then return nil, err end
		local saved = Robot.readRobot(world, id)
		if not saved or saved.hp <= 0 or not saved.position or not ownsInventoryRobot(world, saved, "DEPLOYED") then
			return nil, "INVALID_TARGET"
		end
		return table.clone(saved), nil
	end

	local function inReach(of: Point, reach: number): boolean
		local player = ports.player(world)
		return player ~= nil and pointDistance(player, of) <= reach and ports.visible(world, player, of)
	end

	local function cancelSearch(context: Context, channel: string, search: Search)
		for _, request in search.requests do
			if request.submitted and not request.done then world.invalidatePath(context, request.id) end
		end
		searches[channel] = nil
	end

	local function paths(context: Context, robotId: string, purpose: string, goals: { Goal }): { [number]: Path }?
		if #goals == 0 then return {} end
		local channel = purpose .. ":" .. robotId
		local current = searches[channel]
		if current then
			local retained = current
			if world.checkAuthority(retained.context) or not sameGoals(retained, goals)
				or not PathQueue.validate(function() return retained.validate(world) end)
				or (retained.resolvedAt and context.activeTimeMs - retained.resolvedAt >= sliceMs) then
				cancelSearch(context, channel, retained)
				current = nil
			end
		end
		if current == nil then
			local saved = world.read("robots", key(robotId))
			local cargo, _, used = firstCargo(world, robotId)
			local location, itemId = Inventory.readRobotLocation(world, robotId)
			local geometry = NavigationGeometry.capture(world, ports.pathTerrainVersion, world.navigationVersion())
			if not Value.integer(geometry.terrain, 0, MAX_INTEGER) then return nil end
			local requests: { Request } = {}
			for _, goal in goals do
				local captured = table.clone(goal)
				captured.from, captured.to = table.freeze(table.clone(goal.from)), table.freeze(table.clone(goal.to))
				local same = samePoint(captured.from, captured.to)
				local request: Request = { id = ports.newId(), goal = captured, done = same, submitted = false,
					path = if same then { list = {}, distance = 0 } else nil }
				table.insert(requests, request)
			end
			local function validate(read: Read, goal: Goal?): boolean
				if read.read("robots", key(robotId)) ~= saved
					or not NavigationGeometry.matches(read, ports.pathTerrainVersion, world.navigationVersion(), geometry) then
					return false
				end
				local currentLocation, currentItemId = Inventory.readRobotLocation(read, robotId)
				local currentCargo, _, currentUsed = firstCargo(read, robotId)
				if currentLocation ~= location or currentItemId ~= itemId or currentCargo ~= cargo or currentUsed ~= used then
					return false
				end
				if goal then
					local valid = goal.valid
					return if valid then valid(read, goal) else true
				end
				for _, request in requests do
					local valid = request.goal.valid
					if valid and not valid(read, request.goal) then return false end
				end
				return true
			end
			local created: Search = { context = context, requests = requests, validate = validate }
			current = created
			searches[channel] = created
		end
		local search = assert(current)
		local saved = Robot.readRobot(world, robotId)
		local resumingAtBay = saved ~= nil and saved.route ~= nil and saved.route.kind == "UNDOCK"
		local timedOut = context.activeTimeMs - search.context.activeTimeMs >= PATH_TIMEOUT_MS
		local ready: { [number]: Path } = {}
		local pending = false
		for i, request in search.requests do
			if not request.done and not request.submitted and not timedOut then
				local goal = request.goal
				request.submitted = requestPath(context, request.id, goal.from, goal.to, function(read)
					return search.validate(read, goal)
				end)
			end
			if request.submitted and not request.done then
				local result, waiting = world.takeScopedPath(context, request.id)
				if result then
					local checkCollision = purpose == "charge" or purpose == "additionalPickup" or request.goal.chargingRoute or resumingAtBay
					request.path = validatedPath(request.goal, result,
						if checkCollision then traversable else nil)
					request.done = true
				elseif not waiting and not timedOut then
					cancelSearch(context, channel, search)
					return nil
				end
			end
			if timedOut and not request.done then
				if request.submitted then world.invalidatePath(context, request.id) end
				request.done = true
			end
			pending = pending or not request.done
			ready[i] = request.path
		end
		if pending then return nil end
		search.resolvedAt = search.resolvedAt or context.activeTimeMs
		return ready
	end

	local function storageCurrent(read: Read, id: string, contentId: string, point: Point): boolean
		local box = ports.storage(read, id)
		return box ~= nil and box.containerId == id and samePoint(box.point, point) and storageRoom(read, id, contentId) > 0
	end

	local function sources(read: Read, contentId: string, producerType: string?): { Node }
		if producerType then return if ports.producers then ports.producers(read, producerType, contentId) else {} end
		return ports.nodes(read, contentId)
	end

	local function nodeCurrent(read: Read, expected: Node, point: Point, producerType: string?): boolean
		for _, node in sources(read, expected.contentId, producerType) do
			if node.id == expected.id then
				local before, now = expected.remainder, node.remainder
				if before or now then
					if not before or not now or before.itemId ~= now.itemId or before.quantity ~= now.quantity then return false end
				end
				return node.contentId == expected.contentId and node.generation == expected.generation
					and samePoint(node.point, point)
			end
		end
		return false
	end

	local function findStation(read: Read, robotId: string, stationId: string): Station?
		for _, candidate in ports.stations(read, robotId) do
			if candidate.id == stationId then return candidate end
		end
		return nil
	end

	local function save(context: Context, robot: Record, writes: { ChangeSet.Write }, energy: ChangeSet.Plan?): Batch?
		if #writes == 0 and energy == nil
			and Value.equal(world.read("robots", key(robot.id)), (robot :: unknown) :: Value.Data) then
			return nil
		end
		robot.lastStepAt = context.activeTimeMs
		robotWrite(world, writes, robot)
		return batch(world, writes, energy)
	end

	local function stand(
		context: Context, robot: Record, writes: { ChangeSet.Write }, activity: State.RobotActivity, energy: ChangeSet.Plan?
	): Batch?
		local route = robot.route
		robot.activity, robot.actionAt, robot.route = activity, nil, nil
		if route and route.kind == "UNDOCK" and (activity == "NO_PATH" or activity == "DEPLETED") then
			-- Keep the exit destination in the saved record and discard the failed waypoints.
			robot.route = { kind = route.kind, target = route.target, destination = route.destination, index = 1, waypoints = {} }
		end
		releaseNode(world, writes, robot)
		robot.barrierSlot = nil
		if activity == "DEPLETED" then
			robot.charge = nil
		elseif activity == "NO_PATH" and robot.charge then
			-- Release a blocked approach or dock claim on the next power settlement.
			local charge = table.clone(robot.charge)
			charge.arrivedAt, charge.dockedAt = nil, nil
			robot.charge = charge
		end
		return save(context, robot, writes, energy)
	end

	local function installRoute(robot: Record, kind: GoalKind, id: string, to: Point, path: Path)
		robot.route = { kind = kind, target = id, destination = to, index = 1, waypoints = path.list }
		robot.actionAt = nil
	end

	local function move(
		context: Context, robot: Record, writes: { ChangeSet.Write }, kind: GoalKind, id: string,
		to: Point, speed: number, arrivedWithin: number, valid: ((Read, Goal) -> boolean)?, generation: number?
	): (Batch?, Code?)
		local from = assert(robot.position)
		local route = robot.route
		local dynamic = kind == "FOLLOW" or kind == "ENEMY"
		if route == nil or route.kind ~= kind or route.target ~= id or route.index > #route.waypoints
			or (if dynamic then pointDistance(route.destination, to) > rules.followStopStuds else not samePoint(route.destination, to)) then
			local found = paths(context, robot.id, "move", {
				{ from = from, to = to, target = kind .. ":" .. id, generation = generation, dynamic = dynamic, valid = valid,
					chargingRoute = kind == "CHARGE" or kind == "DOCK" or kind == "UNDOCK" },
			})
			if found == nil then return nil, nil end
			local path = found[1]
			if path == nil or ((kind == "STORAGE" or kind == "NODE") and path.distance > rules.workMaxOneWayPathStuds) then
				return stand(context, robot, writes, "NO_PATH"), nil
			end
			installRoute(robot, kind, id, to, path)
			robot.activity = if robot.charge then "RETURN_CHARGE" else "MOVING"
			return save(context, robot, writes, nil), nil
		end

		local spec = definitions[robot.definitionId]
		local energy = Power.readRobotEnergy(world, robot.id, robot.definitionId)
		local availableMs = math.min(sliceMs, context.activeTimeMs - robot.lastStepAt, math.floor(energy / spec.moveEPerMin))
		if availableMs <= 0 then
			if energy < spec.moveEPerMin then return stand(context, robot, writes, "DEPLETED"), nil end
			return nil, nil
		end
		local budget = speed * availableMs / 1000
		local travelled = 0
		local nextRoute = table.clone(route)
		local nextPoint = from
		local combatAnchor = if kind ~= "ENEMY" then nil
			elseif robot.mode == "FOLLOW" then ports.player(world) else robot.anchor
		while nextRoute.index <= #route.waypoints and travelled < budget do
			local waypoint = route.waypoints[nextRoute.index]
			local distance = pointDistance(nextPoint, waypoint.point)
			local travel = math.min(distance, budget - travelled)
			if kind == "FOLLOW" then
				travel = math.min(travel, math.max(0, pointDistance(nextPoint, to) - arrivedWithin))
			end
			if distance <= 0 then
				nextRoute.index += 1
			elseif travel <= 0 then
				break
			else
				local fraction = travel / distance
				local point = if fraction == 1 then waypoint.point else {
					x = nextPoint.x + (waypoint.point.x - nextPoint.x) * fraction,
					y = nextPoint.y + (waypoint.point.y - nextPoint.y) * fraction,
					z = nextPoint.z + (waypoint.point.z - nextPoint.z) * fraction,
				}
				if (combatAnchor and pointDistance(combatAnchor, point) > rules.activityRangeStuds)
					or not ports.traversable(world, nextPoint, point, waypoint.jump) then
					return stand(context, robot, writes, "NO_PATH"), nil
				end
				travelled += travel
				nextPoint = point
				if fraction == 1 then nextRoute.index += 1 end
			end
		end
		if travelled <= 0 then return stand(context, robot, writes, "NO_PATH"), nil end
		local usedMs = math.max(1, math.min(availableMs, math.ceil(travelled * 1000 / speed - 1e-9)))
		local plan, err = Power.planConsumeRobot(world, robot.id, robot.definitionId, usedMs, 0)
		if plan == nil then return nil, err end
		robot.position, robot.route = nextPoint, nextRoute
		robot.activity = if robot.charge then "RETURN_CHARGE" else "MOVING"
		if kind == "DOCK" and samePoint(nextPoint, to) and Power.readDock(world, id) == robot.id and robot.charge then
			local arrived = table.clone(robot.charge)
			arrived.dockedAt = context.activeTimeMs
			robot.charge, robot.route, robot.activity = arrived, nil, "CHARGING"
		elseif energy - usedMs * spec.moveEPerMin < spec.moveEPerMin then
			return stand(context, robot, writes, "DEPLETED", plan), nil
		end
		local nodeId = robot.nodeId
		local held = if nodeId then reservation(world, nodeId) else nil
		if nodeId and held and held.robotId == robot.id then
			local renewed = { robotId = held.robotId, generation = held.generation, progressAt = context.activeTimeMs }
			write(world, writes, reserveKey(nodeId), (renewed :: unknown) :: Value.Data)
		end
		return save(context, robot, writes, plan), nil
	end

	local function charging(
		context: Context, robot: Record, writes: { ChangeSet.Write }, automatic: boolean
	): (boolean, Batch?, Code?)
		local point = assert(robot.position)
		local definition = definitions[robot.definitionId]
		local energy = Power.readRobotEnergy(world, robot.id, robot.definitionId)
		local existing = robot.charge
		if existing == nil and not automatic then return false, nil, nil end
		if existing == nil and energy == definition.maxEnergyE * Power.unitsPerE then return false, nil, nil end
		local stations = table.clone(ports.stations(world, robot.id))
		table.sort(stations, function(a: Station, b: Station) return a.id < b.id end)
		local station: Station? = nil
		if existing and existing.stationId then
			for _, candidate in stations do
				if candidate.id == existing.stationId then
					station = candidate
					break
				end
			end
		end
		if energy < definition.moveEPerMin then
			if station and existing and existing.dockedAt and samePoint(point, station.dockPoint) then
				return true, nil, nil
			end
			return true, stand(context, robot, writes, "DEPLETED"), nil
		end
		local switch = false
		if station and existing then
			local selectedAt = existing.selectedAt or 0
			if not station.powered and context.activeTimeMs - selectedAt >= rules.chargeSwitchCooldownCandidateMs then
				for _, candidate in stations do
					if candidate.powered then switch = true; break end
				end
			end
			if not switch then
				if existing.dockedAt and samePoint(point, station.dockPoint) then return true, nil, nil end
				if existing.dockedAt == nil and robot.activity ~= "NO_PATH" and robot.activity ~= "DEPLETED" then
					local reserved = Power.readDock(world, station.id) == robot.id
					local docking = existing.arrivedAt ~= nil and reserved
					local destination = if docking then station.dockPoint else station.waitPoint
					if samePoint(point, destination) then
						if existing.arrivedAt ~= nil and not docking then return true, nil, nil end
						local arrived = table.clone(existing)
						arrived.arrivedAt = arrived.arrivedAt or context.activeTimeMs
						arrived.dockedAt = if docking then context.activeTimeMs else nil
						robot.charge, robot.route = arrived, nil
						robot.activity = if arrived.dockedAt then "CHARGING" else "QUEUE_CHARGE"
						return true, save(context, robot, writes, nil), nil
					end
					local stationId = station.id
					local motion, err = move(context, robot, writes, if docking then "DOCK" else "CHARGE",
						stationId, destination, definition.moveStudsPerSec, 0, function(read, goal)
							local current = findStation(read, robot.id, stationId)
							return current ~= nil and samePoint(goal.to, if docking then current.dockPoint else current.waitPoint)
								and (not docking or Power.readDock(read, stationId) == robot.id)
						end)
					return true, motion, err
				end
			end
		end

		local threshold = definition.maxEnergyE * Power.unitsPerE * rules.returnEnergyRatio
		local goals: { Goal } = {}
		for _, candidate in stations do
			-- Keep waiting and docking as physical travel, including the energy between their points.
			local stationId = candidate.id
			table.insert(goals, { from = point, to = candidate.waitPoint, target = stationId, valid = function(read, goal)
				local current = findStation(read, robot.id, stationId)
				return current ~= nil and samePoint(current.waitPoint, goal.to)
			end })
			table.insert(goals, { from = candidate.waitPoint, to = candidate.dockPoint, target = stationId, valid = function(read, goal)
				local current = findStation(read, robot.id, stationId)
				return current ~= nil and samePoint(current.waitPoint, goal.from) and samePoint(current.dockPoint, goal.to)
			end })
		end
		local ready = paths(context, robot.id, "charge", goals)
		if ready == nil then return true, nil, nil end
		local chosen: Station? = nil
		local chosenPath: Path? = nil
		local cost, length = math.huge, math.huge
		local hasRoute = false
		for i, candidate in stations do
			local travel, docking = ready[2*i - 1], ready[2*i]
			if travel and docking and (not switch or candidate.powered) then
				hasRoute = true
				local distance = travel.distance + docking.distance
				local needed = (math.ceil(travel.distance * 1000 / definition.moveStudsPerSec)
					+ math.ceil(docking.distance * 1000 / definition.moveStudsPerSec)) * definition.moveEPerMin
				if needed <= energy and (chosen == nil or (candidate.powered and not chosen.powered)
					or (candidate.powered == chosen.powered and distance < length)) then
					chosen, chosenPath, cost, length = candidate, travel, needed, distance
				end
			end
		end
		if existing == nil and energy > math.max(threshold, if chosen then cost + rules.returnSafetyE * Power.unitsPerE else 0) then
			return false, nil, nil
		end

		if switch and chosen == nil and existing then
			local retry = table.clone(existing)
			retry.selectedAt = context.activeTimeMs
			robot.charge = retry
			return true, save(context, robot, writes, nil), nil
		end
		clearWork(world, writes, robot)
		if chosen == nil or chosenPath == nil then
			robot.charge = if existing and existing.requested then { requested = true } else nil
			return true, stand(context, robot, writes, if hasRoute then "LOW_ENERGY" else "NO_PATH"), nil
		end
		local arrived = samePoint(point, chosen.waitPoint)
		robot.charge = { stationId = chosen.id, requested = existing ~= nil and existing.requested,
			arrivedAt = if arrived then context.activeTimeMs else nil, selectedAt = context.activeTimeMs }
		robot.activity = if arrived then "QUEUE_CHARGE" else "RETURN_CHARGE"
		if not arrived then installRoute(robot, "CHARGE", chosen.id, chosen.waitPoint, assert(chosenPath)) end
		return true, save(context, robot, writes, nil), nil
	end

	local function harvest(
		context: Context, robot: Record, writes: { ChangeSet.Write }
	): (Batch?, Code?)
		local point = assert(robot.position)
		local resourceId, storageId = robot.resourceId, robot.storageId
		local cargo, capacity, used = firstCargo(world, robot.id)
		if not cargo then
			robot.unloading = nil
		elseif robot.activity == "WAIT_STORAGE" or robot.activity == "DELIVERING" or (robot.route and robot.route.kind == "STORAGE") then
			-- Existing saves can already be on a delivery trip.
			robot.unloading = true
		end
		local box = if storageId then ports.storage(world, storageId) else nil
		if box == nil or resourceId == nil or box.containerId ~= storageId then
			if cargo then robot.unloading = true end
			return stand(context, robot, writes, "WAIT_STORAGE"), nil
		end
		local boxId = box.containerId
		local toStore = if cargo then cargo.contentId else resourceId
		local room = storageRoom(world, boxId, toStore)
		if room == 0 then
			if cargo then robot.unloading = true end
			return stand(context, robot, writes, "WAIT_STORAGE"), nil
		end

		local chargingHandled, chargeBatch, chargeErr = charging(context, robot, writes, true)
		if chargingHandled then return chargeBatch, chargeErr end
		local spec = definitions[robot.definitionId]
		local function deliver(item: Inventory.Item): (Batch?, Code?)
			local returning = robot.unloading
			robot.unloading, robot.actionAt = true, nil
			releaseNode(world, writes, robot)
			if pointDistance(point, box.point) > WORK_REACH_STUDS or not ports.visible(world, point, box.point) then
				-- Persist a partial load's destination before submitting an asynchronous path.
				if not returning then return save(context, robot, writes, nil), nil end
				return move(context, robot, writes, "STORAGE", boxId, box.point, spec.moveStudsPerSec, 0, function(read, goal)
					return storageCurrent(read, boxId, item.contentId, goal.to)
				end)
			end
			local pickup: Pickup = { itemId = item.itemId, quantity = math.min(room, item.quantity) }
			local delivery, err, moved = ports.resource.planRobotDeliver(world, context, robot.id, boxId, pickup)
			if delivery == nil then
				if err == "INVENTORY_FULL" or err == "INVALID_TARGET" or err == "BLOCKED" then
					return stand(context, robot, writes, "WAIT_STORAGE"), nil
				end
				return nil, err
			end
			if moved and moved.acceptedQuantity == used then robot.unloading = nil end
			robot.activity, robot.actionAt, robot.route = "DELIVERING", nil, nil
			local planned = save(context, robot, writes, nil) or batch(world, writes, nil)
			local mismatch = compose(planned, delivery)
			return if mismatch then nil else planned, mismatch
		end
		if cargo and (robot.unloading or used >= capacity or cargo.contentId ~= resourceId) then
			return deliver(cargo)
		end

		local available: { Node } = {}
		local selected: Node? = nil
		local producerType = robot.producerType
		for _, node in sources(world, resourceId, producerType) do
			local held = reservation(world, node.id)
			local heldNow = held ~= nil and held.generation == node.generation
				and context.activeTimeMs - held.progressAt < rules.harvestReservationIdleExpiryMs
			if node.contentId == resourceId and Value.integer(node.generation, 1, MAX_INTEGER)
				and horizontal(box.point, node.point) <= rules.workRadiusStuds
				and (not heldNow or (held and held.robotId == robot.id)) then
				table.insert(available, node)
				if (producerType or heldNow) and robot.nodeId == node.id then selected = node end
			end
		end

		if selected == nil then
			if #available == 0 then
				if cargo then return deliver(cargo) end
				return stand(context, robot, writes, "WAIT_RESOURCE"), nil
			end
			table.sort(available, function(a: Node, b: Node) return a.id < b.id end)
			local goals: { Goal } = {}
			for _, node in available do
				local nodeId, generation = node.id, node.generation
				local held = reservation(world, nodeId)
				table.insert(goals, { from = point, to = node.point, target = nodeId, generation = generation,
					valid = function(read, goal)
						return reservation(read, nodeId) == held and nodeCurrent(read, node, goal.to, producerType)
					end })
				table.insert(goals, { from = node.point, to = box.point, target = boxId, generation = generation,
					valid = function(read, goal)
						return reservation(read, nodeId) == held and nodeCurrent(read, node, goal.from, producerType)
							and storageCurrent(read, boxId, resourceId, goal.to)
					end })
			end
			local found = paths(context, robot.id, if cargo then "additionalPickup" else "nodes", goals)
			if found == nil then return nil, nil end
			local selectedPath: Path? = nil
			for i, node in available do
				local travel, delivery = found[2*i - 1], found[2*i]
				if travel and delivery and travel.distance <= rules.workMaxOneWayPathStuds and delivery.distance <= rules.workMaxOneWayPathStuds
					and (selectedPath == nil or travel.distance < selectedPath.distance) then
					selected, selectedPath = node, travel
				end
			end
			if selected == nil or selectedPath == nil then
				if cargo then return deliver(cargo) end
				return stand(context, robot, writes, "NO_PATH"), nil
			end
			if robot.nodeId ~= selected.id then releaseNode(world, writes, robot) end
			if not producerType then
				local held: Reservation = { robotId = robot.id, generation = selected.generation, progressAt = context.activeTimeMs }
				write(world, writes, reserveKey(selected.id), (held :: unknown) :: Value.Data)
			end
			robot.nodeId = selected.id
			installRoute(robot, "NODE", selected.id, selected.point, assert(selectedPath))
			robot.activity = "MOVING"
			return save(context, robot, writes, nil), nil
		end

		if pointDistance(point, selected.point) > WORK_REACH_STUDS or not ports.visible(world, point, selected.point) then
			local target = selected
			local nodeId, generation = target.id, target.generation
			local held = reservation(world, nodeId)
			local boxPoint = table.freeze(table.clone(box.point))
			return move(context, robot, writes, "NODE", nodeId, selected.point, spec.moveStudsPerSec, 0, function(read, goal)
				return reservation(read, nodeId) == held and nodeCurrent(read, target, goal.to, producerType)
					and storageCurrent(read, boxId, toStore, boxPoint)
			end, generation)
		end
		if robot.actionAt == nil then
			robot.actionAt, robot.activity, robot.route = context.activeTimeMs + NODE_INTERVAL_MS, "WORKING", nil
			return save(context, robot, writes, nil), nil
		elseif context.activeTimeMs < robot.actionAt then
			return nil, nil
		end
		local energy, energyErr = Power.planConsumeRobot(world, robot.id, robot.definitionId, 0, NODE_INTERVAL_MS)
		if energy == nil then return stand(context, robot, writes, "DEPLETED"), energyErr end
		local resource, err, outcome
		if selected.remainder then
			resource, err, outcome = ports.resource.planRobotTake(world, context, robot.id, selected.id,
				if producerType then nil else selected.generation, selected.remainder)
		elseif producerType then
			return stand(context, robot, writes, "WAIT_RESOURCE"), nil
		else
			resource, err, outcome = ports.resource.planRobotHarvest(world, context, robot.id, selected.id, selected.generation)
		end
		if err == "COOLDOWN" then return nil, nil end
		if resource == nil or err then
			local activity = if err == "INVENTORY_FULL" then "DELIVERING" else "WAIT_RESOURCE"
			return stand(context, robot, writes, activity), nil
		end
		if outcome then
			releaseNode(world, writes, robot)
			robot.actionAt = nil
		else
			local renewed: Reservation = { robotId = robot.id, generation = selected.generation, progressAt = context.activeTimeMs }
			write(world, writes, reserveKey(selected.id), (renewed :: unknown) :: Value.Data)
			robot.actionAt = context.activeTimeMs + NODE_INTERVAL_MS
		end
		local result = assert(save(context, robot, writes, energy))
		local mismatch = compose(result, resource)
		return if mismatch then nil else result, mismatch
	end

	local function planAttack(context: Context, robot: Record, primary: Enemy, nearby: { Enemy }, anchor: Point): (Batch?, Code?)
		local attack = assert(definitions[robot.definitionId].combat)
		if attack.maxTargets == 1 then
			return ports.hitEnemy(world, context, primary.id, attack.damage, robot.id)
		end
		local origin = assert(robot.position)
		local others: { Enemy } = {}
		local seen = { [primary.id] = true }
		for _, enemy in nearby do
			if not seen[enemy.id] and pointDistance(origin, enemy.point) <= attack.rangeStuds
				and pointDistance(anchor, enemy.point) <= rules.activityRangeStuds and ports.visible(world, origin, enemy.point) then
				seen[enemy.id] = true
				table.insert(others, enemy)
			end
		end
		table.sort(others, function(a: Enemy, b: Enemy)
			local da, db = pointDistance(origin, a.point), pointDistance(origin, b.point)
			return da < db or (da == db and a.id < b.id)
		end)
		local draft = draftPlans(world)
		local first, failure = ports.hitEnemy(draft.view, context, primary.id, attack.damage, robot.id)
		if not first then return nil, failure end
		if not draft.add(first) then return nil, "CONFLICT" end
		local count = 1
		for _, enemy in others do
			if count >= attack.maxTargets then break end
			local hit, err = ports.hitEnemy(draft.view, context, enemy.id, attack.damage, robot.id)
			if hit then
				if not draft.add(hit) then return nil, "CONFLICT" end
				count += 1
			elseif err ~= "INVALID_TARGET" and err ~= "REGION_LOCKED" and err ~= "BLOCKED" then
				return nil, err
			end
		end
		return draft.finish(), nil
	end

	local function combat(context: Context, robot: Record, writes: { ChangeSet.Write }): (Batch?, Code?)
		local point = assert(robot.position)
		local spec = definitions[robot.definitionId]
		local attack = assert(spec.combat)
		local player = ports.player(world)
		local anchor = if robot.mode == "FOLLOW" then player else robot.anchor
		if anchor == nil then return stand(context, robot, writes, "IDLE"), nil end
		local chosen: Enemy? = nil
		local selectedPriority, distance = math.huge, math.huge
		local nearby = ports.enemies(world)
		for _, enemy in nearby do
			local gap = pointDistance(point, enemy.point)
			local already = enemy.id == robot.enemyId
			local failedPath = already and robot.activity == "NO_PATH"
			if not failedPath and pointDistance(anchor, enemy.point) <= rules.activityRangeStuds
				and (already or gap <= rules.detectRangeStuds) then
				local last = enemy.lastPlayerHitAt
				local priority = if robot.mode == "FOLLOW" and last and context.activeTimeMs - last <= rules.playerTargetPriorityMs
					and last <= context.activeTimeMs then 0 elseif already then 1 else 2
				local compare = if priority == 0 then pointDistance(anchor, enemy.point) else gap
				if chosen == nil or priority < selectedPriority or (priority == selectedPriority
					and (compare < distance or (compare == distance and enemy.id < chosen.id))) then
					chosen, distance, selectedPriority = enemy, compare, priority
				end
			end
		end
		if chosen then
			if robot.enemyId ~= chosen.id then robot.actionAt = nil end
			robot.enemyId = chosen.id
			robot.following, robot.catchingUp = nil, nil
			if pointDistance(point, chosen.point) > attack.rangeStuds or not ports.visible(world, point, chosen.point) then
				local targetId = chosen.id
				return move(context, robot, writes, "ENEMY", targetId, chosen.point, spec.moveStudsPerSec, 0, function(read, goal)
					local currentAnchor = if robot.mode == "FOLLOW" then ports.player(read) else robot.anchor
					if currentAnchor == nil then return false end
					for _, enemy in ports.enemies(read) do
						if enemy.id == targetId then
							return destinationMatches(goal, enemy.point)
								and pointDistance(currentAnchor, enemy.point) <= rules.activityRangeStuds
						end
					end
					return false
				end)
			end
			if robot.actionAt == nil then
				robot.actionAt, robot.activity, robot.route = context.activeTimeMs + attack.intervalMs, "WORKING", nil
				return save(context, robot, writes, nil), nil
			elseif context.activeTimeMs < robot.actionAt then
				return nil, nil
			end
			local energy, energyErr = Power.planConsumeRobot(world, robot.id, robot.definitionId, 0, attack.intervalMs)
			if energy == nil then return stand(context, robot, writes, "DEPLETED"), energyErr end
			local damage, err = planAttack(context, robot, chosen, nearby, anchor)
			if damage == nil then return stand(context, robot, writes, "IDLE"), err end
			robot.actionAt = context.activeTimeMs + attack.intervalMs
			local result = assert(save(context, robot, writes, energy))
			local mismatch = compose(result, damage)
			return if mismatch then nil else result, mismatch
		end

		robot.enemyId = nil
		local gap = pointDistance(point, anchor)
		if robot.mode == "FOLLOW" then
			if gap <= rules.followStopStuds or (not robot.following and gap <= rules.followResumeStuds) then
				robot.following, robot.catchingUp = nil, nil
				return stand(context, robot, writes, "IDLE"), nil
			end
			robot.following = true
			robot.catchingUp = gap > rules.catchupStartStuds or (robot.catchingUp and gap > rules.followResumeStuds)
			local speed = if robot.catchingUp then rules.catchupSpeedStudsPerSec else spec.moveStudsPerSec
			return move(context, robot, writes, "FOLLOW", "player", anchor, speed, rules.followStopStuds, function(read, goal)
				local target = ports.player(read)
				return target ~= nil and destinationMatches(goal, target) and pointDistance(goal.from, target) > rules.followStopStuds
			end)
		elseif gap > rules.followStopStuds then
			return move(context, robot, writes, "ANCHOR", robot.id, anchor, spec.moveStudsPerSec, 0, nil)
		end
		return stand(context, robot, writes, "IDLE"), nil
	end

	local function explore(context: Context, robot: Record, writes: { ChangeSet.Write }): (Batch?, Code?)
		local spec = definitions[robot.definitionId]
		local exploreStats, regionId = spec.explore, robot.barrierId
		if exploreStats == nil or regionId == nil then return nil, "INVALID_TARGET" end
		local barrier = ports.barrier(world, regionId)
		local region = world.region(regionId)
		if barrier == nil or region.status == "OPEN" or region.hp == nil then
			robot.enabled = false
			return stand(context, robot, writes, "IDLE"), nil
		end
		local occupied: { [number]: boolean } = {}
		for _, id in Robot.ids(world) do
			local other = Robot.readRobot(world, id)
			if other and other.id ~= robot.id and other.barrierId == regionId and other.barrierSlot and other.enabled then
				occupied[other.barrierSlot] = true
			end
		end
		local slot = robot.barrierSlot
		if slot == nil or occupied[slot] then
			slot = nil
			for i = 1, math.min(#barrier.workPoints, Data.rules.expansion.robotsPerBarrier) do
				if not occupied[i] then slot = i; break end
			end
		end
		if slot == nil then return stand(context, robot, writes, "WAIT_RESOURCE"), nil end
		local target = barrier.workPoints[slot]
		if target == nil then return stand(context, robot, writes, "WAIT_RESOURCE"), nil end
		robot.barrierSlot = slot
		local point = assert(robot.position)
		if not samePoint(point, target) then
			local slotIndex = slot
			return move(context, robot, writes, "BARRIER", regionId, target, spec.moveStudsPerSec, 0, function(read, goal)
				local current = ports.barrier(read, regionId)
				local workPoint = if current then current.workPoints[slotIndex] else nil
				if workPoint == nil or not samePoint(workPoint, goal.to) then return false end
				for _, id in Robot.ids(read) do
					local other = Robot.readRobot(read, id)
					if other and id ~= robot.id and other.enabled and other.barrierId == regionId and other.barrierSlot == slotIndex then
						return false
					end
				end
				return true
			end)
		end
		if not ports.visible(world, point, barrier.point) then return stand(context, robot, writes, "NO_PATH"), nil end
		if robot.actionAt == nil then
			robot.actionAt, robot.activity, robot.route = context.activeTimeMs + exploreStats.intervalMs, "WORKING", nil
			return save(context, robot, writes, nil), nil
		elseif context.activeTimeMs < robot.actionAt then
			return nil, nil
		end
		local power, powerErr = Power.planConsumeRobot(world, robot.id, robot.definitionId, 0, exploreStats.intervalMs)
		if power == nil then return stand(context, robot, writes, "DEPLETED"), powerErr end
		local hit, err = world.planBarrierHit(context, regionId, exploreStats.damage, exploreStats.grade)
		if hit == nil then return nil, err end
		robot.actionAt = context.activeTimeMs + exploreStats.intervalMs
		local result = assert(save(context, robot, writes, power))
		local mismatch = compose(result, hit)
		return if mismatch then nil else result, mismatch
	end

	local function stepRecall(
		context: Context, robot: Record, writes: { ChangeSet.Write }, recall: Recall
	): (Batch?, Code?)
		local _, _, used = firstCargo(world, robot.id)
		if recall.nonce ~= context.sessionNonce or recall.phaseRevision ~= context.phaseRevision
			or not inReach(assert(robot.position), rules.recallRangeStuds) or used > 0 then
			robot.recall = nil
			return save(context, robot, writes, nil), nil
		end
		if context.activeTimeMs < recall.dueAt then return nil, nil end
		local operation: Inventory.Operation = { kind = ("RECALL" :: "RECALL"), robotId = robot.id }
		local inventory, err = Inventory.plan(world, { operation }, ports.newId)
		robot.recall = nil
		if inventory == nil then return save(context, robot, writes, nil), err end
		robot.position, robot.anchor, robot.route = nil, nil, nil
		local result = assert(save(context, robot, writes, nil))
		local mismatch = compose(result, inventory)
		return if mismatch then nil else result, mismatch
	end

	local function planStep(context: Context, id: string): (Batch?, Code?)
		local robot, err = deployed(context, id)
		if robot == nil then return nil, err end
		if context.activeTimeMs <= robot.lastStepAt then return nil, nil end
		local writes: { ChangeSet.Write } = {}
		if robot.recall then return stepRecall(context, robot, writes, robot.recall) end
		local savedRoute = robot.route
		if savedRoute then
			for index = savedRoute.index, #savedRoute.waypoints do
				if savedRoute.waypoints[index].jump then
					robot.route = { kind = savedRoute.kind, target = savedRoute.target, destination = savedRoute.destination,
						index = 1, waypoints = {} }
					return save(context, robot, writes, nil), nil
				end
			end
		end
		if robot.charge then
			local _, result, chargeErr = charging(context, robot, writes, false)
			return result, chargeErr
		end
		if not robot.enabled then return nil, nil end
		local route = robot.route
		local exit = if route and route.kind == "UNDOCK" then route else nil
		local station = if exit then findStation(world, id, exit.target) else nil
		if exit and station == nil then return stand(context, robot, writes, "IDLE"), nil end
		if Power.readRobotEnergy(world, id, robot.definitionId) < definitions[robot.definitionId].moveEPerMin then
			return stand(context, robot, writes, "DEPLETED"), nil
		end
		if station then
			local stationId = station.id
			if not samePoint(assert(robot.position), station.waitPoint) then
				return move(context, robot, writes, "UNDOCK", stationId, station.waitPoint,
					definitions[robot.definitionId].moveStudsPerSec, 0, function(read, goal)
						local current = findStation(read, id, stationId)
						return current ~= nil and samePoint(current.waitPoint, goal.to)
					end)
			end
			robot.route = nil
		end
		if robot.mode == "HARVEST" then return harvest(context, robot, writes) end
		local handled, charge, chargeErr = charging(context, robot, writes, true)
		if handled then return charge, chargeErr end
		if robot.mode == "EXPLORE" then return explore(context, robot, writes) end
		return combat(context, robot, writes)
	end

	local function planPlace(context: Context, itemId: string, point: Point): (Batch?, Code?)
		local item = Inventory.readItem(world, itemId)
		local saved = if item and item.robotId then Robot.readRobot(world, item.robotId) else nil
		if saved == nil or saved.hp <= 0 or saved.position ~= nil or not ownsInventoryRobot(world, saved, "CARRIED") then
			return nil, "INVALID_TARGET"
		end
		if not validPoint(point) or not inReach(point, rules.placeRangeStuds) then return nil, "OUT_OF_RANGE" end
		if not ports.placeable(world, point) then return nil, "BLOCKED" end

		local robot = table.clone(saved)
		robot.position, robot.anchor, robot.recall, robot.charge = point, point, nil, nil
		robot.enabled = definitions[robot.definitionId].combat ~= nil
		if robot.enabled then robot.mode = "DEFEND" end
		robot.activity = if robot.enabled then "IDLE" else "MANUAL_STOP"

		local energy = Power.readRobotEnergy(world, robot.id, robot.definitionId)
		if energy == 0 then
			robot.activity = "DEPLETED"
			for _, station in ports.stations(world, robot.id) do
				if samePoint(point, station.dockPoint) then
					if Power.readDock(world, station.id) then return nil, "STATION_BUSY" end
					for _, id in Robot.ids(world) do
						local other = Robot.readRobot(world, id)
						if other and other.charge and other.charge.stationId == station.id and other.charge.arrivedAt then
							return nil, "STATION_BUSY"
						end
					end
					robot.charge = { stationId = station.id, requested = true,
						arrivedAt = context.activeTimeMs, dockedAt = context.activeTimeMs, selectedAt = context.activeTimeMs }
					robot.activity = "CHARGING"
					break
				end
			end
		end

		local deploy: Inventory.Operation = { kind = ("DEPLOY" :: "DEPLOY"), itemId = itemId }
		local cargo: Inventory.Open = { kind = "OPEN", containerKind = "ROBOT_CARGO",
			containerId = cargoId(robot.id), ownerRef = robot.id }
		local operations: { Inventory.Operation } = { deploy }
		if definitions[robot.definitionId].cargoUnits then table.insert(operations, cargo) end
		local inventory, err = Inventory.plan(world, operations, ports.newId)
		if inventory == nil then return nil, err end
		local result = assert(save(context, robot, {}, nil))
		local mismatch = compose(result, inventory)
		return if mismatch then nil else result, mismatch
	end

	local function planCommand(context: Context, command: Protocol.Command): (Batch?, Code?, Protocol.PublicResult?)
		local denied = activeError(world, context)
		if denied then return nil, denied, nil end
		if command.command == "Robot.Place" then
			local place = command.payload
			local result, err = planPlace(context, place.robotItemId,
				{ x = place.position[1], y = place.position[2], z = place.position[3] })
			return result, err, nil
		end

		local id: string
		if command.command == "Robot.CancelRecall" then
			local robotId: string? = nil
			for _, candidate in Robot.ids(world) do
				local saved = Robot.readRobot(world, candidate)
				if saved and saved.recall and saved.recall.token == command.payload.actionToken then
					robotId = candidate
					break
				end
			end
			if robotId == nil then return nil, "INVALID_TARGET", nil end
			id = robotId
		elseif command.command == "Robot.Configure" then
			id = command.payload.robotId
		elseif command.command == "Robot.Stop" then
			id = command.payload.robotId
		elseif command.command == "Robot.Start" then
			id = command.payload.robotId
		elseif command.command == "Robot.BeginRecall" then
			id = command.payload.robotId
		elseif command.command == "Robot.RequestCharge" then
			id = command.payload.robotId
		elseif command.command == "Robot.TakeCargo" then
			id = command.payload.robotId
		else
			return nil, "BAD_REQUEST", nil
		end

		local robot, err = deployed(context, id)
		if robot == nil then return nil, err, nil end
		local point = assert(robot.position)
		local reach = if command.command == "Robot.BeginRecall" or command.command == "Robot.CancelRecall"
			then rules.recallRangeStuds else rules.interactionRangeStuds
		if not inReach(point, reach) then return nil, "OUT_OF_RANGE", nil end
		local writes: { ChangeSet.Write } = {}
		local spec = definitions[robot.definitionId]
		local outcome: Protocol.PublicResult? = nil

		if command.command == "Robot.Stop" then
			clearWork(world, writes, robot)
			robot.enabled, robot.activity, robot.charge, robot.recall = false, "MANUAL_STOP", nil, nil
		elseif command.command == "Robot.Start" then
			if robot.recall or robot.charge then return nil, "INVALID_STATE", nil end
			if robot.mode == "HARVEST" and (robot.resourceId == nil or robot.storageId == nil) then
				return nil, "INVALID_STATE", nil
			end
			robot.enabled, robot.activity = true, "IDLE"
		elseif command.command == "Robot.Configure" then
			local config = command.payload
			local mode = config.mode
			local outputs = if config.targetId then producerOutputs[config.targetId] else nil
			if mode == "HARVEST" and spec.harvestDPS and config.resourceId and config.storageId
				and stackLimits[config.resourceId] and ports.storage(world, config.storageId) then
				robot.mode, robot.resourceId, robot.storageId = "HARVEST", config.resourceId, config.storageId
				robot.barrierId, robot.producerType = nil, nil
			elseif mode == "COLLECT" and spec.harvestDPS and ports.producers and outputs and config.storageId
				and ports.storage(world, config.storageId) then
				local content = config.resourceId or outputs[1]
				if not table.find(outputs, content) then return nil, "INVALID_TARGET", nil end
				robot.mode, robot.resourceId, robot.storageId = "HARVEST", content, config.storageId
				robot.producerType, robot.barrierId = config.targetId, nil
			elseif mode == "EXPLORE" and spec.explore and (config.targetId == "A" or config.targetId == "B")
				and ports.barrier(world, config.targetId) then
				robot.mode, robot.barrierId = "EXPLORE", config.targetId
			elseif (mode == "DEFEND" or mode == "FOLLOW") and spec.combat then
				robot.mode, robot.anchor = mode, point
			else
				return nil, "INVALID_TARGET", nil
			end
			local carried = firstCargo(world, id)
			local previous = Robot.readRobot(world, id)
			if carried and previous and previous.storageId ~= robot.storageId and carried.contentId ~= robot.resourceId then
				return nil, "BLOCKED", nil
			end
			if carried and previous and (previous.resourceId ~= robot.resourceId or previous.producerType ~= robot.producerType
				or previous.storageId ~= robot.storageId or previous.mode ~= robot.mode) then
				robot.unloading = true
			end
			clearWork(world, writes, robot)
			if config.displayName ~= nil then robot.name = config.displayName end
			robot.enabled, robot.activity, robot.charge, robot.recall = false, "MANUAL_STOP", nil, nil
		elseif command.command == "Robot.RequestCharge" then
			local current = Power.readRobotEnergy(world, id, robot.definitionId)
			if robot.recall or current == spec.maxEnergyE * Power.unitsPerE then return nil, "INVALID_STATE", nil end
			if robot.charge then return nil, nil, nil end
			local route = robot.route
			local station = if route and route.kind == "UNDOCK" then findStation(world, id, route.target) else nil
			if station and not samePoint(point, station.waitPoint) then return nil, "INVALID_STATE", nil end
			clearWork(world, writes, robot)
			robot.charge, robot.activity = { requested = true }, "RETURN_CHARGE"
		elseif command.command == "Robot.BeginRecall" then
			local _, _, used = firstCargo(world, id)
			local last = robot.lastDamageAt
			if robot.recall or robot.enabled or robot.charge or used > 0
				or (last and context.activeTimeMs - last < rules.recallAfterDamageMs) then
				return nil, "BLOCKED", nil
			end
			local token = ports.newId()
			robot.recall = { token = token, dueAt = context.activeTimeMs + rules.recallHoldMs,
				nonce = context.sessionNonce, phaseRevision = context.phaseRevision }
			local recallOutcome: Protocol.PublicResult = { actionToken = token }
			outcome = recallOutcome
		elseif command.command == "Robot.CancelRecall" then
			robot.recall = nil
		elseif command.command == "Robot.TakeCargo" then
			local first = firstCargo(world, id)
			local itemId = command.payload.itemId
			local cargo = if itemId then Inventory.readItem(world, itemId) else first
			if cargo == nil or cargo.location.kind ~= "CONTAINER" or cargo.location.containerId ~= cargoId(id) then
				return nil, "INVALID_TARGET", nil
			end
			local quantity = command.payload.quantity or cargo.quantity
			if not Value.integer(quantity, 1, MAX_INTEGER) then return nil, "BAD_REQUEST", nil end
			local transfer: Inventory.Transfer = { kind = "TRANSFER", from = cargoId(id), to = BAG, itemId = cargo.itemId,
				quantity = math.min(quantity, cargo.quantity), partial = true }
			local inventory, failure, moved = Inventory.plan(world, { transfer }, ports.newId)
			local public: Protocol.PublicResult? = if moved then { acceptedQuantity = moved.acceptedQuantity,
				remainingQuantity = quantity - moved.acceptedQuantity } else nil
			return inventory, failure, public
		end
		return save(context, robot, writes, nil), nil, outcome
	end

	local function planDamage(context: Context, id: string, amount: number): (Batch?, Code?)
		local robot, err = deployed(context, id)
		if robot == nil then return nil, err end
		if not Value.integer(amount, 1, MAX_INTEGER) then return nil, "BAD_REQUEST" end
		local writes: { ChangeSet.Write } = {}
		robot.hp, robot.lastDamageAt, robot.recall = math.max(0, robot.hp - amount), context.activeTimeMs, nil
		if robot.hp > 0 then return save(context, robot, writes, nil), nil end
		clearWork(world, writes, robot)
		local point = assert(robot.position)
		robot.enabled, robot.position, robot.anchor, robot.charge, robot.activity = false, nil, nil, nil, "IDLE"
		local ids = Robot.ids(world)
		local index = table.find(ids, id)
		if index then
			table.remove(ids, index)
			write(world, writes, INDEX, (ids :: unknown) :: Value.Data)
		end

		local dropPlan: Batch? = nil
		local cargo, _, count = Inventory.readContainer(world, cargoId(id))
		if cargo and count and count > 0 then
			local items: { DropItem } = {}
			for _, itemId in cargo.orderedSlotItemRefs do
				local item = assert(Inventory.readItem(world, itemId))
				table.insert(items, { from = cargo.containerId, itemId = itemId, quantity = item.quantity })
			end
			local failed
			dropPlan, failed = ports.resource.planDrop(world, context, "DESTROYED", { point.x, point.y, point.z }, items)
			if dropPlan == nil or failed then return nil, failed or "INVALID_STATE" end
		end
		local inventory, failure = destroyInventory(world, id, dropPlan, ports.newId)
		if inventory == nil then return nil, failure end
		local result = assert(save(context, robot, writes, nil))
		local mismatch = compose(result, inventory)
		return if mismatch then nil else result, mismatch
	end

	local function arrivals(read: Read): { Power.Arrival }
		local result: { Power.Arrival } = {}
		for _, id in Robot.ids(read) do
			local robot = Robot.readRobot(read, id)
			local charge = if robot then robot.charge else nil
			if robot and robot.hp > 0 and robot.position and charge and charge.stationId and charge.arrivedAt
				and ownsInventoryRobot(read, robot, "DEPLOYED") then
				for _, station in ports.stations(read, id) do
					if station.id == charge.stationId then
						local dockedAt = if samePoint(robot.position, station.dockPoint) then charge.dockedAt else nil
						local energy = Power.readRobotEnergy(read, id, robot.definitionId)
						if dockedAt or energy >= definitions[robot.definitionId].moveEPerMin then
							local arrived: Power.Arrival = { robotId = id, definitionId = robot.definitionId,
								stationId = station.id, arrivedAtActiveMs = charge.arrivedAt, dockedAtActiveMs = dockedAt }
							table.insert(result, arrived)
						end
						break
					end
				end
			end
		end
		return result
	end

	-- The host settles this through the command's active timestamp before it changes live power inputs.
	-- Charging completion and the robot's return intent share the Power revision.
	local function planPower(context: Context, buildings: Power.BuildingRead): (Batch?, Code?, Power.Supply?)
		local err = activeError(world, context)
		if err then return nil, err, nil end
		local result, failed, supply = Power.planSupply(world, context, buildings, arrivals)
		if result and supply and #supply.chargeCompleted > 0 then
			local writes: { ChangeSet.Write } = {}
			for _, completion in supply.chargeCompleted do
				local robot = table.clone(assert(Robot.readRobot(world, completion.robotId)))
				robot.charge, robot.route, robot.actionAt = nil, nil, nil
				local station = findStation(world, robot.id, completion.stationId)
				if robot.enabled and station and robot.position and not samePoint(robot.position, station.waitPoint) then
					-- Exit the bay before computing a work path, which could otherwise cross the charger itself.
					installRoute(robot, "UNDOCK", station.id, station.waitPoint, { list = {}, distance = 0 })
				end
				-- Normal work planning rechecks the storage, target and access after leaving the bay.
				robot.activity = if robot.enabled then "IDLE" else "MANUAL_STOP"
				robot.lastStepAt = supply.throughActiveMs
				robotWrite(world, writes, robot)
			end
			local plan: ChangeSet.Plan = { owner = "Robot", writes = writes }
			table.insert(result.plans, plan)
		end
		return result, failed, supply
	end

	return table.freeze({
		planStep = planStep, planCommand = planCommand, planDamage = planDamage, planPower = planPower,
	})
end

return table.freeze(Robot)
