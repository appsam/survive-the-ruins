--!strict

local Input = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ClientState = require("./ClientState")
local exchange = ReplicatedStorage.Proto08Fixture.Exchange
Input.InputBegan:Connect(function(input, consumed)
	if not consumed and input.KeyCode == Enum.KeyCode.F8 then
		exchange:FireServer("probe-death")
	end
end)
local deadline = os.clock() + 12
while not ClientState.read() and os.clock() < deadline do
	task.wait()
end
local initial = assert(ClientState.read(), "PROTO08 CORE SESSION missing")
assert(initial.fullSnapshot.runStatus == "ACTIVE")
local view = workspace:WaitForChild("WorldView")
local time = view:GetAttribute("ActiveSeconds")
deadline = os.clock() + 4
while view:GetAttribute("ActiveSeconds") == time and os.clock() < deadline do
	task.wait()
end
assert(view:GetAttribute("ActiveSeconds") ~= time)
assert(assert(ClientState.read()).stateRevision == initial.stateRevision)
print("[P08 CORE] initial SESSION and live WorldView advanced independent of snapshot revision")
