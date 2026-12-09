--!strict

local Coordinator = require("../state/Coordinator")

type Kind = "DEATH" | "NEW_RUN"
type Permit = { kind: Kind, leaseId: string, epoch: number }
export type Validate = (Coordinator.WorldSnapshot, Kind, string, number) -> boolean

local permits: { [Coordinator.WorldSnapshot]: Permit } = setmetatable({}, { __mode = "k" })

return table.freeze({
	remember = function(snapshot: Coordinator.WorldSnapshot, kind: Kind, leaseId: string, epoch: number)
		permits[snapshot] = { kind = kind, leaseId = leaseId, epoch = epoch }
	end,
	matches = function(snapshot: Coordinator.WorldSnapshot, kind: Kind, leaseId: string, epoch: number): boolean
		local permit = permits[snapshot]
		return permit ~= nil and permit.kind == kind and permit.leaseId == leaseId and permit.epoch == epoch
	end,
})
