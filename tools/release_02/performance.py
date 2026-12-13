"""Sanitized local-only analysis for the real v5 client. Does not read auth data or reproduce raw log lines."""
from pathlib import Path
from datetime import datetime as D
from statistics import median
from collections import Counter
import sys,re,csv,json
def read(p):
    return list(csv.DictReader(p.open(encoding='utf-8-sig')))
def metrics(values):
    a=sorted(map(float,values))
    return {k:round(a[i],3) for k,i in [('min',0),('median',len(a)//2),('p95',int((len(a)-1)*.95)),('max',-1)]} if a else None
def timings(ev,old,log):
    proc=read(ev/'process.csv')
    gpu=read(ev/'gpu.csv')
    reports=[]
    for pid in sorted(set(r['pid'] for r in proc)):
        g=[r for r in proc if r['pid']==pid]
        a=[r for r in gpu if r['pid']==pid and r['gpuTimePct']]
        reports.append({**{k:g[0][k] for k in ['pid','ppid','process','startLocal']},'samples':len(g),'from':g[0]['localISO'],'to':g[-1]['localISO'],'cpuPct':metrics([r['cpuPercent'] for r in g]),'rssMiB':metrics([int(r['rssKiB'])/1024 for r in g]),'gpuTimePct':metrics([r['gpuTimePct'] for r in a]),'gpuIntervals':len(a)})
    samples=[]
    assert log.name.endswith('_Player_caad7_last.log')
    stamp=re.compile(r'^(\d{4}-\d\d-\d\dT[\d:.]+Z),[.\d]+,.*?\[FLog::CreatorOutput\] \[STR04\] frames 5 (ACTIVE|DEAD_PENDING|PAUSED) ([0-9., -]+)$')
    for line in log.open(errors='replace'):
        matched=stamp.match(line.rstrip())
        if not matched:continue
        ts,phase,s=matched.groups()
        n,p50,p95,p99,mb,x,z,w,h=s.replace(',','').split()
        samples.append([ts,phase,int(n),float(p50),float(p95),float(p99),int(mb),int(x),int(z),int(w),int(h)])
    baseline=read(old/'player-frames.csv')
    assert len(samples)>=len(baseline) and all(r['UTC']==s[0] and float(r['p95ms'])==s[4] for r,s in zip(baseline,samples))
    with (ev/'player5.csv').open('w') as f:
        wr=csv.writer(f);wr.writerow(list(baseline[0]));wr.writerows(samples)
    def dt(ts):return D.fromisoformat(ts.replace('Z','+00:00')).timestamp()
    actions=read(old/'player-actions.csv')
    reset=dt(next(r['UTC'] for r in actions if r['command']=='Run.NewGame'))
    start=dt(samples[0][0])-5
    windows={}
    def record(key,r):windows.setdefault(key,[]).append(r)
    for i,r in enumerate(samples):
        stamp=dt(r[0]);run=1 if stamp<reset else 2
        elapsed=stamp-(start if run==1 else reset)
        record('all',r)
        if r[1]!='ACTIVE':
            record('deadScreen',r);continue
        record('active',r)
        if i and samples[i-1][1]=='ACTIVE' and sum((samples[i-1][k]-r[k])**2 for k in (7,8))>=9:record('cameraMoved3Studs',r)
        if r[7:9]==[11,11] and 15<elapsed<530 and run==1:record('spawnStill',r)
        if 545<elapsed<715:record('nightEstimate',r)
        events=[e for e in actions if 0<=stamp-dt(e['UTC'])<5.1]
        if any(e['intent']=='ATTACK' and e['code']=='EMPTY_QUICKSLOT' for e in events):record('attackDenied',r)
        if any(e['command'].startswith('Loot.') and e['code']=='OK' for e in events):record('lootUiCommand',r)
        if any(e['command']=='Inventory.SetQuickslot' and e['code']=='OK' for e in events):record('inventoryCommand',r)
    def summarize(rows):
        return dict(windows=len(rows),frames=sum(r[2] for r in rows),start=rows[0][0],end=rows[-1][0],p50ms=metrics([r[3] for r in rows]),p95ms=metrics([r[4] for r in rows]),statsMB=metrics([r[6] for r in rows]),firstLastMB=[rows[0][6],rows[-1][6]])
    d=[v.split()[:4] for v in (old/'player-rss.txt').read_text().splitlines() if v.startswith('75299 ')]
    with (ev/'player5-start.csv').open('w') as f:
        wr=csv.writer(f);wr.writerow(['pid','RSSKiB','cpuPct','elapsed']);wr.writerows(d)
    measures=dict(process=reports,v5={k:summarize(v) for k,v in windows.items()},v5Start=dict(samples=len(d),rssMiB=metrics([int(r[1])/1024 for r in d]),cpuPct=metrics([r[2] for r in d])),notes=['Real Player v5. 5s windows, categories overlap. Times UTC. Window percentiles do not reconstruct individual frames.','Night estimated from 540s daylight 720s cycle. Camera delta is a proxy. Denied attack is not combat. UI open duration unknown.','macOS CPU, RSS and Apple GPU client time deltas after disconnect are separate. GPU time is not utilization per core.','No measurements of R02 Player, touch, true combat or start menu yet.'])
    (ev/'performance.json').write_text(json.dumps(measures,indent=2))
    print([(r['pid'],r['cpuPct']['median'],r['rssMiB']['median'],(r['gpuTimePct'] or {}).get('median')) for r in reports if r['process'] in ('RobloxPlayer','RobloxStudio')])
    print({k:(v['windows'],v['p50ms']['median'],v['p95ms']['median'],v['statsMB']['median']) for k,v in measures['v5'].items()})
if __name__=='__main__':timings(*map(Path,sys.argv[1:]))
