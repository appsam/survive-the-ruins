--!strict
-- Accepted commands start gestures; hits, depletion, repair and power use replicated state.
local commands = {
    ["Combat.Reload"] = "reload", ["Inventory.SetQuickslot"] = "equip",
    ["Inventory.SelectQuickslot"] = "slot_tick", ["Inventory.Equip"] = "equip", ["Inventory.Unequip"] = "equip",
    ["Inventory.Drop"] = "drop", ["Inventory.Move"] = "stow", ["Loot.Open"] = "rummage",
    ["Loot.Take"] = "pickup", ["Loot.TakeAll"] = "pickup", ["Craft.Start"] = "craft_start",
    ["Craft.StartRepair"] = "craft_start", ["Craft.Claim"] = "craft_claim", ["Craft.Cancel"] = "craft_cancel",
    ["Craft.Instant"] = "craft_claim", ["Build.PlaceDirect"] = "build_ready", ["Build.PlaceItem"] = "build_ready",
    ["Facility.TransferFuel"] = "fuel", ["Robot.Place"] = "robot_place", ["Robot.Configure"] = "robot_config",
    ["Robot.Start"] = "robot_start", ["Robot.Stop"] = "robot_stop", ["Robot.TakeCargo"] = "cargo",
} :: {[string]: string}
local strikes: {[string]: string} = {WOOD="wood_cut", STONE="stone_chip", SCRAP="scrap_strike", ORE="ore_chip"}

local function command(name: string, payload: {[string]: unknown}, ok: boolean, code: string, ranged: boolean?): string?
    if name == "Action.End" or name == "Action.KeepAlive" then return nil end
    if not ok then
        if code == "STALE_SESSION" or code == "STALE_RUN" or code == "STALE_REQUEST" then return nil end
        return "ui_error"
    end
    if name == "Action.Begin" then
        if payload.intent == "ATTACK" then return if ranged then "ranged" else "melee" end
        if payload.intent == "HARVEST" and type(payload.targetId) == "string" then
            local material = string.match(payload.targetId, "%-([A-Z]+)%-%d+$")
            return if material then strikes[material] else nil
        end
        if payload.intent == "REPAIR" then return "repair" end
    end
    return commands[name]
end

local function activity(before: string?, after: string?): string?
    if not before or not after or before == after then return nil end
    if after == "CHARGING" then return "charge_start" end
    if before == "CHARGING" then return "charge_end" end
    if after == "WORKING" then return "drill" end
    if after == "MOVING" or after == "RETURN_CHARGE" or after == "DELIVERING" then return "tread" end
    return nil
end

return table.freeze({command=command, activity=activity})
