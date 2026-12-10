--!strict
local Readings = require("../../../src/client/interface/WorkshopTelemetry")

local rows = Readings.subtotals({
	{gridId="west", generatedE=2}, {gridId="east", generatedE=0.5},
	{gridId="west", generatedE=0.25}, {gridId="west", consumedE=0},
	{gridId=nil, consumedE=100}, {gridId="battery-only"},
})
assert(#rows == 2)
assert(rows[1].id == "east" and rows[1].generatedE == .5 and rows[1].consumedE == nil)
assert(rows[2].id == "west" and rows[2].generatedE == 2.25 and rows[2].consumedE == 0)
assert(Readings.perMinute(.5, 200, 400) == 150)
assert(Readings.perMinute(0, 200, 400) == 0)
assert(Readings.perMinute(5, 400, 400) == nil)
assert(Readings.perMinute(5, 400, 200) == nil)
assert(Readings.stageKey.DOCKED ~= Readings.meterKey.POWERED)
assert(Readings.waitKey.FULL ~= Readings.waitKey.FILTERED and Readings.waitKey.WAITING ~= Readings.waitKey.FULL)
print("[UI] scoped power meters, empty intervals and charge/storage states passed")
