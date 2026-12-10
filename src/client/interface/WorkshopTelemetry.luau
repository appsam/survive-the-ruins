--!strict
local WorkshopTelemetry = {}

type Meter = {
	gridId: string?, generatedE: number?, consumedE: number?,
}
export type Grid = { id: string, generatedE: number?, consumedE: number? }

-- A missing grid is an unknown association. Rows from that group stay individual.
function WorkshopTelemetry.subtotals(meters: {read [number]: Meter}): {Grid}
	local grids: {[string]: Grid} = {}
	local ordered: {Grid} = {}
	for _, meter in meters do
		local id = meter.gridId
		if not id or (meter.generatedE == nil and meter.consumedE == nil) then continue end
		if not grids[id] then
			local newGroup: Grid = {id=id, generatedE=nil, consumedE=nil}
			grids[id] = newGroup
			table.insert(ordered, newGroup)
		end
		local group = grids[id]
		if meter.generatedE ~= nil then group.generatedE = (group.generatedE or 0) + meter.generatedE end
		if meter.consumedE ~= nil then group.consumedE = (group.consumedE or 0) + meter.consumedE end
	end
	table.sort(ordered, function(a: Grid, b: Grid) return a.id < b.id end)
	return ordered
end

function WorkshopTelemetry.perMinute(energy: number, startMs: number, endMs: number): number?
	if endMs <= startMs then return nil end
	return energy * 60000 / (endMs - startMs)
end

WorkshopTelemetry.waitKey = table.freeze({
	UNCONFIGURED = "robot.storageWait.UNCONFIGURED", UNAVAILABLE = "robot.storageWait.UNAVAILABLE",
	FILTERED = "robot.storageWait.FILTERED", FULL = "robot.storageWait.FULL", WAITING = "status.WAIT_STORAGE",
} :: {[string]: string})
WorkshopTelemetry.stageKey = table.freeze({
	REQUESTED = "ui.robot.charge.request", APPROACH = "ui.robot.returning.to.charger",
	QUEUED = "ui.robot.queued.for.dock", DOCKED = "ui.robot.docked",
} :: {[string]: string})
WorkshopTelemetry.meterKey = table.freeze({
	POWERED = "ui.power.powered", NO_POWER = "ui.power.no.power", IDLE = "status.IDLE",
	FUEL_EMPTY = "ui.power.fuel.empty", RUNNING = "ui.power.generating", FULL_STORAGE = "ui.common.full",
} :: {[string]: string})
return table.freeze(WorkshopTelemetry)
