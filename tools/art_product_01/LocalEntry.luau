--!strict
-- This entry is linked only into the unpublished owner review file.
local run = game:GetService("RunService")
local players = game:GetService("Players")
local owner = players.LocalPlayer
local function off(reason: string)
    script:SetAttribute("Status",reason)
    return table.freeze({enabled=false,reason=reason})
end
if not run:IsStudio() or not run:IsClient() or game.GameId~=0 or game.PlaceId~=0 then
    return off("NOT_LOCAL")
end
if not owner or owner.UserId~=11384580889 or #players:GetPlayers()~=1 then
    return off("NOT_OWNER_SOLO")
end
local book = require("./Registry")
local rules = require("./Scope")
local context,problem = rules.localReview(book,require("./SourceHashes"))
if not context then return off(problem or "SCOPE") end
local native = require("./Runtime").new(context,game:GetService("ReplicatedStorage"):WaitForChild("PilotTemplates",6),
    require("./ImageFetch"),6)
local join = players.PlayerAdded:Connect(function(other)
    if other~=owner then
        native.close()
        script:SetAttribute("Status","SESSION_CLOSED")
    end
end)
script.Destroying:Once(function() join:Disconnect(); native.close() end)
script:SetAttribute("Status","LOCAL_OWNER_NATIVE")
return native
