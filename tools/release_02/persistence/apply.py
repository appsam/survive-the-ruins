"""Patch only R01's server shutdown wiring in an in-memory rbxlx tree."""
from hashlib import sha256
from pathlib import Path
from xml.etree import ElementTree as ET

HERE = Path(__file__).resolve().parent
BASE = "0638bebccd55fe9c46529f89119bd1df4301dae67af142d5a9ff6be3f82ac043"
SERVER = "ServerScriptService/Server"
SOURCE = "Properties/*[@name='Source']"


def digest(src):
    return sha256(src.encode()).hexdigest()


def child(node, name):
    hits = [it for it in node.findall("Item") if it.findtext("Properties/string[@name='Name']") == name]
    if len(hits) != 1:
        raise ValueError(f"Expected exactly one {name}")
    return hits[0]


def once(data, old, new):
    if data.count(old) != 1:
        raise ValueError(f"Ambiguous or missing shutdown patch anchor: {old[:70]}")
    return data.replace(old, new)


def save(src):
    src = once(src, "\tlocal abandoned = false", """\tlocal abandoned = false
	-- Unix lease checks are unchanged. Shutdown retries use an independent monotonic clock.
	local remainingMs: (() -> number)? = nil
	local monotonicMs: (() -> number)? = nil
	local dueMs, scheduledEndMs, shutdownUpdates = 0, 0, 0
	local function outOfTime(): boolean
		local left = remainingMs
		return left ~= nil and left() <= 0
	end
	local function scheduleCloseRetry()
		local left, clock = remainingMs, monotonicMs
		if left and clock then
			local now, budget = clock(), left()
			scheduledEndMs = now + budget
			dueMs = now + math.min(RETRY_MS[retry], math.max(250, math.floor(budget / 3)))
		end
	end""")
    src = once(src, "\t\tretryAt = nowMs() + RETRY_MS[retry]", """\t\tretryAt = nowMs() + RETRY_MS[retry]
		scheduleCloseRetry()""")
    src = once(src, "\t\tretry, retryAt = 0, 0", "\t\tretry, retryAt, dueMs = 0, 0, 0")
    src = once(src, "\t\tlocal current = health()\n\t\tlocal observer = authorityObserver",
               "\t\tif outOfTime() then status = \"SESSION_LOST\" end\n\t\tlocal current = health()\n\t\tlocal observer = authorityObserver")
    src = once(src, """\t\tif nowMs() < retryAt then
			return nil, "RETRY_PENDING"
		end
		inFlight = true
		local ok, wire""", """\t\tlocal left, clock = remainingMs, monotonicMs
		if left and clock then
			if outOfTime() then return nil, "SESSION_LOST" end
			if clock() < dueMs and clock() + left() + 2 < scheduledEndMs then
				scheduleCloseRetry()
			end
			if clock() < dueMs then return nil, "RETRY_PENDING" end
			shutdownUpdates += 1
		elseif nowMs() < retryAt then
			return nil, "RETRY_PENDING"
		end
		inFlight = true
		local ok, wire""")
    src = once(src, "return if abandoned then nil else transform(attempt, previous, at)",
               "return if abandoned or outOfTime() then nil else transform(attempt, previous, at)")
    src = once(src, "if not committed(attempt, record) then", """-- Revalidate a released lease even after a successful response. Another server
		-- may have acquired a newer epoch while that response was suspended.
		if (remainingMs and attempt.kind == "CLOSE") or not committed(attempt, record) then""")
    src = once(src, "\t\tlocal saved, failure = readFresh()", """\t\tlocal saved, failure = readFresh()
		if abandoned or outOfTime() then
			inFlight = false
			return nil, "SESSION_LOST"
		end""")
    return once(src, "\t\topen = open, stage = stage, tick = tick, submit = submit, close = close,", """\t\tbeginShutdown = function(remaining: () -> number, clock: () -> number)
			assert(remainingMs == nil, "duplicate shutdown owner")
			remainingMs, monotonicMs = remaining, clock
			-- One immediate opportunity even if a normal autosave has a long pending backoff.
			dueMs = 0
		end,
		shutdownState = function()
			local saved, queued = confirmed, pending
			return {
				revision = if saved then saved.meta.storageRevision else 0,
				operation = if queued then queued.kind else "NONE",
				dirty = staged ~= nil or queued ~= nil, inFlight = inFlight,
				updates = shutdownUpdates,
			}
		end,
		open = open, stage = stage, tick = tick, submit = submit, close = close,""")


def session(src):
    src = once(src, "\tlocal started, closing = false, false",
               "\tlocal started, closing = false, false\n\tlocal draining = false")
    src = once(src, "\t\t\twriter.close()\n\t\t\treturn false, \"CLOSED\"",
               "\t\t\tif not draining then writer.close() end\n\t\t\treturn false, \"CLOSED\"")
    src = once(src, "\t\t\tlocal saved, failure = current.tick()\n\t\t\tbindWorld()",
               "\t\t\tlocal saved, failure = current.tick()\n\t\t\tif closing then return nil, \"CLOSED\" end\n\t\t\tbindWorld()")
    src = once(src, "\t\t\tlocal decision = monetization.receive(receipt)",
               "\t\t\tlocal decision = monetization.receive(receipt)\n\t\t\tif closing then return \"NotProcessedYet\" end")
    return once(src, "\t\tclose = function(): (Schema.Record?, Failure?)", """\t\tbeginShutdown = function(remaining: () -> number, clock: () -> number)
			writer.beginShutdown(remaining, clock)
			draining, closing = true, true
			preparation, failedMount, gameplay = nil, nil, nil
		end,
		shutdownState = writer.shutdownState,
		expireShutdown = writer.abandon,
		close = function(): (Schema.Record?, Failure?)""")


def main(src):
    src = once(src, 'local MemoryDataStore = require("./persistence/MemoryDataStore")',
               'local MemoryDataStore = require("./persistence/MemoryDataStore")\nlocal ShutdownDrain = require("./persistence/ShutdownDrain")')
    src = once(src, "type Binding = {", """local function closeClock(): number
	return math.floor(os.clock() * 1000)
end
type Binding = {
	drain: ShutdownDrain.Drain?,""")
    start = src.index("local function close(entry: Binding)")
    end = src.index("\nlocal sessionGeneration = 0", start)
    old = src[start:end]
    if 'local deadline = os.clock() + 8' not in old or 'SAVE_UNCONFIRMED' not in old:
        raise ValueError("Unknown close owner")
    src = once(src, old, (HERE / "main_close.luau").read_text() + "\n")
    src = once(src, "\tif current then close(current) end",
               "\tif current then close(current, closeClock() + ShutdownDrain.BUDGET_MS) end")
    src = once(src, "\t\t\t\tlocal ok, failure = pcall(current.controller.save)",
               "\t\t\t\tif current.closing or binding ~= current then current.saving = false; return end\n\t\t\t\tlocal ok, failure = pcall(current.controller.save)")
    return src


def apply(root):
    server = child(child(root, "ServerScriptService"), "Server")
    folder = child(server, "persistence")
    pre, post, edits = {}, {}, []
    for sub, name, patch, expected in [
        ("services", "SaveService", save, "2dd63a4825fd8c0d7f63bd7facede3323fced60ec2b3fda9ce5c817e40020ea9"),
        ("bootstrap", "ServerSession", session, "dbbd9b7e4b760e224a119761c16f05cd55051dad28008ecb72394f441efc79e7"),
        ("", "Main", main, None),
    ]:
        node = child(child(server, sub) if sub else server, name).find(SOURCE)
        pre[name] = digest(node.text)
        if expected and pre[name] != expected:
            raise ValueError(f"unexpected {name} baseline")
        new = patch(node.text)
        post[name] = digest(new)
        edits.append((node, new))
    if any(i.findtext("Properties/string[@name='Name']") == "ShutdownDrain" for i in folder.findall("Item")):
        raise ValueError("ShutdownDrain already installed")
    ref = "RBX" + sha256(b"STR-RELEASE-02/Server/persistence/ShutdownDrain").hexdigest()[:32].upper()
    if any(i.get("referent") == ref for i in root.iter("Item")):
        raise ValueError("collision on ShutdownDrain referent")
    mod = ET.Element("Item", {"class": "ModuleScript", "referent": ref})
    props = ET.SubElement(mod, "Properties")
    ET.SubElement(props, "string", {"name": "Name"}).text = "ShutdownDrain"
    source = (HERE / "ShutdownDrain.luau").read_text()
    ET.SubElement(props, "ProtectedString", {"name": "Source"}).text = source
    post["ShutdownDrain"] = digest(source)
    for node, new in edits:
        node.text = new
    folder.append(mod)
    return {"before": pre, "after": post, "budgetMs": 8000, "newModule": SERVER + "/persistence/ShutdownDrain"}
