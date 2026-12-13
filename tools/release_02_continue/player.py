"""Summarize a single release version. Exclude any message outside the diagnostic allow list."""
from collections import Counter
import csv
from datetime import datetime
import json
import re
from pathlib import Path
import statistics
import sys


def metrics(seq):
    values = sorted(seq)
    if not values:
        return None
    return {k:round(v,3) for k,v in [('min',values[0]),('median',statistics.median(values)),
            ('p95',values[int((len(values)-1)*.95)]),('max',values[-1])]}


def read(path):
    return list(csv.DictReader(path.open(encoding='utf-8-sig')))


def analyze(folder,log,pid,version,label):
    messages=[]
    attempts=0
    for text in log.open(errors='replace'):
        if '[FLog::CreatorError]' in text and 'EditableImage is not accessible' in text:
            attempts+=1
        event=re.search(r'^([0-9:.TZ-]+),.*?\[FLog::CreatorOutput\] \[(R02|STR04)\] (start|active_ms|ready|frames|motion|view|command|mounted|fetch|wall|image|tiles|facade|district_pbr) ([A-Za-z0-9.,:/_ +\-]+)$',text.rstrip())
        if event:
            ts,prefix,name,info=event.groups()
            messages.append((ts,name,info))
    assert {info.split()[0] for ts,n,info in messages if n in ('start','frames','motion','view')}=={version}
    assert any(n=='start' and info.startswith(version+' false ') for _,n,info in messages)
    assert all(info.split()[1]=='false' for _,n,info in messages if n in ('view','motion'))
    with (folder/(label+'-events.csv')).open('w') as o:
        w=csv.writer(o)
        w.writerow(['utc','name','data'])
        w.writerows(messages)
    frames=[]
    motion=[]
    for ts,n,info in messages:
        p=info.replace(',','').split()
        if n=='frames':
            frames.append(dict(ts=ts,phase=p[1],n=int(p[2]),p50=float(p[3]),p95=float(p[4]),p99=float(p[5]),
                               statsMB=int(p[6]),cameraX=int(p[7]),cameraZ=int(p[8]),width=int(p[9]),height=int(p[10])))
        if n=='view' and frames:
            frames[-1].update(period=p[2],ui=p[3],speed=float(p[4]))
        if n=='motion':
            motion.append(list(map(float,p[2:])))
    assert frames
    cpu=[x for x in read(folder/'process.csv') if x['pid']==pid]
    gpu=[x for x in read(folder/'gpu.csv') if x['pid']==pid and x['gpuTimePct']]
    def seconds(ts):
        return datetime.fromisoformat(ts).timestamp()
    def summarize(rows):
        times=[seconds(row['ts']) for row in rows]
        def values(entries,key):
            return [float(e[key]) for e in entries if any(0<=t-seconds(e['localISO'])<5 for t in times)]
        return dict(windows=len(rows),frameCount=sum(x['n'] for x in rows),
                    windowP50ms=metrics(x['p50'] for x in rows),windowP95ms=metrics(x['p95'] for x in rows),
                    clientStatsMB=metrics(x['statsMB'] for x in rows),
                    cpuPct=metrics(values(cpu,'cpuPercent')),residentMiB=metrics(v/1024 for v in values(cpu,'rssKiB')),
                    gpuTimeFractionPct=metrics(values(gpu,'gpuTimePct')))
    groups={'all':frames}
    for f in frames:
        if 'ui' not in f: continue
        condition=f['ui'] if f['ui']!='HUD' else 'moving' if f['speed']>1 else 'idle'
        groups.setdefault(condition,[]).append(f)
    summary=dict(source='Roblox Player macOS, 5s windows classified by end state. GPU time ratio is not hardware utilization.',
                 placeVersion=int(version),pid=pid,start=frames[0]['ts'],end=frames[-1]['ts'],
                 launchToClientStartSec=round(seconds(next(t for t,n,i in messages if n=='start'))-seconds(datetime.strptime(re.search(r'\d{8}T\d{6}Z',log.name).group(),'%Y%m%dT%H%M%SZ').isoformat()+'Z'),2),
                 toActiveMs=[a for t,n,a in messages if n=='active_ms'],
                 dimensions=sorted(set((f['width'],f['height']) for f in frames)),
                 commands=dict(Counter(i for t,n,i in messages if n=='command')),
                 mounts=dict(Counter(i for t,n,i in messages if n=='mounted')),
                 fetchSuccess=len({i.split()[0] for t,n,i in messages if n=='fetch' and i.endswith(' true')}),
                 imageDenied=attempts,counts=dict(Counter(n for t,n,i in messages)),
                 results={k:summarize(rows) for k,rows in groups.items()})
    if motion:
        summary['motion']={k:(max if k.startswith('max') else sum)(m[j] for m in motion)
                    for j,k in enumerate(('actorFrames','near','contacts','maxNear','maxAny','maxContact','swaps','proxies','robots','gaps'))}
    (folder/(label+'.json')).write_text(json.dumps(summary,indent=2)+'\n')
    print(label,summary['counts'],summary.get('motion'),summary['results']['all'])


if __name__=='__main__':
    analyze(Path(sys.argv[1]),Path(sys.argv[2]),*sys.argv[3:])
