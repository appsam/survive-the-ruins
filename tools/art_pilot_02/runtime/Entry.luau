--!strict
local Scope = require("./Scope")
local Registry = require("./Registry")
local files = require("./SourceHashes")
local context, reason = Scope.open(Registry, {
    creatorType=game.CreatorType.Name, creatorId=game.CreatorId,
    gameId=game.GameId, placeId=game.PlaceId,
}, files)
-- LOCAL, unbound places and rejected manifests never instantiate the native host.
return if not context then table.freeze({enabled=false, reason=reason}) else require("./Runtime").new(context, game:GetService("ReplicatedStorage"):FindFirstChild("PilotTemplates"),
    require("./ImageFetch"), 6)
