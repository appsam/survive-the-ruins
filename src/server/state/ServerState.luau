--!strict

local Ids = require("@game/ReplicatedStorage/Shared/types/Ids")
local State = require("@game/ReplicatedStorage/Shared/types/State")
local ChangeSet = require("./ChangeSet")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

export type Phase = "LOADING" | "ACTIVE" | "SAVING_TRANSITION" | "DEAD_PENDING" | "PAUSED_STORAGE" | "CLOSING" | "SESSION_LOST"
export type RightStatus = "UNUSED" | "USED"
export type Lease = { leaseId: Ids.LeaseId, epoch: number, expiresAtUnixMs: number }

export type WorldFence = {
	read worldId: Ids.WorldId,
	read worldOwnerUserId: Ids.UserId,
	read runId: Ids.RunId,
	read leaseId: Ids.LeaseId,
	read leaseEpoch: number,
}

export type CommandContext = {
	read actorUserId: Ids.UserId,
	read worldOwnerUserId: Ids.UserId,
	read worldId: Ids.WorldId,
	read runId: Ids.RunId,
	read sessionNonce: Ids.SessionNonce,
	read leaseId: Ids.LeaseId,
	read leaseEpoch: number,
	read phase: Phase,
	read phaseRevision: number,
	read activeTimeMs: number,
}

export type ItemRecord = {
	itemId: Ids.ItemId,
	contentId: Ids.ContentId,
	quantity: number,
	durability: number?,
	loadedAmmo: number?,
	constructionCostSnapshot: { [Ids.ContentId]: number }?,
	robotId: Ids.RobotId?,
}

export type DeathRecord = {
	deathId: Ids.DeathId,
	day: number,
	requiredReviveTier: number,
	position: State.Position,
	cause: string,
}

export type JobRecord = {
	jobId: Ids.JobId,
	stationId: Ids.FacilityId,
	recipeId: Ids.RecipeId,
	recipeVersion: number,
	consumed: { [Ids.ContentId]: number },
	remainingActiveMs: number,
	outputContainerId: Ids.ContainerId,
	status: State.JobStatus,
}

export type PlayerState = {
	userId: Ids.UserId,
	hp: number,
	hunger: number,
	position: State.Position,
	facing: number,
	selectedSlot: number,
	actionState: Value.Dictionary?,
	reloadState: Value.Dictionary?,
	reviveImmunityUntilActiveMs: number,
}

-- Storage and the runtime conversion use this one profile shape.
export type OperationStamp = {
	kind: string, runId: string?, deathId: string?, key: string?, reference: string?,
	amount: number?, fingerprint: string?, death: DeathRecord?, position: State.Position?,
}
export type DeathState = { runId: Ids.RunId, outcome: "PENDING" | "REVIVED" | "NEW_RUN" }
export type Right = { purchaseId: Ids.PurchaseId, tier: number, status: RightStatus }
export type StoredReceipt = { productKey: string, rightId: string, tier: number }
export type ProfileMeta = {
	schemaVersion: number, definitionVersion: number, mapVersion: number,
	storageRevision: number, lastSaveAtUnixMs: number, lease: Lease, lastWriteId: string?,
	lastDurableOperationId: Ids.OperationId?, operations: { [Ids.OperationId]: OperationStamp },
	deaths: { [Ids.DeathId]: DeathState }, runtime: ChangeSet.Slice?,
}
export type ProfileAccount = { userId: Ids.UserId, worldId: Ids.WorldId, player: ChangeSet.Slice?, entitlements: ChangeSet.Slice? }
export type ProfilePayment = { runtime: ChangeSet.Slice?, receipts: { [Ids.PurchaseId]: StoredReceipt }, rights: { [string]: Right } }
export type RunState = {
	runId: Ids.RunId, status: State.RunStatus, activeTimeMs: number,
	worldRevision: number, slices: ChangeSet.Slices,
}
export type Profile = { meta: ProfileMeta, account: ProfileAccount, payment: ProfilePayment, run: RunState }

return table.freeze({})
