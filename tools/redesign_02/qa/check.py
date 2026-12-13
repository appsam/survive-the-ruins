"""Extract the actual candidate, bind load paths for Luau CLI and execute narrow tests."""
from pathlib import Path
from hashlib import sha256
import json, re, subprocess,sys,tempfile
import xml.etree.ElementTree as ET

DIR=Path(__file__).resolve().parent
def sha(data):return sha256(data).hexdigest()
def parse(place):
    root=ET.parse(place).getroot()
    nodes={}
    for item in root.iter("Item"):
        text=item.find("Properties/*[@name='Source']")
        if text is None:continue
        key=item.findtext("Properties/string[@name='Name']")
        assert key not in nodes
        nodes[key]=text.text
        if item.get('class') in ('LocalScript','Script'):
            assert item.findtext("Properties/bool[@name='Disabled']")!="true",key
    return nodes
def check(base,place):
    report=json.loads(place.with_suffix(".json").read_text())
    assert sha(base.read_bytes())==report['base']
    assert sha(place.read_bytes())==report['sha256']
    old=parse(base)
    current=parse(place)
    assert {k:sha(v.encode()) for k,v in current.items()}==report['scripts']
    assert sorted(k for k,v in current.items() if old.get(k)!=v)==report['changes']
    assert not (set(old)-set(current))
    for k in ('RuntimeData','PlayerService','CombatService','InventoryService','BuildingService',
        'CraftingService','CommandSchema','Protocol','MemoryDataStore','Registry','MonetizationService','Scene','MotionPose'):
        assert current[k]==old[k]
    for word in ('CreateVirtualInput','SendMousePosition','SendKey(','FireServer({v=1','RD02Observation','RD02-TEMP'):
        assert not any(word in source for source in current.values()),word
    print("PASS XML",len(current),"sources. Unchanged",len(old)-len([k for k in report["changes"] if k in old]),"of",len(old))
    print("PASS unpublished Studio guard, no scripted input or QA fixtures")
    assert "if not ownerReview then return end" in current['Main'] and "game.GameId==0 and game.PlaceId==0" in current['Main']
    assert "local store = MemoryDataStore(unixMs)" in current['Main']
    assert 'LeftMouse' in current['SurvivalKit'] and '좌클릭' not in current['SurvivalKit']
    assert '적격 제작대' not in current["ko"] and '사용 준비' not in current["ko"]
    assert 'lootGrant("MAT-01",22,container' not in current["ResourceService"]
    assert 'lootGrant("FOOD-12",2,container' not in current["ResourceService"]
    def labels(s):
        return dict(re.findall(r'\["(.*?)"\] = "(.*?)",',s))
    orig=labels(old['ko'])
    localized=labels(current['ko'])
    assert len(orig)==752 and set(orig)==set(localized)
    touched={k for k in orig if orig[k]!=localized[k]}
    assert len(touched)==276
    for k in touched:
        assert not k.startswith('item.')
        assert sorted(re.findall(r'{[^}]+}',orig[k]))==sorted(re.findall(r'{[^}]+}',localized[k]))
    print("PASS localization",len(localized),"keys",len(touched),"revised. No identity or parameter loss")
    qa=DIR/"studio"
    for path in sorted(qa.glob("*.luau")):
        if path.stem!="virtual":
            with tempfile.TemporaryDirectory() as tmp:
                probe=Path(tmp)/path.name
                probe.write_bytes((qa/"virtual.luau").read_bytes()+path.read_bytes())
                subprocess.run(["luau-compile","--null",str(probe)],stdout=subprocess.DEVNULL,check=True)
    print("PASS isolated Studio input scripts compile")
    with tempfile.TemporaryDirectory() as t:
        d=Path(t)
        for k,v in current.items():
            code=re.sub(r'require\("([^"]+)"\)',lambda m:'require("./'+m.group(1).split("/")[-1]+'")',v)
            if k=='EnemyService':
                assert code.count("return table.freeze(Enemy)")==1
                code=code.replace("return table.freeze(Enemy)","Enemy.think=think\nEnemy.acquire=acquire\nreturn table.freeze(Enemy)")
            (d/(k+'.luau')).write_text(code)
        for file in sorted(DIR.glob('*.test.luau')):
            (d/file.name).write_bytes(file.read_bytes())
            subprocess.run(['luau',file.name],cwd=d,check=True)
if __name__=='__main__': check(*map(Path,sys.argv[1:]))
