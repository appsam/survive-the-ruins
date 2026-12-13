"""Private test derivative only. Never deliver this place or count it toward normal progression."""
import hashlib,sys
from pathlib import Path
import xml.etree.ElementTree as ET
place,dest=map(Path,sys.argv[1:3])
mode=sys.argv[3] if len(sys.argv)>3 else "meal"
assert mode in {"meal","bench","timber"}
assert dest.stem.startswith("QA-") and dest.parent==place.parent and not dest.exists()
root=ET.parse(place)
m,=[n for n in root.iter("Item") if n.findtext("Properties/string[@name='Name']")=="ResourceService"]
s=m.find("Properties/*[@name='Source']")
line='local count = if site.kind == "FLOOR" then loot.floorStackCount'
assert s.text.count(line)==1
s.text=s.text.replace(line,'''if game:GetService("RunService"):IsStudio() and game.PlaceId==0 and game.GameId==0
        and site.kind=="FLOOR" and site.buildingType=="OUTDOOR" then
        return {lootGrant("FOOD-12",2,container,pick),lootGrant("MAT-01",6,container,pick),lootGrant("TOOL-05",1,container,pick)}
    end
    '''+line)
if mode=="timber":
    items='lootGrant("TOOL-01",1,container,pick)'
    s.text=s.text.replace('lootGrant("FOOD-12",2,container,pick),lootGrant("MAT-01",6,container,pick),lootGrant("TOOL-05",1,container,pick)',items)
    assert items in s.text
if mode=="bench":
    items='lootGrant("MAT-01",22,container,pick),lootGrant("MAT-03",12,container,pick),lootGrant("FOOD-13",2,container,pick)'
    s.text=s.text.replace('lootGrant("FOOD-12",2,container,pick),lootGrant("MAT-01",6,container,pick),lootGrant("TOOL-05",1,container,pick)',items)
    assert items in s.text
root.write(dest,encoding="utf-8")
print("STUDIO QA ONLY. Synthetic outdoor roll. Other scripts unmodified.",hashlib.sha256(dest.read_bytes()).hexdigest())
