--!strict

local Value = require("@game/ReplicatedStorage/Shared/utils/Value")

local MAX_MS = 9007199254740991
local WorldClock = {}

export type Time = {
	read activeTimeMs: number,
	read day: number,
	read dayElapsedMs: number,
	read period: "DAY" | "NIGHT",
	read periodProgress: number,
}
export type Source = () -> number

function WorldClock.new(daylightMs: number, dayDurationMs: number, initialActiveMs: number, nowMs: Source)
	assert(Value.integer(dayDurationMs, 2, MAX_MS))
	assert(Value.integer(daylightMs, 1, dayDurationMs - 1))
	assert(Value.integer(initialActiveMs, 0, MAX_MS))

	local active = false
	local elapsed = initialActiveMs
	local lastSample = nowMs()
	assert(Value.finite(lastSample) and lastSample >= 0)

	local function sample(now: number, stopDelayMs: number?)
		if not Value.finite(now) or now < lastSample then
			return
		end
		if active then
			elapsed = math.min(elapsed + math.max(0, now - (stopDelayMs or 0) - lastSample), MAX_MS)
		end
		lastSample = now
	end

	local function read(): Time
		local activeTimeMs = math.floor(elapsed)
		local dayElapsedMs = activeTimeMs % dayDurationMs
		local daylight = dayElapsedMs < daylightMs
		return {
			activeTimeMs = activeTimeMs,
			day = math.floor(activeTimeMs / dayDurationMs) + 1,
			dayElapsedMs = dayElapsedMs,
			period = if daylight then "DAY" else "NIGHT",
			periodProgress = if daylight then dayElapsedMs / daylightMs
				else (dayElapsedMs - daylightMs) / (dayDurationMs - daylightMs),
		}
	end

	return table.freeze({
		read = read,
		step = function() sample(nowMs()) end,
		stepAt = function(now: number) sample(now) end,
		stopAtSample = function() active = false end,
		setActive = function(nextActive: boolean, stopDelayMs: number?)
			sample(nowMs(), stopDelayMs)
			active = nextActive
		end,
	})
end

return table.freeze(WorldClock)
