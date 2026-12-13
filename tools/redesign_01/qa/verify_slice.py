"""Compare owner-local XML copies. Run with the original v7 place and the new local place."""
from collections import Counter
from pathlib import Path
import hashlib
import json
import sys
import xml.etree.ElementTree as ET


def sha(data):
    return hashlib.sha256(data).hexdigest()


def inspect(place):
    items = list(ET.parse(place).iter('Item'))
    def name(i):
        return i.findtext("Properties/string[@name='Name']")
    scripts = {}
    dirs = {}
    for i in items:
        n = name(i)
        src = i.find("Properties/*[@name='Source']")
        if src is not None:
            assert n and n not in scripts
            scripts[n] = src.text
        if n in ('RD08', 'RD_B01_Transit', 'RD_B01', 'RD_B01_Streets', 'RD_B01_EastMerge'):
            parts = [x for x in i.iter('Item') if x.get('class') == 'Part']
            solids = [x for x in parts if x.findtext("Properties/bool[@name='CanCollide']") != 'false']
            dirs[n] = dict(parts=len(parts), solids=len(solids))
            assert not any(name(x) in ('InlaidRut', 'BrokenReflector') for x in parts)
    assert len(set(i.get('referent') for i in items)) == len(items)
    return scripts, dirs, Counter(i.get('class') for i in items)


def main(base, candidate):
    assert sha(base.read_bytes()) == '43fdfd111d02c8fa31fd9704b0c4938a007d3ec489768731371138b7571a6bee'
    old, _, _ = inspect(base)
    new, dirs, classes = inspect(candidate)
    changes = sorted(k for k in old if new[k] != old[k])
    additions = sorted(set(new)-set(old))
    assert len(old) == 118 and len(new) == 125
    assert changes == ['Bootstrap','Camera','CombatService','EnemyService','Main','MotionPose','Night','Scene']
    assert additions == ['Departure','FieldRead','Finish','ReadThreat','Sense','TransitCover','Traveler']
    assert classes['Script'] == 1
    assert len(dirs) == 5 and sum(d['solids'] for d in dirs.values()) == 9
    assert 'if not ownerReview then return end' in new['Main']
    assert 'local store = MemoryDataStore(unixMs)' in new['Main']
    assert 'player.UserId~=11384580889' in new['Main']
    assert 'local spawn' in new['Main'] and 'Vector3.new(-76,0,-32)' in new['Main']
    assert 'if playerChase and not waypoint.jump' in new['EnemyService']
    assert 'lineClear(options.world,entry,route.goal' in new['EnemyService']
    assert 'role=="PLAYER"' in new['EnemyService']
    manifest = json.loads(candidate.with_suffix('.json').read_text())
    assert manifest['scripts'] == {k:sha(v.encode()) for k,v in new.items()}
    assert manifest['sha256'] == sha(candidate.read_bytes())
    assert all(old[k] == new[k] for k in ('RuntimeData','VerticalWorld','Registry','Runtime','PilotBindings','MonetizationService','MemoryDataStore'))
    return dict(base=sha(base.read_bytes()),sha256=manifest['sha256'], changed=changes, added=additions,
                unchanged=len(old)-len(changes), scripts=len(new), transit=dirs, newColliders=9,
                localStudioServerOnly=True, allScriptHashesMatched=True)


if __name__=='__main__':
    print(json.dumps(main(*map(Path,sys.argv[1:])), indent=2))
