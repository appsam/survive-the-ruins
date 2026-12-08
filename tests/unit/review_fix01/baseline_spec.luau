--!strict
-- Run only against the review baseline; the assertions capture the observed defects.

local Runtime = require("@game/ServerScriptService/Server/config/RuntimeData")
local World = require("@game/ServerScriptService/Server/services/WorldService")
local Inventory = require("@game/ServerScriptService/Server/services/InventoryService")
local Router = require("@game/ServerScriptService/Server/network/CommandRouter")
local Coordinator = require("@game/ServerScriptService/Server/state/Coordinator")

local origin = { x = 0, y = 0, z = 0 }
local goal = { x = 1, y = 0, z = 0 }
local world = World.new({
	binding = { worldId = "world-review", runId = "run-review", worldOwnerUserId = 11, leaseId = "lease-review",
		leaseEpoch = 1, sessionNonce = "nonce-review" },
	rules = Runtime.rules.world, expansion = Runtime.rules.expansion, spawn = origin,
	nowMs = function() return 0 end, computePath = function() end,
})
assert(world.transition(world.context(), "ACTIVE"))
local serial = 0
local function newId()
	serial += 1
	return "review-item-" .. serial
end
local grantDrill: Inventory.Grant = { kind = "GRANT", to = "bag", contentId = "BOSS-03", quantity = 1 }
local grantHammer: Inventory.Grant = { kind = "GRANT", to = "bag", contentId = "BOSS-04", quantity = 1 }
local created = assert((Inventory.plan(world, { Inventory.openBag(11), grantDrill, grantHammer }, newId)))
assert(world.commit(world.context(), created))
local bag = assert((Inventory.readContainer(world, "bag")))
local drill, hammer = bag.orderedSlotItemRefs[1], bag.orderedSlotItemRefs[2]
for _, item in { drill, hammer } do
	local slot = assert((Inventory.plan(world, { { kind = "QUICKSLOT", index = 1, itemId = item } }, newId)))
	assert(world.commit(world.context(), slot))
	assert(Inventory.activeHand(world) == nil, "baseline unexpectedly equips boss tool")
end
print("R01 reproduced: BOSS-03 and BOSS-04 both resolve to no active hand item.")

local before = world.region("A").hp
local toolChange = assert((Inventory.plan(world, { { kind = "WEAR", itemId = drill, by = 1 } }, newId)))
assert(world.hitBarrier(world.context(), "A", 20, 3))
local committed, conflict = world.commit(world.context(), toolChange)
assert(committed == nil and conflict == "CONFLICT")
assert(world.region("A").hp == (before :: number) - 20 and assert(Inventory.readItem(world, drill)).durability == 400)
print("R02 reproduced: barrier HP changes, then the separate tool change conflicts.")

local store: Coordinator.Store = {
	read = world.read, revision = world.revision,
	matches = function(fence) return fence.runId == "run-review" and fence.leaseEpoch == 1 end,
	commit = function(_fence, batch) return world.commit(world.context(), batch) end,
}
local router = Router.new(store, {
	readContext = function() return world.context() end,
	planners = { ["Inventory.Drop"] = function()
		assert(world.transition(world.context(), "PAUSED_STORAGE"))
		assert(world.transition(world.context(), "ACTIVE"))
		return { kind = "WRITE", batch = { expectedRevision = world.revision(),
			plans = { { owner = "Player", writes = { { scope = "player", key = "review", nextValue = "stale-write" } } } } },
		}
	end },
}, 4)
local reply = router.handle(11, { v = 1, runId = "run-review", sessionNonce = "nonce-review", seq = 1,
	command = "Inventory.Drop", payload = { itemId = drill, quantity = 1 } })
assert(reply.ok and world.read("player", "review") == "stale-write")
print("R03 reproduced: a plan made before pause/resume still commits under the newer context.")

for index = 1, 32 do
	assert(world.requestPath(world.context(), "review-path-" .. index, origin, goal))
end
assert(world.transition(world.context(), "PAUSED_STORAGE"))
assert(world.transition(world.context(), "ACTIVE"))
assert(not world.requestPath(world.context(), "after-resume", origin, goal))
assert(Runtime.rules.ai.spatialCellStuds == 32)
print("R04 reproduced: 32 abandoned computations keep every path slot occupied after resume.")
