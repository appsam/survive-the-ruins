"""Add CONTENT-03 probes to an unpublished R21 economy place."""
import argparse
import runpy
from pathlib import Path
from xml.etree import ElementTree as ET

HERE = Path(__file__).resolve().parent
mixed = runpy.run_path(str(HERE.parent / "proto10_mixed_charge" / "build_fixture.py"))
named, source, replace = (mixed[key] for key in ("named", "source", "replace"))


def build(product, destination):
    mixed["build"](product, destination, False)
    tree = ET.parse(destination)
    server = named(tree.find("Item[@class='ServerScriptService']"), "Server")
    engine = source(named(server, "EngineFixture"))
    vertical = source(named(named(server, "bootstrap"), "VerticalWorld"))
    replace(vertical, "newId = newId, player = player, storage = storage,", """newId = newId, player = player, storage = storage,
		producers = function(read, kind, content)
			local result: { Robot.Node } = {}
			for _, id in Building.ids(read) do
				local f = Building.read(read, id)
				if not f or f.definitionId ~= kind or f.hp <= 0 or not open(facilityPoint(f)) then continue end
				local buffer = resource.readProduction(read, id)
				if not buffer then continue end
				local slot, pickup = math.huge, nil :: Robot.Pickup?
				for index, ref in buffer.orderedSlotItemRefs do
					local item = Inventory.readItem(read, ref)
					if item and item.contentId == content and index < slot then
						slot, pickup = index, { itemId = ref, quantity = item.quantity }
					end
				end
				if pickup then
					table.insert(result, { id = id, contentId = content, generation = f.productionCycle or 1,
						point = { x = f.x, y = f.y, z = f.z + f.depth * gridStuds / 2 + 1.5 }, remainder = pickup })
				end
			end
			return result
		end,""")
    replace(vertical, 'return if id == "A" then map.barrier else nil end', '''if id == "B" and workspace:FindFirstChild("Content03BarrierB") then
			return { point = { x = 0, y = 3, z = 61.1 }, workPoints = { { x = 0, y = 3, z = 63 }, { x = 2, y = 3, z = 63 } } }
		end
		return if id == "A" then map.barrier else nil end''')
    replace(vertical, "local death, operation = enemy.step(context)", '''local wall = workspace:FindFirstChild("Content03BarrierB")
		if wall and wall:IsA("BasePart") and world.region("B").status == "OPEN" then wall.CanCollide = false end
		local death, operation = enemy.step(context)''')
    replace(engine, 'index = 1, waypoints = {},', 'index = 1, waypoints = { { point = { x = -8, y = 5, z = 116 }, jump = true } },')
    replace(engine, "local beforeContext, beforeEnergy", "local legacy = assert(current(worker).route)\n\t\tassert(legacy.waypoints[1].jump)\n\t\treport(\"CONTENT03-legacy-route\", { count = #legacy.waypoints, firstJump = legacy.waypoints[1].jump })\n\t\tlocal beforeContext, beforeEnergy")
    replace(engine, "local oldRoute = assert(current(worker).route)", '''waitFor(function()
			local route = current(worker).route
			return route ~= nil and #route.waypoints == 0
		end, "old jumping route did not clear")
		local oldRoute = assert(current(worker).route)''')
    replace(vertical, 'local taskPlan = robot.planStep(context, id)', '''local started = os.clock()
			local taskPlan = robot.planStep(context, id)
			fixture.recordStep(os.clock() - started)''')
    replace(vertical, "if taskPlan then world.commit(context, taskPlan) end",
            "if taskPlan and world.commit(context, taskPlan) then fixture.afterRobotStep(id) end")
    replace(engine, "local Field = {}", """local Field = {}
local cargoObserver: ((string) -> ())? = nil
function Field.afterRobotStep(id: string)
	if cargoObserver then cargoObserver(id) end
end
local samples: { number } = {}
function Field.recordStep(seconds: number)
	if #samples < 100000 then table.insert(samples, seconds * 1000) end
end""")
    replace(engine, "local function economy(rate: number, verifySavedExit: boolean?)",
            "local function economy(rate: number, verifySavedExit: boolean?, workerType: string?, guardType: string?)")
    replace(engine, 'robot("BOT-01", -24, 103)', 'robot(workerType or "BOT-01", -24, 103)')
    replace(engine, 'robot("BOT-03", -14, 96)', 'robot(guardType or "BOT-03", -14, 96)')
    replace(engine, '{ [worker] = 100, [guard] = 150 }',
            '{ [worker] = if workerType == "BOT-02" then 200 elseif workerType == "BOT-05" then 400 else 100,'
            ' [guard] = if guardType == "BOT-06" then 300 else 150 }')
    replace(engine, "local cases = {", (HERE / "Fleet.luau").read_text() + (HERE / "Logistics.luau").read_text() + """
	local cases = { r22Harvest = function() logistics(false) end, r22Collect = function() logistics(true) end, fleet = fleet, followLoad = followLoad, barrierB = barrierB, heavy = function() economy(5, false, "BOT-05", "BOT-06") end,
		ranged = function() economy(5, false, "BOT-02", "BOT-04") end, """)
    tree.write(destination, encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("product", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    build(args.product, args.destination)
