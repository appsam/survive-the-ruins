--!strict
local Data = require("@game/ServerScriptService/Server/config/RuntimeData")
local World = require("@game/ServerScriptService/Server/services/WorldService")
local Rights = require("@game/ServerScriptService/Server/services/MonetizationService")
local Journal = require("@game/ServerScriptService/Server/state/AccountJournal")
local ChangeSet = require("@game/ServerScriptService/Server/state/ChangeSet")

local w = World.new({
	binding = {worldId="world", runId="run", sessionNonce="nonce", leaseId="lease", leaseEpoch=1, worldOwnerUserId=1},
	rules = Data.rules.world, expansion = Data.rules.expansion, spawn = {x=0,y=3,z=0},
	nowMs = function() return 0 end, computePath = function() return nil end,
})
assert(w.transition(w.context(), "ACTIVE"))
local function commit(plans: {ChangeSet.Plan})
	local batch: ChangeSet.Batch = {expectedRevision=w.revision(), plans=plans}
	assert(w.commit(w.context(), batch))
	assert(not w.commit(w.context(), batch))
end
commit({{owner="Enemy", writes={
	{scope="enemies", key="unit:normal", nextValue={population="ROAM"}},
	{scope="enemies", key="unit:summoned", nextValue={population="ROAM",summoner="boss"}},
	{scope="enemies", key="unit:boss", nextValue={population="BOSS",definitionId="ENEMY-BOSS-A"}},
}}})
commit({{owner="Enemy",writes={
	{scope="enemies",key="unit:normal",expected=w.read("enemies","unit:normal")},
	{scope="enemies",key="unit:summoned",expected=w.read("enemies","unit:summoned")},
	{scope="enemies",key="unit:boss",expected=w.read("enemies","unit:boss")},
}}})
local view = Journal.view(w, Data.rules.world.dayDurationMs)
assert(view.records.lifetimeEnemyKills == 1 and view.milestones["ACH-BOSS-A-1"])
assert(view.milestones["ACH-SURVIVE-1"] and not view.milestones["ACH-BOSS-B-1"])
local count = 0
for _ in view.milestones do count += 1 end
assert(count == 30)
local themePass: string? = nil
for _, pass in Data.products.passes do
	if ((pass.benefit :: unknown) :: {themeId:string?}).themeId == "THEME-01" then themePass = pass.key end
end
assert(select(2,Rights.selectSkin(w,"PLAYER","THEME-01"))=="NOT_OWNER")
local function fresh(): string error("rights evaluation allocated an item") end
local rights = assert((Rights.planPasses(w,{[assert(themePass)]=true},fresh)))
assert(w.commit(w.context(),rights))
assert(w.commit(w.context(),assert((Rights.selectSkin(w,"PLAYER","THEME-01")))))
local cached, failure = Rights.planPasses(w,{},fresh)
assert(not cached and not failure)
assert(Rights.cosmetics(w).equipped.PLAYER=="THEME-01")
print("CONTENT-06: 30 milestones, automated kills, summon exclusion, stale replay, skin entitlement and unavailable lookup passed")
