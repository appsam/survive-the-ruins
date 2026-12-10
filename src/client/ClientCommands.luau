--!strict

local Protocol = require("@game/ReplicatedStorage/Shared/protocols/Protocol")
local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

export type Payload = { [string]: unknown }
export type Request = Protocol.Header & { command: string, payload: Payload }
type Callback = (Protocol.CommandResult?) -> ()
type Pending = { command: string, payload: Payload, callback: Callback?, deadline: number, quiet: boolean, ignoredCode: Protocol.Code?, silentResult: boolean? }

local function new(
	read: () -> Protocol.FullSync?,
	transmit: (Request) -> (),
	feedback: (string) -> (),
	now: () -> number,
	observed: ((string, Payload, Protocol.CommandResult) -> ())?
)
	local nextSequence = 0
	local pending: { [number]: Pending } = {}

	local function send(
		command: string, payload: Payload, callback: Callback?, quiet: boolean?, ignoredCode: Protocol.Code?, silentResult: boolean?
	): boolean
		local current = read()
		if not current then
			return false
		end
		nextSequence += 1
		pending[nextSequence] = {
			command = command, payload = payload, silentResult = silentResult,
			callback = callback, deadline = now() + 5, quiet = quiet == true, ignoredCode = ignoredCode,
		}
		transmit({
			v = current.v,
			sessionNonce = current.sessionNonce,
			runId = current.runId,
			seq = nextSequence,
			command = command,
			payload = payload,
		})
		return true
	end

	local function receive(result: Protocol.CommandResult): boolean
		local current = read()
		local seq = result.seq
		if
			not current
			or result.v ~= Protocol.VERSION
			or not seq
			or result.sessionNonce ~= current.sessionNonce
			or result.runId ~= current.runId
		then
			return false
		end
		local request = pending[seq]
		if not request then
			return false
		end
		pending[seq] = nil
		if not request.silentResult and result.code ~= request.ignoredCode and (not request.quiet or not result.ok) then
			feedback(result.code)
		end
		if request.callback then
			request.callback(result)
		end
		if observed then
			observed(request.command, request.payload, result)
		end
		return true
	end

	local function tick()
		local time = now()
		for seq, request in pending do
			if time >= request.deadline then
				pending[seq] = nil
				if not request.quiet then
					feedback("TIMEOUT")
				end
				if request.callback then
					request.callback(nil)
				end
			end
		end
	end

	local function reset()
		table.clear(pending)
		nextSequence = 0
	end

	return { send = send, receive = receive, tick = tick, reset = reset }
end

type Commands = typeof(new(nil :: never, nil :: never, nil :: never, nil :: never))
type Action = { held: boolean, token: string?, nextPulse: number, ignoredCode: Protocol.Code? }

local function hold(commands: Commands, now: () -> number)
	local current: Action? = nil

	local function release()
		local action = current
		if action then
			action.held = false
			if action.token then
				commands.send("Action.End", { actionToken = action.token }, nil, true, action.ignoredCode)
				current = nil
			end
		end
	end

	local function begin(intent: Protocol.ActionIntent, targetId: string?, itemId: string?)
		if current then
			return
		end
		-- USE retires its token on the server when the item finishes. A pulse or release can arrive afterward.
		local ignoredCode = if intent == "USE" then "INVALID_TARGET" else nil
		local action: Action = { held = true, token = nil, nextPulse = 0, ignoredCode = ignoredCode }
		current = action
		local payload: Payload = { intent = intent, targetId = if intent == "ATTACK" then nil else targetId, itemId = itemId }
		local sent = commands.send("Action.Begin", payload, function(result)
			if current ~= action then
				return
			end
			local token = if result and result.ok and result.result then result.result.actionToken else nil
			if not token or not Value.isId(token) then
				current = nil
				return
			end
			action.token = token
			if action.held then
				action.nextPulse = now() + 0.5
			else
				release()
			end
		end)
		if not sent then
			current = nil
		end
	end

	local function tick()
		local action = current
		local token = if action then action.token else nil
		if not action or not token or now() < action.nextPulse then
			return
		end
		action.nextPulse = now() + 0.5
		commands.send("Action.KeepAlive", { actionToken = token }, function(result)
			if current == action and (not result or not result.ok) then
				if result and result.code == action.ignoredCode then
					current = nil
				else
					release()
				end
			end
		end, true, action.ignoredCode)
	end

	return {
		begin = begin,
		release = release,
		tick = tick,
		reset = function()
			current = nil
		end,
	}
end

return table.freeze({ new = new, hold = hold })
