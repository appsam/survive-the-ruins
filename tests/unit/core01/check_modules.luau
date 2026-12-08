--!strict
local runtime = require("../../../src/server/config/RuntimeData")
local public = require("../../../src/shared/definitions/ContentDisplay")

assert(runtime.productionReady == false)
assert(#runtime.productionBlockers > 0)
assert(runtime.rules.ai.distanceTiers[3][1] == runtime.null)
assert(runtime.rules.ai.distanceTiers[3][2] == 2000)
assert(runtime.rules.limits.maxOwnedRobots == runtime.null)
assert(runtime.products.passes[1].prodPlatformId == runtime.null)
assert(runtime.products.passes[1].enabled == false)

local displayed = 0
local publicFields: { [string]: boolean } = { id = true, nameKo = true, category = true, form = true }
for id, item in public.byId do
	assert(item.id == id)
	assert(item.nameKo ~= "")
	local fields = 0
	local shape = (item :: unknown) :: { [string]: unknown }
	for field in shape do
		assert(type(field) == "string" and publicFields[field])
		fields += 1
	end
	assert(fields == 4)
	displayed += 1
end
assert(displayed == 106)
print("Verified public field allowlist, server null preservation and production guard.")
