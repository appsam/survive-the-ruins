--!strict

local Ids = require("@game/ReplicatedStorage/Shared/types/Ids")
local State = require("@game/ReplicatedStorage/Shared/types/State")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

local Regions = {}
local MAX_MS = 9007199254740991

export type Definition = { read barrierHP: number, read requiredGrade: number }
export type Rules = {
	read A: Definition, read B: Definition,
	read regenDelayMs: number, read regenIntervalMs: number, read firstRegenAfterMs: number,
	read regenMaxHpRatio: number,
}
export type Region = {
	read id: Ids.RegionId, read status: State.BarrierStatus, read hp: number?, read maxHp: number?,
	read requiredGrade: number?, read nextAtMs: number?, read firstHealAtMs: number?,
}
export type Records = { [Ids.RegionId]: Region }

function Regions.initial(rules: Rules): Records
	assert(Value.integer(rules.regenDelayMs, 1, MAX_MS))
	assert(Value.integer(rules.regenIntervalMs, 1, MAX_MS))
	assert(Value.integer(rules.firstRegenAfterMs, rules.regenDelayMs, MAX_MS))
	assert(rules.regenMaxHpRatio > 0 and rules.regenMaxHpRatio <= 1)
	for _, definition in { rules.A, rules.B } do
		assert(Value.integer(definition.barrierHP, 1, MAX_MS))
		assert(Value.integer(definition.requiredGrade, 1, MAX_MS))
		assert(math.floor(definition.barrierHP * rules.regenMaxHpRatio) > 0)
	end
	return {
		S = { id = "S", status = "OPEN" },
		A = { id = "A", status = "LOCKED", hp = rules.A.barrierHP, maxHp = rules.A.barrierHP,
			requiredGrade = rules.A.requiredGrade },
		B = { id = "B", status = "LOCKED", hp = rules.B.barrierHP, maxHp = rules.B.barrierHP,
			requiredGrade = rules.B.requiredGrade },
		C = { id = "C", status = "LOCKED" },
		D = { id = "D", status = "LOCKED" },
	}
end

-- The caller supplies server-validated damage; this transition owns barrier HP.
function Regions.hit(region: Region, amount: number, grade: number, activeMs: number, rules: Rules): Region?
	if region.status == "OPEN" or region.hp == nil or region.requiredGrade == nil
		or not Value.integer(grade, region.requiredGrade, MAX_MS) or not Value.integer(amount, 1, MAX_MS)
		or activeMs > MAX_MS - rules.firstRegenAfterMs then
		return nil
	end
	local hp = math.max(region.hp - amount, 0)
	return {
		id = region.id, hp = hp, maxHp = region.maxHp, requiredGrade = region.requiredGrade,
		status = if hp == 0 then "OPEN" else "WORKING",
		nextAtMs = if hp == 0 then nil else activeMs + rules.regenDelayMs,
		firstHealAtMs = if hp == 0 then nil else activeMs + rules.firstRegenAfterMs,
	}
end

function Regions.advance(region: Region, activeMs: number, rules: Rules): Region?
	local due, hp, maxHp, firstHeal = region.nextAtMs, region.hp, region.maxHp, region.firstHealAtMs
	if due == nil or due > activeMs or hp == nil or maxHp == nil or firstHeal == nil or region.status == "OPEN" then
		return nil
	end
	if activeMs < firstHeal then
		return {
			id = region.id, hp = hp, maxHp = maxHp, requiredGrade = region.requiredGrade,
			status = "REGEN_DELAY", firstHealAtMs = firstHeal, nextAtMs = firstHeal,
		}
	end

	local firstDue = math.max(firstHeal, due)
	local intervals = math.floor((activeMs - firstDue) / rules.regenIntervalMs) + 1
	local nextHp = math.min(maxHp, hp + intervals * math.floor(maxHp * rules.regenMaxHpRatio))
	local nextAt = firstDue + intervals * rules.regenIntervalMs
	local recovered = nextHp == maxHp
	return {
		id = region.id, hp = nextHp, maxHp = maxHp, requiredGrade = region.requiredGrade,
		status = if recovered then "LOCKED" else "REGEN",
		firstHealAtMs = if recovered then nil else firstHeal,
		nextAtMs = if recovered or nextAt > MAX_MS then nil else nextAt,
	}
end

return table.freeze(Regions)
