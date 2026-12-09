--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ClientState = require("./ClientState")

assert(game.GameId == 0 and game.PlaceId == 0)
local deadline = os.clock() + 12
repeat
	local state = ClientState.read()
	if state and state.fullSnapshot.selectedSlot == 2 then break end
	task.wait()
until os.clock() >= deadline
local initial = assert(ClientState.read(), "owner recovery did not deliver an initial snapshot")
assert(initial.fullSnapshot.selectedSlot == 2 and initial.fullSnapshot.runStatus == "ACTIVE")

local view = workspace:WaitForChild("WorldView")
local seconds = view:GetAttribute("ActiveSeconds")
deadline = os.clock() + 3
while view:GetAttribute("ActiveSeconds") == seconds and os.clock() < deadline do task.wait() end
assert(view:GetAttribute("ActiveSeconds") ~= seconds and view:GetAttribute("Phase") == "ACTIVE")
assert(assert(ClientState.read()).stateRevision == initial.stateRevision)
assert(assert(ClientState.read()).fullSnapshot.activeTimeMs == initial.fullSnapshot.activeTimeMs)
print("[R08 STUDIO] missed initial SESSION recovered; live clock advanced at the same revision")

local remotes = ReplicatedStorage:WaitForChild("CoreRemotes")
local reply = remotes:WaitForChild("CommandResult") :: RemoteEvent
local command = remotes:WaitForChild("Command") :: RemoteEvent
local replies, revision = 0, nil :: number?
reply.OnClientEvent:Connect(function(result)
	if result.seq == 2 and result.code == "OK" then
		if revision == nil then revision = result.stateRevision end
		assert(revision == result.stateRevision)
		replies += 1
	end
end)
local move = {
	v = initial.v, runId = initial.runId, sessionNonce = initial.sessionNonce, seq = 2,
	command = "Inventory.SelectQuickslot", payload = { index = 3 },
}
command:FireServer(move)
command:FireServer(move)
deadline = os.clock() + 5
while replies < 2 and os.clock() < deadline do task.wait() end
assert(replies == 2 and assert(ClientState.read()).fullSnapshot.selectedSlot == 3)
print("[R09 STUDIO] live new command and replay both returned the same successful revision")

deadline = os.clock() + 14
while assert(ClientState.read()).sessionNonce == initial.sessionNonce and os.clock() < deadline do task.wait() end
task.wait(0.4)
local replaced = assert(ClientState.read())
assert(replaced.sessionNonce ~= initial.sessionNonce and replaced.runId == initial.runId)
assert(replaced.fullSnapshot.runStatus == "DEAD_PENDING" and replaced.fullSnapshot.hp == 0)
print("[R08 STUDIO] replaced live authority; delayed old SESSION and FULL were discarded")
