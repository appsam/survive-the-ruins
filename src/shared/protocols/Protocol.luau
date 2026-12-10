--!strict

local Ids = require("../types/Ids")
local State = require("../types/State")
local Protocol = {}

Protocol.VERSION = 1

export type ActionIntent = "ATTACK" | "HARVEST" | "EXPLORE" | "USE" | "REPAIR"
export type Header = { read v: number, read sessionNonce: Ids.SessionNonce, read runId: Ids.RunId, read seq: Ids.RequestSeq }
type Request<Name, Payload> = Header & { command: Name, payload: Payload }

export type Command =
	| Request<"Sync.Request", { lastKnownStateRevision: number? }>
	| Request<"Inventory.Move", { fromContainerId: Ids.ContainerId, itemId: Ids.ItemId, toContainerId: Ids.ContainerId, quantity: number, toSlot: number? }>
	| Request<"Inventory.Drop", { itemId: Ids.ItemId, quantity: number }>
	| Request<"Inventory.Equip", { itemId: Ids.ItemId, equipSlot: State.EquipSlot }>
	| Request<"Inventory.Unequip", { equipSlot: State.EquipSlot }>
	| Request<"Inventory.SetQuickslot", { index: number, itemId: Ids.ItemId?, clear: true? }>
	| Request<"Inventory.SelectQuickslot", { index: number }>
	| Request<"Loot.Open", { lootSiteId: Ids.LootSiteId }>
	| Request<"Loot.Take", { sourceContainerId: Ids.ContainerId, itemId: Ids.ItemId, quantity: number }>
	| Request<"Loot.TakeAll", { sourceContainerId: Ids.ContainerId }>
	| Request<"Action.Begin", { intent: ActionIntent, targetId: string?, itemId: Ids.ItemId? }>
	| Request<"Action.KeepAlive", { actionToken: string }>
	| Request<"Action.End", { actionToken: string }>
	| Request<"Combat.Reload", { weaponItemId: Ids.ItemId }>
	| Request<"Craft.Instant", { recipeId: Ids.RecipeId }>
	| Request<"Craft.Start", { stationId: Ids.FacilityId, recipeId: Ids.RecipeId }>
	| Request<"Craft.StartRepair", { stationId: Ids.FacilityId, itemId: Ids.ItemId }>
	| Request<"Craft.Cancel", { stationId: Ids.FacilityId, jobId: Ids.JobId }>
	| Request<"Craft.Claim", { stationId: Ids.FacilityId, jobId: Ids.JobId }>
	| Request<"Build.PlaceDirect", { recipeId: Ids.RecipeId, gridX: number, gridZ: number, rotation: number }>
	| Request<"Build.PlaceItem", { itemId: Ids.ItemId, gridX: number, gridZ: number, rotation: number }>
	| Request<"Build.BeginDemolish", { facilityId: Ids.FacilityId }>
	| Request<"Build.CancelDemolish", { actionToken: string }>
	| Request<"Facility.SetProduction", { facilityId: Ids.FacilityId, resourceContentId: Ids.ContentId }>
	| Request<"Facility.SetLight", { facilityId: Ids.FacilityId, enabled: boolean }>
	| Request<"Facility.TransferFuel", { facilityId: Ids.FacilityId, direction: "DEPOSIT" | "WITHDRAW", quantity: number }>
	| Request<"Storage.SetFilter", { facilityId: Ids.FacilityId, allowedContentIds: { Ids.ContentId }?, allowAll: true? }>
	| Request<"Robot.Place", { robotItemId: Ids.ItemId, position: State.Position }>
	| Request<"Robot.Configure", { robotId: Ids.RobotId, mode: string, targetId: string?, resourceId: string?, storageId: Ids.ContainerId?, displayName: string? }>
	| Request<"Robot.Start", { robotId: Ids.RobotId }>
	| Request<"Robot.Stop", { robotId: Ids.RobotId }>
	| Request<"Robot.TakeCargo", { robotId: Ids.RobotId, quantity: number?, itemId: Ids.ItemId? }>
	| Request<"Robot.RequestCharge", { robotId: Ids.RobotId }>
	| Request<"Robot.BeginRecall", { robotId: Ids.RobotId }>
	| Request<"Robot.CancelRecall", { actionToken: string }>
	| Request<"Payment.RequestRevive", { deathId: Ids.DeathId }>
	| Request<"Payment.UseRevive", { deathId: Ids.DeathId, reviveRightId: string }>
	| Request<"Payment.RequestPass", { internalProductKey: string }>
	| Request<"Skin.Select", { targetKind: "PLAYER" | "ROBOT", targetId: Ids.RobotId?, themeId: string }>
	| Request<"Run.NewGame", { deathId: Ids.DeathId, confirmed: true }>
	| Request<"Settings.Update", { key: string, value: string | number | boolean }>

export type Code =
	| "OK"
	| "PARTIAL"
	| "BAD_REQUEST"
	| "UNSUPPORTED_VERSION"
	| "STALE_SESSION"
	| "STALE_RUN"
	| "STALE_REQUEST"
	| "CONFLICT"
	| "RATE_LIMITED"
	| "NOT_READY"
	| "DEAD_PENDING"
	| "STORAGE_UNAVAILABLE"
	| "INVALID_TARGET"
	| "EMPTY_QUICKSLOT"
	| "WRONG_EQUIPMENT"
	| "NOT_OWNER"
	| "OUT_OF_RANGE"
	| "BLOCKED"
	| "INVALID_STATE"
	| "COOLDOWN"
	| "INSUFFICIENT_ITEMS"
	| "INVENTORY_FULL"
	| "STATION_BUSY"
	| "POWER_UNAVAILABLE"
	| "DURABILITY_ZERO"
	| "AMMO_EMPTY"
	| "REGION_LOCKED"
	| "LIMIT_REACHED"
	| "ENTITLEMENT_REQUIRED"
	| "PAYMENT_PENDING"
	| "PRICE_UNAVAILABLE"
	| "INTERNAL_ERROR"

export type PublicResult = {
	read jobId: Ids.JobId?, read actionToken: string?, read acceptedQuantity: number?, read remainingQuantity: number?,
}
export type CommandResult = {
	read v: number, read sessionNonce: Ids.SessionNonce?, read runId: Ids.RunId?, read seq: Ids.RequestSeq?,
	read ok: boolean, read code: Code, read stateRevision: number?, read result: PublicResult?,
}

export type ReviveRight = { read id: string, read tier: number }
export type DeathView = {
	read id: string, read tier: number, read rights: { ReviveRight },
	read revision: number, read mockPurchase: boolean,
}

export type PublicSnapshot = {
	read runStatus: State.RunStatus, read activeTimeMs: number, read day: number,
	read hp: number, read hunger: number, read selectedSlot: number,
	read death: DeathView?,
}
export type PublicDelta = {
	runStatus: State.RunStatus?, activeTimeMs: number?, day: number?,
	hp: number?, hunger: number?, selectedSlot: number?,
}
type SyncHeader = { v: number, sessionNonce: Ids.SessionNonce, runId: Ids.RunId, stateRevision: number }
export type FullSync = SyncHeader & { kind: "FULL", fullSnapshot: PublicSnapshot }
export type DeltaSync = SyncHeader & { kind: "DELTA", fromRevision: number, toRevision: number, delta: PublicDelta }
export type StateSync = FullSync | DeltaSync
export type SessionSync = { read kind: "SESSION", read v: number, read generation: number, read snapshot: FullSync }
export type SyncMessage = StateSync | SessionSync
export type ClientCursor = { sessionNonce: Ids.SessionNonce, runId: Ids.RunId, stateRevision: number?, deathRevision: number? }
export type SyncDecision = "APPLY" | "IGNORE" | "REQUEST_SNAPSHOT"

type SnapshotSource = {
	read status: State.RunStatus,
	read activeTimeMs: number,
	read day: number,
	read player: { read hp: number, read hunger: number, read selectedSlot: number },
}

function Protocol.fullSync(sessionNonce: Ids.SessionNonce, runId: Ids.RunId, revision: number, run: SnapshotSource, death: DeathView?): FullSync
	local snapshot: PublicSnapshot = {
		runStatus = run.status, activeTimeMs = run.activeTimeMs, day = run.day,
		hp = run.player.hp, hunger = run.player.hunger, selectedSlot = run.player.selectedSlot, death = death,
	}
	table.freeze(snapshot)
	local message: FullSync = {
		v = Protocol.VERSION, sessionNonce = sessionNonce, runId = runId, stateRevision = revision,
		kind = "FULL", fullSnapshot = snapshot,
	}
	table.freeze(message)
	return message
end

function Protocol.sessionSync(generation: number, snapshot: FullSync): SessionSync
	local message: SessionSync = { kind = "SESSION", v = Protocol.VERSION, generation = generation, snapshot = snapshot }
	return table.freeze(message)
end

-- Only the session handshake can install a different Run/nonce.
function Protocol.classifySync(cursor: ClientCursor, message: StateSync): SyncDecision
	if message.v ~= Protocol.VERSION or message.sessionNonce ~= cursor.sessionNonce or message.runId ~= cursor.runId then
		return "IGNORE"
	end
	local revision = cursor.stateRevision
	if revision ~= nil and message.stateRevision <= revision then
		local death = if message.kind == "FULL" then message.fullSnapshot.death else nil
		if message.stateRevision < revision or death == nil or death.revision <= (cursor.deathRevision or 0) then
			return "IGNORE"
		end
	end
	if message.kind == "DELTA" then
		if revision == nil or message.fromRevision ~= revision or message.toRevision ~= message.stateRevision then
			return "REQUEST_SNAPSHOT"
		end
	end
	return "APPLY"
end

return table.freeze(Protocol)
