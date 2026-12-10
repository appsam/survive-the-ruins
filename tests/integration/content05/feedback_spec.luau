--!strict
local route = require("../../../src/client/feedback/CueRouting")
local command, activity = route.command, route.activity

assert(command("Action.Begin", {intent="ATTACK"}, true, "OK", false) == "melee")
assert(command("Action.Begin", {intent="ATTACK"}, true, "OK", true) == "ranged")
assert(command("Action.Begin", {intent="HARVEST", targetId="S01-WOOD-01"}, true, "OK") == "wood_cut")
assert(command("Action.Begin", {intent="HARVEST", targetId="S01-ORE-01"}, true, "OK") == "ore_chip")
assert(command("Action.Begin", {intent="HARVEST", targetId="unknown"}, true, "OK") == nil)
assert(command("Craft.Claim", {}, true, "OK") == "craft_claim")
assert(command("Craft.Claim", {}, false, "INVALID_STATE") == "ui_error")
assert(command("Build.PlaceItem", {}, true, "OK") == "build_ready")
assert(command("Facility.SetLight", {}, true, "OK") == nil)
assert(command("Robot.RequestCharge", {}, true, "OK") == nil)
for _, stale in {"STALE_SESSION","STALE_RUN","STALE_REQUEST"} do
    assert(command("Inventory.Equip", {}, false, stale) == nil)
end
for _, msg in {"Action.End","Action.KeepAlive"} do
    assert(command(msg, {}, true, "OK") == nil)
    assert(command(msg, {}, false, "INVALID_STATE") == nil)
end
assert(activity(nil,"CHARGING") == nil)
assert(activity("WORKING","WORKING") == nil)
assert(activity("IDLE","WORKING") == "drill")
assert(activity("RETURN_CHARGE","CHARGING") == "charge_start")
assert(activity("CHARGING","IDLE") == "charge_end")
print("PASS accepted gestures, stale/denied results, actual robot transitions")
