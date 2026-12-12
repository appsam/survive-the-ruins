-- Run only in the Server DataModel of the owner's unpublished DEV Play session.
local rs = game:GetService("RunService")
assert(rs:IsStudio() and rs:IsServer() and rs:IsRunning(), "DEV Studio Play only")
assert(game.GameId == 10785089729 and game.PlaceId == 134180887388155, "Wrong target")
assert(game.CreatorType == Enum.CreatorType.User and (game.CreatorId == 11384580889
    or (game.CreatorId == 0 and game.PlaceVersion == 0)), "Unexpected creator")
assert(game:GetService("StudioService"):GetUserId() == 11384580889)
local players = game:GetService("Players"):GetPlayers()
assert(#players == 1 and players[1].UserId == 11384580889, "Owner only")
local storage = game:GetService("ReplicatedStorage")
assert(not storage:FindFirstChild("ArtPilot04") and not storage:FindFirstChild("PilotTemplates"))
local sources = {
--@SOURCES
}
local folder = Instance.new("Folder")
folder.Name = "ArtPilot04"
for name, src in sources do
    local m = Instance.new("ModuleScript")
    m.Name = name
    m.Source = src
    m.Parent = folder
end
local prepare = (function()
--@IMPORT
end)()
local before = workspace:GetDescendants()
local started = os.clock()
local stats = prepare(require(folder.Registry), require(folder.PilotBindings))
folder.Parent = storage
stats.creatorId = game.CreatorId
stats.version = game.PlaceVersion
stats.elapsedMs = math.round((os.clock() - started)*1000)
stats.worldBefore = #before
stats.worldAfter = #workspace:GetDescendants()
stats.modules = #folder:GetChildren()
return stats
