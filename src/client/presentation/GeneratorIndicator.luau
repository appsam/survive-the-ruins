--!strict
local View = require("@game/ReplicatedStorage/Shared/protocols/GameplayView")
type Power = {windowStartMs: number, windowEndMs: number, meters: {View.Meter}}

local active: {[string]: boolean} = {}
type Listener = (boolean) -> ()
local listeners: {[string]: Listener} = {}

local function update(power: Power?)
    local nextActive: {[string]: boolean} = {}
    if power then
        for _, meter in power.meters do
            if meter.definitionId == "FAC-17" and meter.generationStatus == "RUNNING" then
                nextActive[meter.facilityId] = true
            end
        end
    end
    for id, listener in listeners do
        if active[id] ~= nextActive[id] then listener(nextActive[id] == true) end
    end
    active = nextActive
end

local function bind(id: string, listener: Listener): () -> ()
    listeners[id] = listener
    listener(active[id] == true)
    return function()
        if listeners[id] == listener then listeners[id] = nil end
    end
end

return table.freeze({update = update, bind = bind})
