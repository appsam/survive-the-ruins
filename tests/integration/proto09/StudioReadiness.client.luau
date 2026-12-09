--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")

assert(RunService:IsStudio() and game.GameId == 0 and game.PlaceId == 0)
local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("CoreRemotes")
local sync = remotes:WaitForChild("StateSync") :: RemoteEvent
local command = remotes:WaitForChild("Command") :: RemoteEvent
local result = remotes:WaitForChild("CommandResult") :: RemoteEvent
local view = workspace:WaitForChild("WorldView")
local latest: Protocol.FullSync? = nil
local response: Protocol.CommandResult? = nil
sync.OnClientEvent:Connect(function(packet: Protocol.SyncMessage)
	if packet.kind == "SESSION" then latest = packet.snapshot
	elseif packet.kind == "FULL" then latest = packet end
end)
result.OnClientEvent:Connect(function(reply: Protocol.CommandResult) response = reply end)

local function waitFor(predicate: () -> boolean, label: string)
	local deadline = os.clock() + 16
	repeat
		if predicate() then return end
		task.wait(0.05)
	until os.clock() >= deadline
	error(label)
end

local function send(seq: number, snapshot: Protocol.FullSync, name: string, payload: { [string]: string })
	response = nil
	command:FireServer({
		v = Protocol.VERSION, seq = seq, runId = snapshot.runId, sessionNonce = snapshot.sessionNonce,
		command = name, payload = payload,
	})
	waitFor(function() return response ~= nil end, name .. " response missing")
	return assert(response)
end

sync:FireServer()
waitFor(function()
	local snapshot = latest
	return snapshot ~= nil and snapshot.fullSnapshot.runStatus == "DEAD_PENDING"
end, "fixture lethal damage was not triggered")
local dead = assert(latest)
local death = assert(dead.fullSnapshot.death)
assert(send(101, dead, "Payment.RequestRevive", { deathId = death.id }).ok)
waitFor(function()
	local snapshot = latest
	local offer = if snapshot then snapshot.fullSnapshot.death else nil
	return offer ~= nil and #offer.rights == 1
end, "confirmed mock right missing")
local right = assert(assert(assert(latest).fullSnapshot.death).rights[1])
assert(send(102, dead, "Payment.UseRevive", { deathId = death.id, reviveRightId = right.id }).ok)
waitFor(function() return view:GetAttribute("Phase") == "LOADING" end, "no preparation barrier")
local activeSeconds = view:GetAttribute("ActiveSeconds")
local before = os.clock()
local blocked = send(103, dead, "Sync.Request", {})
assert(not blocked.ok and blocked.code == "NOT_READY")
task.wait(5.2)
assert(view:GetAttribute("Phase") == "LOADING" and view:GetAttribute("ActiveSeconds") == activeSeconds)
assert(assert(latest).sessionNonce == dead.sessionNonce)
local oldCharacter = player.Character
if oldCharacter then
	local humanoid = oldCharacter:FindFirstChildOfClass("Humanoid")
	assert(not humanoid or humanoid.WalkSpeed == 0)
end
waitFor(function()
	local snapshot = latest
	return view:GetAttribute("Phase") == "ACTIVE" and snapshot ~= nil and snapshot.sessionNonce ~= dead.sessionNonce
end, "ready character did not activate")
local revived = assert(latest)
local humanoid = assert(assert(player.Character):FindFirstChildOfClass("Humanoid"))
assert(os.clock() - before >= 5.2 and humanoid.Health == 100 and revived.fullSnapshot.hp == 100)
assert(revived.runId == dead.runId and revived.fullSnapshot.activeTimeMs == dead.fullSnapshot.activeTimeMs)
print("[R18 STUDIO PASS] Failed first preparation, delayed native readiness, blocked commands, frozen active time and authority-checked ACTIVE")
