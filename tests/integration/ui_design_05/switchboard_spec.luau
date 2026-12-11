--!strict
local Board = require("../../../src/client/interface/FieldSwitchboard")

local source: {Board.Endpoint} = {
	{facilityId="charger",definitionId="FAC-20",gridId="g2",consumedE=0,chargerSupply="IDLE"},
	{facilityId="unlinked",definitionId="FAC-06",generatedE=1},
	{facilityId="battery",definitionId="FAC-17",gridId="g2",storedE=0,capacityE=100},
	{facilityId="out",definitionId="FAC-16",gridId="g2",generatedE=0},
	{facilityId="batteryOnly",definitionId="FAC-17",gridId="g1",storedE=12,capacityE=20},
	{facilityId="another",definitionId="FAC-20",chargerSupply="IDLE"},
}

local groups = Board.circuits(source)
assert(#groups == 4 and groups[1].id == "g1" and groups[2].id == "g2")
assert(groups[1].meters[1].storedE == 12 and groups[1].meters[1].generatedE == nil)
assert(groups[2].meters[1] == source[4] and groups[2].meters[2] == source[3] and groups[2].meters[3] == source[1])
assert(groups[2].meters[1].generatedE == 0 and groups[2].meters[3].consumedE == 0)
assert(groups[3].id == nil and groups[4].id == nil and #groups[3].meters == 1 and #groups[4].meters == 1)
assert(groups[3].meters[1] == source[6] and groups[4].meters[1] == source[2])
assert(source[1].facilityId=="charger" and #Board.circuits({})==0)
local n,w = Board.columns(410,5,152,3)
assert(n == 2 and w == 202)
for _,width in {120,320,564,672,749,880,1180} do
	local columns,side = Board.columns(width,17,152,4)
	assert(columns >= 1 and columns <= 4 and side >= 44 and side*columns+(columns-1)*6<=width)
end
print("PASS circuit membership, battery-only, independent unlinked endpoints, stable order, zero/nil, responsive switches")
