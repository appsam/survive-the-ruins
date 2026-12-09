type ChargeTotals = {
	units: number, samples: number, minEnergy: number?, completionEnergy: number?,
	fullAt: number?, released: boolean?,
}
type Trace = { charger: string, battery: string, totals: { [string]: ChargeTotals }, error: string? }
local activeTrace: Trace? = nil
local lastTrace: Trace? = nil

function Field.beforePower(world: WorldService.World, supply: Power.Supply?): (() -> ())?
	local trace = activeTrace
	if not trace or not supply then return nil end
	local flow = supply.consumption[trace.charger]
	if not flow or flow.units == 0 then return nil end
	local dock = Power.readDock(world, trace.charger)
	if not dock then return nil end
	local bot = Robot.readRobot(world, dock)
	if not bot or not bot.charge or not bot.charge.dockedAt then return nil end
	local before = Power.readRobotEnergy(world, dock, bot.definitionId)
	local beforeBattery = Power.readBattery(world, trace.battery)
	local generated = 0
	local drained = 0
	for _, row in supply.generation do
		if row.batteryId == trace.battery then generated += row.units end
	end
	for _, row in supply.consumption do
		if row.batteryId == trace.battery then drained += row.units end
	end
	return function()
		local after = Power.readRobotEnergy(world, dock, bot.definitionId)
		local afterBattery = Power.readBattery(world, trace.battery)
		if after - before ~= flow.units or flow.batteryId ~= trace.battery
			or afterBattery - beforeBattery ~= generated - drained then
			trace.error = "Power commit differs from robot increment or battery settlement"
		end
		local total: ChargeTotals = trace.totals[dock] or { units = 0, samples = 0 }
		trace.totals[dock] = total
		total.units += flow.units
		total.samples += 1
		total.minEnergy = total.minEnergy or before
		for _, completion in supply.chargeCompleted do
			if completion.stationId == trace.charger and completion.robotId == dock then
				if total.fullAt then trace.error = "Duplicate full-charge completion" end
				total.completionEnergy, total.fullAt = after, supply.throughActiveMs
				total.released = Power.readDock(world, trace.charger) == nil
			end
		end
	end
end
