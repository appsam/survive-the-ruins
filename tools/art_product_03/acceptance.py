"""Recompute gate measurements from review data. Explicit failures remain failures."""
from pathlib import Path
from statistics import median
from collections import Counter
from math import ceil
import json,csv,re,sys

def check(e):
    def obj(key):
        return json.loads((e/(key+'.json')).read_bytes())
    a=obj("authority")
    assert not a["bad"] and a["contentIds"]==165 and a["engineChecks"]==330
    paths=obj('doors')
    assert len(paths)==66 and all(r['status']=='Success' for r in paths.values())
    assert sum(r['loot'] for r in paths.values())==314
    initial,final=obj('fault-before'),obj('fault-after')
    assert all(not initial[k]['kept'] for k in ['hide','mount'])
    assert all(all(final[k][v] for v in ['kept','masked','restored','recovered','failed']) for k in ['hide','mount','bake'])
    assert final['cycles']==200 and final['masked']==0 and final['empty'] and final['final']==.375
    assert all(final[k]['held'] and final[k]['restored'] for k in ('S01','S02'))
    icons=obj('icon-check')
    assert len(icons)==len({r['id'] for r in icons})==165
    assert all(i['source']==512 and i['slot']==128 and i['visible'] for i in icons)
    low=obj('atlas-injected')
    assert low['initial']==16 and low['final']==128 and low['rect'] and low['recovered']
    assert obj('D-final')['placeSHA256']==a['sha']
    cycles=obj('map-cycle')
    assert len(cycles)==7
    assert all(not x[k] for x in cycles[1::2] for k in ['images','parts','shapes','masked','preparing','blocks'])
    assert all(x['parts']>0 and x['blocks'] for x in cycles[2::2])
    models=obj('model-audit')
    assert len(models)==330 and all(not i['unsafe'] and i['lod']==i['level'] for i in models)
    tour=obj('tour')
    assert len(tour)==20 and all(r['actual']==r['requested'] and r['surfaces']==r['parts'] and not r['unsafe'] for r in tour)
    stages=sorted(set(r['block'] for r in tour))
    assert len(stages)==10
    def fps(r):
        assert len(r['frames'])==45 and r['viewport']!='1, 1'
        return dict(p95=round(sorted(r['frames'])[ceil(.95*45)-1],2),p50=round(median(r['frames']),2),
                    draws=median(r['draws']),tris=median(r['tris']),studioMB=max(r['memory']))
    results={}
    for stage in stages:
        new,old=obj(stage),obj('previous/'+stage)
        assert new['camera']==old['camera'] and not new['unsafe']
        assert new['parts']==new['shaded'] and min(new['tris'][-5:])>1000
        results[stage]=dict(sameViewport=new['viewport']==old['viewport'],before=fps(old),after=fps(new))
    seam=obj('Boundary')
    assert min(r['count'] for r in seam)>=1 and max(r['count'] for r in seam)<=2
    y=obj('worker-rejoin')
    for r in (y,obj('rejoin')):
        state=r['restore']
        assert r['sameRun'] and r['sameWorld'] and r['owner'] and r['phase']=='ACTIVE'
        assert all(state[k] for k in ('sameRun','sameWorld','sameTime','accountProgress'))
        assert all(s['equal'] for s in state['scope'].values())
    assert all(y['restore']['scope'][k]['keys']>0 for k in ('jobs','robots','power','facilities'))
    worker=obj('WorkerPeak')['chain']
    assert all(m in worker for m in ['delivered 10','resumed MOVING','next-job OK','PASS nil'])
    native=obj('native-check')
    assert native['BOT-01']['bones']==6 and native['body']['parts']==15 and native['body']['undo']
    assert native['MAT-07']['source']=='NATIVE_PROXY' and native['BOT-01']['native'] and native['FAC-17']['native']
    assert not obj('start-final')['bag']
    end=obj('last-final')
    assert end['sameRun'] and end['phase']=='DEAD_PENDING' and end['hp']==0
    attacks=Counter(re.findall(r"strike \S+ \S+ (\S+)",'\n'.join((e/f).read_text() for f in ('prejoin.log','after-join.log'))))
    measurements=dict(blocks=results,boundarySamples=len(seam),boundaryPeakMB=max(r['mb'] for r in seam),
        peakSample=json.loads(cycles[0]['peak']),memorySample=json.loads(cycles[0]['peakMB']),
        observation='Studio local background. MeshPart instances include templates, not unique GPU allocations.',
        attacks=attacks,freeRunEndMs=end['ms'],t3=False,fixtureDelivery=10,cloud=False)
    return measurements

if __name__=='__main__':
    if not __debug__: raise ValueError('No optimized mode')
    print(json.dumps(check(Path(sys.argv[1])),indent=2))
