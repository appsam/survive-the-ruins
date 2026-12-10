"""Build an unpublished LOCAL comparison place. Never change the source catalog."""
import argparse
from pathlib import Path
from xml.etree import ElementTree as ET

HERE = Path(__file__).resolve().parent


def build(product, target, interval, contact):
    if target.exists() or interval not in (1200, 1500):
        raise ValueError("Choose a new path and an approved interval")
    tree = ET.parse(product)
    def source(name):
        item, = [i for i in tree.iter("Item") if i.findtext("Properties/string[@name='Name']") == name
                 and i.get("class") in {"Script", "ModuleScript"}]
        return item.find("Properties/*[@name='Source']")
    enemy = source("EnemyService")
    anchor = "local interval = def.attackIntervalMs"
    assert enemy.text.count(anchor) == 1
    if interval == 1500:
        enemy.text = enemy.text.replace(anchor, anchor + '\n\tif unit.definitionId == "ENEMY-RUNNER" then interval = 1500 end')
    main = source("Main")
    main.text += "\n" + (HERE / "field_trace.luau").read_text()
    if contact:
        main.text += "\n" + (HERE / "runner_contact.luau").read_text()
        scripts, = [i for i in tree.iter("Item") if i.get("class") == "StarterPlayerScripts"]
        script = ET.SubElement(scripts, "Item", {"class": "LocalScript"})
        props = ET.SubElement(script, "Properties")
        ET.SubElement(props, "string", name="Name").text = "EvasionInput"
        ET.SubElement(props, "ProtectedString", name="Source").text = """
local player = game.Players.LocalPlayer
repeat task.wait() until player:GetAttribute("TrialRetreat")
local controls = require(player.PlayerScripts.PlayerModule):GetControls()
controls:Disable()
local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
local untilTime = os.clock() + 4
repeat humanoid:Move(Vector3.zAxis) task.wait() until os.clock() >= untilTime
humanoid:Move(Vector3.zero)
controls:Enable()
"""
    tree.write(target, encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("product", type=Path)
    parser.add_argument("target", type=Path)
    parser.add_argument("interval", type=int, choices=(1200, 1500))
    parser.add_argument("--contact", action="store_true")
    args = parser.parse_args()
    build(args.product, args.target, args.interval, args.contact)
