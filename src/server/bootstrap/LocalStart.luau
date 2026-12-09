--!strict

local LocalStart = {}
export type SupplyItem = { contentId: string, quantity: number }

local supplies: { [string]: { SupplyItem } } = {
	["DEV-P07-RECOVERY-01"] = { { contentId = "MELEE-01", quantity = 1 } },
	["DEV-P07-RECOVERY-02"] = { { contentId = "TOOL-01", quantity = 1 } },
	["DEV-P07-RECOVERY-03"] = { { contentId = "FOOD-09", quantity = 2 } },
	["DEV-P07-RECOVERY-04"] = { { contentId = "MAT-01", quantity = 12 }, { contentId = "MAT-03", quantity = 6 } },
}

function LocalStart.dayOneRoamers(value: unknown): number
	if value == nil then return 8 end
	assert(value == 8 or value == 12 or value == 30, "Proto10DayOneRoamers must be 8, 12 or 30")
	return value :: number
end

function LocalStart.defenseProfile(value: unknown): ({ [string]: string }?, number?)
	if value == nil then return nil, nil end
	assert(value == "WRENCH" or value == "WRENCH_6", "Proto10DefenseProfile must be WRENCH or WRENCH_6")
	return { ["S01-BL05-CONTAINER-03"] = "TOOL-07" }, if value == "WRENCH_6" then 6 else nil
end

LocalStart.supplies = supplies
LocalStart.recoveryPoints = table.freeze({
	["DEV-P07-RECOVERY-02"] = { -14, 87 },
	["DEV-P07-RECOVERY-03"] = { 10, 87 },
	["DEV-P07-RECOVERY-04"] = { -18, 73 },
})
-- The three 8-wood nodes and 12 loose wood cover the three existing day-one builds.
LocalStart.additionalWood = table.freeze({
	["S01-WOOD-02"] = { -44, 106 },
	["S01-WOOD-03"] = { -24, 116 },
})

return table.freeze(LocalStart)
