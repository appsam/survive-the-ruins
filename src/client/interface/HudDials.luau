--!strict
-- Structural measurements of the stamped HUD controls, in native UI pixels.
local Dials = {}

export type Stroke = {number}
-- Each sequence is a polyline on a 24-unit punch template.
local punches: {[string]: {{number}}} = {
    assign = {{3,11,3,20,21,20,21,11},{12,2,12,14},{7,9,12,14,17,9}},
    equip = {{3,8,8,3,10,5,14,5,16,3,21,8,18,12,16,10,16,21,8,21,8,10,6,12,3,8}},
    drop = {{6,15,6,20,18,20,18,15},{12,2,12,15},{7,10,12,15,17,10}},
    craft = {{2,7,8,2,11,5,9,8,20,18,17,21,7,10,5,12,2,9,2,7}},
    claim = {{2,10,8,10,10,13,14,13,16,10,22,10,21,20,3,20,2,10},{12,1,12,8},{9,5,12,8,15,5}},
	attack = {{3,19,7,15},{5,12,12,19},{7,13,17,3,21,3,20,7,11,16}},
	harvest = {{4,20,14,7},{8,4,14,5,20,10,21,14,17,11,12,9}},
	explore = {{3,12,12,3,21,12,12,21,3,12},{9,15,11,10,16,8,14,13,9,15}},
	use = {{5,13,9,18,13,20,18,16,20,10},{9,15,9,6,11,4,13,6,13,12},{13,10,16,8,18,10}},
	bag = {{5,8,7,5,17,5,19,8,19,20,5,20,5,8},{9,5,9,2,15,2,15,5},{8,13,16,13,16,17,8,17,8,13}},
	workshop = {{3,8,18,8,18,12,4,12,3,8},{7,13,5,20},{16,13,18,20},{11,7,13,3,19,3}},
	menu = {{3,5,9,5},{13,5,21,5},{3,12,6,12},{10,12,21,12},{3,19,14,19},{18,19,21,19},{10,3,10,7},{7,10,7,14},{15,17,15,21}},
	reload = {{5,7,10,7,10,18,5,18,5,7},{13,6,18,6,18,17,13,17,13,6},{5,7,7,3,10,7},{13,6,15,2,18,6},{4,21,19,21}},
	health = {{2,13,7,13,10,5,13,18,16,10,18,12,22,12}},
	ration = {{3,12,10,5,15,5,21,11,13,19,9,19,3,13},{7,10,14,17},{10,7,17,14}},
}
Dials.punches = table.freeze(punches)

function Dials.measure(width: number, height: number)
	local compact = height < 545 or width < 850
	local stacked = width < 626
	local slot = if compact then 44 else 56
	local tray = 20 + slot*5 + 5*4
	return {
		compact=compact, stacked=stacked, slot=slot, tray=tray, trayHeight=if compact then 58 else 74,
		margin=if compact then 8 else 20, bottom=if compact then 6 else 18,
		status=if compact then 167 else 214, clock=if compact then 132 else 158,
		nav=if compact then {67,93,65} else {89,125,88},
	}
end
return table.freeze(Dials)
