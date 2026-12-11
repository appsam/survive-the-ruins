--!strict
local Board = require("../../../src/client/interface/FieldSwitchboard")
-- Settlement fixture: one powered circuit, one hidden generator and a detached dock.
local meters: {Board.Endpoint} = {
	{facilityId="instance-a", definitionId="FAC-16", gridId="instance-b", generatedE=2},
	{facilityId="instance-b", definitionId="FAC-17", gridId="instance-b", storedE=.387, capacityE=1000},
	{facilityId="instance-c", definitionId="FAC-21", gridId="instance-b", consumedE=0},
	{facilityId="instance-d", definitionId="FAC-20", chargerSupply="IDLE"},
}
local groups=Board.circuits(meters)
assert(#groups==2 and groups[2].id==nil)
assert(groups[1].meters[1].generatedE==2 and groups[1].meters[3].consumedE==0)
local battery=groups[1].meters[2]
assert(Board.chargeFraction(battery.storedE,battery.capacityE)==.387/1000)
assert(Board.chargeFraction(groups[2].meters[1].storedE,groups[2].meters[1].capacityE)==nil)
assert(Board.chargeFraction(nil,20)==nil and Board.chargeFraction(20,nil)==nil)
assert(Board.chargeFraction(0,100)==0 and Board.chargeFraction(100,100)==1)
assert(Board.chargeFraction(15,0)==nil and Board.chargeFraction(101,100)==nil)
assert(Board.chargeFraction(-1,10)==nil and Board.chargeFraction(0,0/0)==nil)
assert(Board.chargeFraction(0/0,10)==nil and Board.chargeFraction(0,math.huge)==nil)
print("PASS circuit-bound battery charge, zero vs missing capacity and omission of invalid gauges")
