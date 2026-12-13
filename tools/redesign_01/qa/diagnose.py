"""Inspect sanitized QA events. Do not infer a hit from a granted action."""
import collections, csv, json, statistics, sys
from datetime import datetime
from pathlib import Path


def quantiles(vals):
    if not vals:
        return {}
    s=sorted(vals)
    return dict(count=len(vals),median=round(statistics.median(s),3),
                p95=round(s[max(0,(95*len(s)+99)//100-1)],3),maximum=round(s[-1],3))


def human(src,dest):
    events=json.loads(src.read_text())
    t0=datetime.fromisoformat(events[0][0])
    def at(s):
        return round((datetime.fromisoformat(s)-t0).total_seconds(),3)
    motion=[(at(t),*d.split()[2:]) for t,_,c,d in events if c=='motion']
    counter=collections.Counter(d for t,_,c,d in events if c=='command')
    frames=[(at(t),*d.split()[1:]) for t,_,c,d in events if c=='frames']
    rows=[r for r in frames if r[1]=='ACTIVE']
    misses=[(at(t),d) for t,_,c,d in events if c=='command' and d=='Action.Begin ATTACK false INVALID_TARGET']
    assert len(misses)==17
    with (dest/'misses17.csv').open('w',newline='') as f:
        w=csv.writer(f)
        w.writerow(['attack','elapsed_s','previous_attack_gap_s','previous_motion_end','motion_end','observations','samples_at_most_8','event_samples','max_near_error','max_any_error','max_contact_error','cause'])
        for i,(t,d) in enumerate(misses):
            before=max(m[0] for m in motion if m[0]<t)
            after=next(m for m in motion if m[0]>=t)
            prior=max((at(a) for a,_,c,d in events if c=='command' and d.startswith('Action.Begin ATTACK') and at(a)<t),default=None)
            w.writerow([i+1,t,round(t-prior,3) if prior else None,before,*after[:7],'UNKNOWN_NO_PER_ATTACK_SERVER_RAY'])
    return dict(commands=counter,firstDeadSample=next(r[0] for r in frames if r[1]=='DEAD_PENDING'),
                activeWindows=len(rows),activeFrames=sum(int(r[2]) for r in rows),
                medianWindowP50=statistics.median(float(r[3]) for r in rows),medianWindowP95=statistics.median(float(r[4]) for r in rows),
                misses=[i[0] for i in misses],firstOK={k:next(at(t) for t,_,c,d in events if c=='command' and d.startswith(k) and d.endswith("true OK")) for k in ('Loot.Open','Loot.Take','Inventory.SetQuickslot','Action.Begin ATTACK')})


def route(path):
    d=json.loads(path.read_text())
    actions=d.get('actions',[])
    steps=d.get('steps',[])
    attacks=collections.Counter(a[3] for a in actions if a[1]=='Action.Begin' and a[2]=='ATTACK')
    return dict(start=steps[0] if steps else None,end=steps[-1] if steps else None,executed=d.get('executed'),finishPhase=d.get('phase'),
                dt_ms=quantiles(d['dt']),actionCodes=dict(collections.Counter(a[1]+'/'+a[3] for a in actions)),
                attackBegin=attacks,events=[x for x in d.get('events',[]) if x[1] in ('attempt','after','sound')],
                first={k:next((a[0] for a in actions if a[1]==k and a[3]=='OK'),None) for k in ['Loot.Open','Loot.Take','Inventory.SetQuickslot','Craft.Instant','Build.PlaceDirect','Action.Begin']},
                guideChanges=len(d.get('guidance',[])), hpType='Humanoid sample, may differ from game state')


def motion(path):
    d=json.loads(path.read_text())
    f=d['frames']
    hist=collections.Counter(x[1] for frame in f for x in frame[1:])
    return dict(count=len(f),report=d['models'],poses=hist,fixture=d['fixture'],
                interval=quantiles([b[0]-a[0] for a,b in zip(f,f[1:])]))


if __name__=='__main__':
    src,dest=map(Path,sys.argv[1:])
    res={'v7user':human(src,dest),'studio':{},'rigFixture':{}}
    for p in sorted(dest.glob('*.json')):
        if p.stem in ('v7route','preRoute','preDay','walk','transit','game','route','final','contact','extra','retreat','ration','meal'):
            res['studio'][p.stem]=route(p)
        if p.stem in ('v7motion','secondMotion','motion08','cast'):
            res['rigFixture'][p.stem]=motion(p)
    (dest/'performance.json').write_text(json.dumps(res,indent=2,ensure_ascii=False)+'\n')
