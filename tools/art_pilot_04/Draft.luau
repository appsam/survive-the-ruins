-- For the dedicated blank DEV only. Save and publish are separate Studio operations.
local run = game:GetService("RunService")
assert(run:IsStudio() and not run:IsRunning(), "Edit only")
assert(game.GameId == 10785089729 and game.PlaceId == 134180887388155)
assert(game.CreatorType == Enum.CreatorType.User and game.PlaceVersion == 0 and game.CreatorId == 0)
assert(game:GetService("StudioService"):GetUserId() == 11384580889)
local storage = game:GetService("ReplicatedStorage")
local starter = game:GetService("StarterPlayer").StarterPlayerScripts
assert(#storage:GetChildren()==0 and #starter:GetChildren()==0)
assert(#workspace:GetChildren()==4 and workspace:FindFirstChildOfClass("SpawnLocation"))
for _,name in {"StarterGui","StarterPack","ServerScriptService","ServerStorage","ReplicatedFirst"} do
    assert(#game:GetService(name):GetChildren()==0, "Expected empty DEV")
end
local sources = {
--@SOURCES
}
local prepare = (function()
--@IMPORT
end)()
local folder = Instance.new("Folder")
folder.Name = "ArtPilot04"
for name, src in sources do
    local m = Instance.new("ModuleScript")
    m.Name = name
    m.Source = src
    m.Parent = folder
end
local client = Instance.new("LocalScript")
client.Name = "PrivatePilot04"
client.Source = "--@CLIENT"
local stats = prepare(require(folder.Registry), require(folder.PilotBindings))
folder.Parent = storage
client.Parent = starter
stats.modules = #folder:GetChildren()
stats.client = client.Name
return stats
