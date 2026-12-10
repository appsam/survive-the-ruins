--!strict

local rights = require("../../../src/client/interface/RecoveryRights")
local function check(expected: string, state: string, revision: number?, phase: string, run: string?, nonce: string?)
	local data = {runId=run or "run", sessionNonce=nonce or "nonce", rightsStatus={state=state, revision=revision}}
	assert(rights.classify(data, "run", "nonce", 4, phase) == expected)
end

assert(rights.classify(nil, "run", "nonce", 4, "DEAD_PENDING") == "PENDING")
check("CONFIRMED", "CONFIRMED", 4, "DEAD_PENDING")
check("PENDING", "CONFIRMED", 3, "DEAD_PENDING")
check("PENDING", "CONFIRMED", 5, "DEAD_PENDING")
check("PENDING", "CONFIRMED", nil, "DEAD_PENDING")
check("PENDING", "PENDING", 4, "DEAD_PENDING")
check("UNAVAILABLE", "UNAVAILABLE", nil, "DEAD_PENDING")
check("PENDING", "UNAVAILABLE", nil, "DEAD_PENDING", "old")
check("PENDING", "CONFIRMED", 4, "DEAD_PENDING", nil, "old")
for _, phase in {"ACTIVE", "LOAD_FAILED", "PAUSED_STORAGE", "SESSION_LOST"} do
	check("PENDING", "CONFIRMED", 4, phase)
end
print("Recovery rights: owner, phase, storage revision and unknown states passed")
