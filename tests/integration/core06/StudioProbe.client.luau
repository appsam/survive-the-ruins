--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ClientState = require("./ClientState")

assert(game.GameId == 0 and game.PlaceId == 0)
local deadline = os.clock() + 12
while ClientState.read() == nil and os.clock() < deadline do task.wait() end
local first = assert(ClientState.read(), "actual client never received its initial snapshot")
assert(first.fullSnapshot.hp == 100 and first.fullSnapshot.day == 1 and first.fullSnapshot.runStatus == "ACTIVE")

for _, entry in ReplicatedStorage:GetDescendants() do
	assert(entry.Name ~= "RuntimeData" and entry.Name ~= "SaveService"
		and entry.Name ~= "SaveSchema" and entry.Name ~= "MemoryDataStore")
end
assert(not game:GetService("ServerScriptService"):FindFirstChild("Server"))
local remotes = ReplicatedStorage:WaitForChild("CoreRemotes")
local result = remotes:WaitForChild("CommandResult") :: RemoteEvent
local command = remotes:WaitForChild("Command") :: RemoteEvent
local accepted = false
result.OnClientEvent:Connect(function(reply)
	if reply.seq == 1 and reply.code == "OK" then accepted = true end
end)
command:FireServer({
	v = first.v, runId = first.runId, sessionNonce = first.sessionNonce, seq = 1,
	command = "Inventory.SelectQuickslot", payload = { index = 2 },
})
deadline = os.clock() + 12
while os.clock() < deadline do
	local state = ClientState.read()
	if accepted and state and state.fullSnapshot.selectedSlot == 2 then
		print("[CORE06 STUDIO] actual client full sync, owner RemoteEvent and private-module isolation passed")
		return
	end
	task.wait()
end
error("CORE06 Studio client did not observe command reply and updated snapshot")
