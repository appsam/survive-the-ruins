"""Compare rendered pivots (not server physics) in the same Studio fixture. Python 3."""
from pathlib import Path
import sys, math, json, statistics
def p(a,q=.95):
    return round(sorted(a)[math.ceil(len(a)*q)-1],4) if a else None
def summary(samples):
    return {'p50':p(samples,.5),'p95':p(samples),'max':p(samples,1)}
def stats(path):
    source=json.loads(path.read_text())
    assert source['fixture'] and source['reason']=='complete'
    allframes=source['frames']
    result={'size':source['size'],'frames':len(allframes),'dt_ms':summary([f[1] for f in allframes])}
    for i,key in [(2,'walker'),(3,'bot')]:
        frames=[(f[0],f[i]) for f in allframes if f[i]]
        v=result[key]={'missing':len(allframes)-len(frames),'registered':sum(x[-1] for _,x in frames),
            'poses':sorted(set(x[3] for _,x in frames)),'assets':sorted(set(x[6] for _,x in frames))}
        v['lodTransitions']=[]
        for (t0,a),(t,b) in zip(frames,frames[1:]):
            if a[4]!=b[4]:
                v['lodTransitions'].append([t,a[4],b[4],round(math.remainder(b[2]-a[2],2*math.pi),4),round(b[5]-a[5],4)])
        for name,start,end in [('near',.4,5.9),('delayed',8.4,12.25),('return',14.4,16.95)]:
            part=[x for t,x in frames if start<=t<=end]
            pairs=list(zip(part,part[1:]))
            delta=[abs(a[0]-b[0]) for a,b in pairs]
            still=sum(x<.0001 for x in delta)
            v[name]={'intervals':len(delta),'unchanged':still,'unchangedPct':round(still*100/len(delta),2),
                'motionStuds':summary(delta),'errorStuds':summary([x[1] for x in part]),
                'rotationRad':summary([abs(math.remainder(a[2]-b[2],2*math.pi)) for a,b in pairs])}
        for name,start,end in [('contact',6.15,6.5),('hit',7.1,7.34),('held',12.95,13.95),('death',18.1,18.65)]:
            part=[x for t,x in frames if start<=t<=end]
            v[name]={'count':len(part),'gap':summary([x[1] for x in part]),'poses':sorted(set(x[3] for x in part))}
    return result
if __name__=='__main__':
    folder=Path(sys.argv[1])
    result={k:stats(folder/k/'trace.json') for k in sys.argv[2:]}
    (folder/'comparison.json').write_text(json.dumps(result,indent=2)+'\n')
    for k,v in result.items():
        print(k,v['frames'],v['dt_ms'])
        for name in ['walker','bot']:
            r=v[name]
            print(name,r['poses'],r['missing'],r['registered'],r['lodTransitions'])
            print([(t,r[t]['unchangedPct'],r[t]['motionStuds']['p95'],r[t]['errorStuds']['p95']) for t in ('near','delayed','return')])
