"""Build an unpublished mixed-economy Place with the proposed R21 host ports."""

import argparse
import runpy
from pathlib import Path
from xml.etree import ElementTree as ET

HERE = Path(__file__).resolve().parent
T2 = runpy.run_path(str(HERE.parent / "proto10" / "build_t2_fixture.py"))
CHARGE = runpy.run_path(str(HERE.parent / "proto10_charge" / "build_fixture.py"))
named, source = CHARGE["named"], CHARGE["source"]


def replace(node, old, new):
    assert node.text.count(old) == 1, old
    node.text = node.text.replace(old, new)


def build(rojo_place, output, profile):
    T2["build"](rojo_place, output)
    tree = ET.parse(output)
    server = named(tree.find("Item[@class='ServerScriptService']"), "Server")
    main = source(named(server, "Main"))
    vertical = source(named(named(server, "bootstrap"), "VerticalWorld"))
    if profile:
        queue = source(named(named(server, "simulation"), "PathQueue"))
        world = source(named(named(server, "services"), "WorldService"))
        replace(queue, "export type Compute = (Point, Point, Complete)",
                'export type Profile = "ROBOT_WALK"\nexport type Compute = (Point, Point, Complete, Profile?)')
        replace(queue, "target: Point, isCurrent: () -> boolean): boolean",
                "target: Point, isCurrent: () -> boolean, profile: Profile?): boolean")
        replace(queue, "pcall(compute, start, goal, finish)", "pcall(compute, start, goal, finish, profile)")
        replace(world, "to: SpatialIndex.Point, validate: PathValidator\n",
                "to: SpatialIndex.Point, validate: PathValidator, profile: PathQueue.Profile?\n")
        replace(world, "and activeError(current) == nil and state.revision() == revision\n\t\tend)",
                "and activeError(current) == nil and state.revision() == revision\n\t\tend, profile)")
        replace(main, "done: PathQueue.Complete): PathQueue.Cancel",
                "done: PathQueue.Complete, profile: PathQueue.Profile?): PathQueue.Cancel")
        replace(main, "local computed = PathfindingService:CreatePath()", """local computed = if profile == "ROBOT_WALK"
				then PathfindingService:CreatePath({ AgentCanJump = false })
				else PathfindingService:CreatePath()""")
        replace(main, "y = if waypoint.Action == Enum.PathWaypointAction.Jump then position.Y else math.max(position.Y, 3)",
                'y = if profile == "ROBOT_WALK" then position.Y + 3\n'
                "\t\t\t\t\t\telseif waypoint.Action == Enum.PathWaypointAction.Jump then position.Y else math.max(position.Y, 3)")
        replace(vertical, "newId = newId, player = player, storage = storage,", """newId = newId, player = player, storage = storage,
		requestWalkPath = function(context, id, from, to, validate)
			return world.requestScopedPath(context, id, from, to, validate, "ROBOT_WALK")
		end,""")

    # Test-only probes observe the same geometry and each successful Power commit.
    replace(main, "clock = fixtureClock,", "clock = fixtureClock, sweep = geometry.sweep, terrainVersion = geometry.terrainVersion,")
    replace(vertical, "local powerSupply: Power.Supply? = nil", """local fixture = require("../EngineFixture")
	local powerSupply: Power.Supply? = nil""")
    replace(vertical, "if not world.commit(context, batch) then break end\n\t\t\tpowerSupply = supplied",
            """local observe = fixture.beforePower(world, supplied)
			if not world.commit(context, batch) then break end
			if observe then observe() end
			powerSupply = supplied""")
    engine = source(named(server, "EngineFixture"))
    replace(engine, "read revive: ({ number }) -> { number }?,", """read revive: ({ number }) -> { number }?,
	read sweep: (RobotPoint, RobotPoint, boolean) -> boolean, read terrainVersion: () -> number,""")
    replace(engine, "local Field = {}", """local Field = {}
type RobotPoint = { read x: number, read y: number, read z: number }
""" + (HERE / "PowerTrace.luau").read_text())
    start = engine.text.index("\tlocal function economy()")
    end = engine.text.index("\tlocal function expansion()", start)
    engine.text = engine.text[:start] + (HERE / "Economy.luau").read_text() + "\n" + engine.text[end:]
    replace(engine, "economy = economy,", """["r21-economy-1x"] = function() economy(1) end,
		["r21-economy-5x"] = function() economy(5) end,
		["r21-saved-exit"] = function() economy(1, true) end,""")
    replace(engine, "if operation == \"read\" then return snapshot() end", """if operation == "read" then return snapshot() end
		if operation == "trace" then return lastTrace end""")
    tree.write(output, encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--without-profile-overlay", action="store_true")
    args = parser.parse_args()
    build(args.source, args.destination, not args.without_profile_overlay)
