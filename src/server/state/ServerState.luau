--!strict

local Ids = require("@game/ReplicatedStorage/Shared/types/Ids")
local State = require("@game/ReplicatedStorage/Shared/types/State")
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

export type ContainerRecord = {
	containerId: Ids.ContainerId,
	kind: string,
	capacitySlotsOrUnits: number,
	orderedSlotItemRefs: { [number]: Ids.ItemId },
	ownerRef: string,
}

export type Inventory = {
	itemsById: { [Ids.ItemId]: ItemRecord },
	containersById: { [Ids.ContainerId]: ContainerRecord },
	equipmentRefs: { [State.EquipSlot]: Ids.ItemId },
	quickslotRefs: { [number]: Ids.ItemId },
	robotLocationsById: { [Ids.RobotId]: State.RobotLocation },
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

-- Domain records that have no committed field contract yet stay behind their owner ports.
export type RunState = {
	runId: Ids.RunId,
	status: State.RunStatus,
	activeTimeMs: number,
	worldRevision: number,
	day: number,
	player: PlayerState,
	inventory: Inventory,
	world: Value.Dictionary,
	facilitiesById: { [Ids.FacilityId]: Value.Dictionary },
	jobsById: { [Ids.JobId]: JobRecord },
	robotsById: { [Ids.RobotId]: Value.Dictionary },
	enemiesById: { [Ids.EnemyId]: Value.Dictionary },
	power: Value.Dictionary,
	progress: {
		blueprintFlags: { [string]: boolean },
		revivalCount: number,
		death: DeathRecord?,
		runStats: Value.Dictionary,
		firstClearFlags: { [string]: boolean },
	},
}

export type Profile = {
	meta: {
		schemaVersion: number, definitionVersion: number, mapVersion: number,
		storageRevision: number, lastSaveAtUnixMs: number, lease: Lease,
		lastDurableOperationId: Ids.OperationId?, durableTransitionHistory: Value.Dictionary,
	},
	account: {
		userId: Ids.UserId, worldId: Ids.WorldId, settings: Value.Dictionary,
		achievements: Value.Dictionary, lifetimeStats: Value.Dictionary, bestSurvival: number,
		bestNoDeath: number, verifiedEntitlements: Value.Dictionary, entitlementStatus: string,
		selectedPlayerSkinId: string?,
	},
	payment: {
		receiptLedgerByPurchaseId: { [Ids.PurchaseId]: Value.Dictionary },
		unusedReviveRights: Value.Dictionary, purchaseIntents: Value.Dictionary, spendStats: Value.Dictionary,
	},
	run: RunState,
}

return table.freeze({})
