--!strict
-- Counts on a work order describe the open public view. Only the server authorizes a job.
local EquipmentSheetModel = {}

export type Cost = { read contentId: string, read required: number, read bag: number, read storage: number? }
export type Stock = "IN_BAG" | "NEARBY" | "SHORT" | "UNKNOWN"

function EquipmentSheetModel.stock(cost: Cost, instant: boolean): Stock
	if cost.bag >= cost.required then return "IN_BAG" end
	if instant then return "SHORT" end
	if cost.storage == nil then return "UNKNOWN" end
	return if cost.bag + cost.storage >= cost.required then "NEARBY" else "SHORT"
end

function EquipmentSheetModel.ratio(current: number?, capacity: number?): number?
	if current == nil or capacity == nil or capacity <= 0 then return nil end
	return math.clamp(current / capacity, 0, 1)
end

function EquipmentSheetModel.jobStatus(status: string): string
	if status == "READY" then return "ui.craft.ready.to.claim" end
	if status == "WAIT_POWER" then return "ui.craft.no.power.paused" end
	if status == "RUNNING" then return "ui.common.crafting" end
	return "ui.craft.pending"
end

return table.freeze(EquipmentSheetModel)
