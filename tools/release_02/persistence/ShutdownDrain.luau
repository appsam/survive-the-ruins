--!strict
-- One drain per binding. Timers use monotonic milliseconds; leases keep using server Unix time.
local Session = require("../bootstrap/ServerSession")
local ShutdownDrain = {}
ShutdownDrain.BUDGET_MS = 8000

export type Report = {
	read status: string, read cause: string, read elapsedMs: number, read polls: number,
	read revision: number, read operation: string, read updates: number,
	read inFlight: boolean, read dirty: boolean,
}

function ShutdownDrain.new(controller: Session.Controller, now: () -> number,
	waitMs: (number) -> (), spawnWorker: (() -> ()) -> ())
	local startedAt, cutoff = 0, 0
	local started = false
	local report: Report? = nil
	local polls = 0
	local last = "NOT_STARTED"

	local function remaining(): number
		return math.max(0, cutoff - now())
	end

	local function finish(saved: boolean, cause: string)
		if report then return end
		local snapshot = controller.shutdownState()
		report = table.freeze({
			status = if saved then "LEASE_RELEASED" else "SAVE_UNCONFIRMED",
			cause = cause, elapsedMs = now() - startedAt, polls = polls,
			revision = snapshot.revision, operation = snapshot.operation, updates = snapshot.updates,
			inFlight = snapshot.inFlight, dirty = snapshot.dirty,
		})
		if not saved then controller.expireShutdown() end
	end

	local function worker()
		while not report and remaining() > 0 do
			polls += 1
			last = "IN_FLIGHT"
			local saved, failure = controller.close()
			if report then return end
			if remaining() <= 0 then break end
			if saved then
				if saved.meta.lease.expiresAtUnixMs ~= 0 then
					finish(false, "LEASE_STILL_HELD")
					return
				end
				finish(true, "CONFIRMED")
				return
			end
			last = failure or "NOT_READY"
			if last ~= "BUSY" and last ~= "UNAVAILABLE" and last ~= "RETRY_PENDING" then
				finish(false, last)
				return
			end
			waitMs(math.min(50, remaining()))
		end
		finish(false, "TIMEOUT_" .. last)
	end

	-- PlayerRemoving and BindToClose can overlap. A joiner can only shorten the deadline.
	local function run(serverDeadlineMs: number?): (Report, boolean)
		local owner = not started
		if owner then
			started = true
			startedAt = now()
			cutoff = startedAt + ShutdownDrain.BUDGET_MS
		end
		if serverDeadlineMs then cutoff = math.min(cutoff, serverDeadlineMs) end
		if owner then
			controller.beginShutdown(remaining, now)
			local launched = pcall(spawnWorker, function()
				if not pcall(worker) then finish(false, "WORKER_ERROR") end
			end)
			if not launched then finish(false, "DISPATCH_ERROR") end
		end
		-- An update can yield indefinitely. Only the worker calls close(), and a timed-out
		-- writer is fenced before the binding can be reused. A late ACK cannot flip this result.
		while not report and remaining() > 0 do
			waitMs(math.min(50, remaining()))
		end
		if not report then finish(false, "TIMEOUT_" .. last) end
		return assert(report), owner
	end

	return table.freeze({run = run})
end

export type Drain = typeof(ShutdownDrain.new(nil :: never, nil :: never, nil :: never, nil :: never))
return table.freeze(ShutdownDrain)
