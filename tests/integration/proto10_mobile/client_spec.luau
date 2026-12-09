--!strict

local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local ClientCommands = require("@game/StarterPlayer/StarterPlayerScripts/Client/ClientCommands")

local full = Protocol.fullSync("mobile-session", "mobile-run", 1, {
	status = "ACTIVE",
	activeTimeMs = 0,
	day = 1,
	player = { hp = 55, hunger = 65, selectedSlot = 1 },
})
local last: ClientCommands.Request? = nil
local feedback: { string } = {}
local clock = 0
local function now()
	return clock
end
local commands = ClientCommands.new(function()
	return full
end, function(request)
	last = request
end, function(code)
	table.insert(feedback, code)
end, now)
local hold = ClientCommands.hold(commands, now)

local function receive(command: string, code: Protocol.Code, token: string?)
	local request = assert(last)
	assert(request.command == command, request.command)
	last = nil
	assert(commands.receive({
		v = Protocol.VERSION,
		seq = request.seq,
		sessionNonce = full.sessionNonce,
		runId = full.runId,
		code = code,
		ok = code == "OK",
		result = if token then { actionToken = token } else nil,
	}))
end

hold.begin("USE", nil, "food-id")
receive("Action.Begin", "OK", "food-token")
clock = 0.5
hold.tick()
receive("Action.KeepAlive", "INVALID_TARGET")
hold.release()
assert(last == nil and #feedback == 1 and feedback[1] == "OK")

hold.begin("USE", nil, "medicine-id")
receive("Action.Begin", "OK", "medicine-token")
hold.release()
receive("Action.End", "INVALID_TARGET")
assert(#feedback == 2 and feedback[2] == "OK")

hold.begin("USE", nil, "missing-item")
receive("Action.Begin", "INVALID_TARGET")
assert(#feedback == 3 and feedback[3] == "INVALID_TARGET")

hold.begin("ATTACK")
receive("Action.Begin", "OK", "attack-token")
clock = 1
hold.tick()
receive("Action.KeepAlive", "INVALID_TARGET")
assert(#feedback == 5 and feedback[5] == "INVALID_TARGET")
receive("Action.End", "OK")

hold.begin("USE", nil, "food-id")
receive("Action.Begin", "OK", "stale-use-token")
hold.release()
receive("Action.End", "STALE_RUN")
assert(#feedback == 7 and feedback[7] == "STALE_RUN")

print("PASS mobile consumable release feedback")
