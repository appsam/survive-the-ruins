-- Run exactly once in Edit on the newly built, local file. Never publish this copy.
local run = game:GetService("RunService")
assert(run:IsStudio() and not run:IsRunning() and game.GameId==0 and game.PlaceId==0)
assert(game:GetService("StudioService"):GetUserId()==11384580889)
local folder = game.StarterPlayer.StarterPlayerScripts.Client.art.Pilot02
assert(folder.Entry.Source:find("LOCAL_OWNER_NATIVE",1,true))
local book = require(folder.Registry)
assert(require(folder.Scope).localReview(book,require(folder.SourceHashes)))
local prepare = (function()
-- INSERT_TEMPLATE_FILTER
end)()
return game.HttpService:JSONEncode(prepare(book,require(folder.PilotBindings)))
