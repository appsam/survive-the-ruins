"""Check recorded Studio responses against the associated authority snapshots."""

import json
from pathlib import Path


def accepted(replies, command):
    return [row for row in replies if row["command"] == command and row["ok"]]


def moved(before, after):
    return abs(before["1"] - after["1"]) + abs(before["3"] - after["3"]) > 4


def used_items(before, after):
    assert after["hp"] > before["hp"] and after["hunger"] > before["hunger"]
    for item in ("FOOD-01", "MED-04"):
        assert before["items"][item]["quantity"] == 1 and item not in after["items"]


if __name__ == "__main__":
    recorded = json.loads(Path(__file__).with_name("authority-trace.json").read_text(encoding="utf-8"))
    mobile = recorded["mobile"]
    state, replies = mobile["states"], mobile["replies"]
    away, hit = state["away"], state["hit"]
    assert mobile["client"]["touch"] and mobile["touchScrollPixels"] > 0
    assert away["position"] == hit["position"] and away["facing"] != hit["facing"]
    assert away["target"]["id"] == hit["target"]["id"] and away["target"]["hp"] > hit["target"]["hp"]
    assert away["hand"] == hit["hand"] == "MELEE-02"
    assert away["items"]["MELEE-02"]["durability"] - hit["items"]["MELEE-02"]["durability"] == 1
    attacks = [row for row in replies if row["payload"].get("intent") == "ATTACK"]
    assert [row["code"] for row in attacks] == ["INVALID_TARGET", "OK"]
    assert all("targetId" not in row["payload"] for row in attacks)
    assert accepted(replies, "Loot.Open")[0]["payload"]["lootSiteId"] == "S01-BL03-FLOOR-01"
    used_items(state["consBefore"], state["consAfter"])

    placement = accepted(replies, "Build.PlaceDirect")[0]["payload"]
    facility = state["build"]["facilities"]["1"]
    for field in ("gridX", "gridZ", "rotation"):
        assert placement[field] == facility[field]
    assert mobile["ghost"]["angle"] == facility["rotation"] == 90
    assert facility["definitionId"] == "FAC-01"
    assert state["build"]["items"]["MAT-01"]["quantity"] == 4
    assert "MAT-03" not in state["build"]["items"]

    job = state["craftStart"]["jobs"]["1"]
    start, claim = accepted(replies, "Craft.Start")[0], accepted(replies, "Craft.Claim")[0]
    assert start["payload"]["stationId"] == facility["id"] == claim["payload"]["stationId"]
    assert start["result"]["jobId"] == job["jobId"] == claim["payload"]["jobId"]
    assert job["status"] == "RUNNING" and not state["craftClaim"]["jobs"]
    assert state["craftClaim"]["items"]["MELEE-03"]["quantity"] == claim["result"]["acceptedQuantity"] == 1

    for command in ("Place", "Configure", "Start", "Stop", "RequestCharge"):
        assert accepted(replies, f"Robot.{command}")
    assert state["robotPlace"]["robotLocation"] == "DEPLOYED"
    assert state["robotPlace"]["robot"]["mode"] == "FOLLOW" and "BOT-03" not in state["robotPlace"]["items"]
    assert state["robotStart"]["robot"]["enabled"] and not state["robotStop"]["robot"]["enabled"]
    assert state["robotCharge"]["robot"]["charge"]["requested"]
    assert state["robotCharge"]["robot"]["activity"] == "LOW_ENERGY"

    assert state["deathPrep"]["target"]["damage"] >= state["deathPrep"]["hp"] > 0
    assert state["dead"]["phase"] == "DEAD_PENDING" and state["dead"]["hp"] == 0
    assert accepted(replies, "Run.NewGame")[0]["payload"]["confirmed"]
    reset = state["afterReset"]
    assert reset["run"] != state["dead"]["run"] and reset["phase"] == "ACTIVE" and reset["hp"] == 100
    assert not reset["items"] and not reset["facilities"] and "robot" not in reset
    slots = accepted(replies, "Inventory.SelectQuickslot")[-6:]
    assert slots[0]["seq"] == 1 and slots[0]["payload"]["index"] == state["afterSlot"]["selected"] == 2
    assert [row["payload"]["index"] for row in slots[1:]] == [1, 2, 3, 4, 5]
    assert moved(state["mobileBefore"]["position"], state["mobileAfter"]["position"])

    fixed = recorded["replays"]["fixed"]
    assert fixed["profile"]["touch"]
    used_items(fixed["before"], fixed["after"])
    assert sum(row["command"] == "Action.KeepAlive" and row["code"] == "INVALID_TARGET"
               for row in fixed["replies"]) == 2
    notices = [entry["value"] for entry in fixed["inputs"] if entry["kind"] == "notice" and entry["value"]]
    assert notices.count("대상을 찾을 수 없습니다") == 1
    assert notices[-2:] == ["처리 완료", "처리 완료"]
    desktop = fixed["desktop"]
    assert desktop["ui"] == {"touch": False, "lootVisible": True}
    assert desktop["selected"] == 5 and moved(desktop["before"], desktop["after"])
    assert accepted(desktop["replies"], "Loot.Open")
    print("PASS T2-C Studio authority trace")
