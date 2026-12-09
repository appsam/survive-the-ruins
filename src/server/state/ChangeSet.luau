--!strict

local Ids = require("@game/ReplicatedStorage/Shared/types/Ids")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

export type Owner = "World" | "Player" | "Inventory" | "Crafting" | "Building" | "Resource"
	| "Robot" | "Power" | "Combat" | "Enemy" | "Monetization" | "Save"
export type Scope = "meta" | "accountPlayer" | "accountEntitlements" | "payment" | "runHeader"
	| "player" | "inventory" | "regions" | "resources" | "facilities" | "jobs" | "robots"
	| "enemies" | "spawns" | "power" | "actions" | "runProgress"

export type Slice = { [string]: Value.Data }
export type Slices = { [Scope]: Slice }

local owners: { [Scope]: Owner } = {
	meta = "Save",
	accountPlayer = "Player",
	accountEntitlements = "Monetization",
	payment = "Monetization",
	runHeader = "World",
	player = "Player",
	inventory = "Inventory",
	regions = "World",
	resources = "Resource",
	facilities = "Building",
	jobs = "Crafting",
	robots = "Robot",
	enemies = "Enemy",
	spawns = "Enemy",
	power = "Power",
	actions = "Combat",
	runProgress = "World",
}
table.freeze(owners)

-- Each write replaces one record. Nil means absent/deleted.
export type Write = { read scope: Scope, read key: string, read expected: Value.Data?, read nextValue: Value.Data? }
export type Plan = { read owner: Owner, read writes: { Write } }
export type Event = { read id: string, read kind: string }
export type Batch = {
	expectedRevision: number,
	plans: { Plan },
	events: { Event }?,
	operationId: Ids.OperationId?,
}
export type Receipt = { read revision: number, read events: { Event }, read operationId: Ids.OperationId? }

return table.freeze({ owners = owners })
