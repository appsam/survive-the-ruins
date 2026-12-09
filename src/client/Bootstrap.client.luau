--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local ClientState = require("./ClientState")

if not RunService:IsStudio() or game.GameId ~= 0 or game.PlaceId ~= 0 then
	return
end

local sync = ReplicatedStorage:WaitForChild("CoreRemotes"):WaitForChild("StateSync") :: RemoteEvent
sync.OnClientEvent:Connect(function(message: Protocol.SyncMessage)
	if ClientState.receive(message) then
		local snapshot = assert(ClientState.read()).fullSnapshot
		print("[CORE06][LOCAL_FAKE] client sync", snapshot.runStatus, "day", snapshot.day, "hp", snapshot.hp)
	end
end)

-- Subscribe before asking for the current owner snapshot. The player may still be loading.
while ClientState.read() == nil and script:IsDescendantOf(game) do
	sync:FireServer()
	task.wait(1)
end
