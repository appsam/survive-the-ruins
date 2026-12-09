--!strict

local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local State = require("@game/ReplicatedStorage/Shared/types/State")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

export type Item = {
	id: string,
	name: string,
	quantity: number,
	equipSlot: State.EquipSlot?,
}
export type Build = { recipeId: string, name: string, gridStuds: number, width: number, depth: number }
export type View = {
	version: number,
	runId: string,
	sessionNonce: string,
	viewRevision: number,
	items: { Item },
	equipped: { Item },
	quickslots: { [number]: string },
	bagCapacity: number,
	weapon: { id: string, loaded: number, capacity: number }?,
	loot: { id: string, name: string, items: { Item } }?,
	station: { id: string, name: string, light: boolean, recipeId: string, recipeName: string, jobId: string? }?,
	build: Build?,
	robot: { id: string, name: string, status: string, mode: string, hp: number, energy: number }?,
	death: { id: string, rightId: string? }?,
}

local function accepts(current: Protocol.FullSync?, last: View?, nextView: View): boolean
	return current ~= nil
		and nextView.version == Protocol.VERSION
		and current.runId == nextView.runId
		and current.sessionNonce == nextView.sessionNonce
		and Value.integer(nextView.viewRevision, 1, 9007199254740991)
		and (last == nil or nextView.viewRevision > last.viewRevision)
end

return table.freeze({ accepts = accepts })
