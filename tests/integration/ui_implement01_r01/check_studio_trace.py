"""Check three visible phases against independent captured server/consumer windows."""
import json
import re
from pathlib import Path

def check(rows, field):
    states = {}
    for row in rows:
        states.setdefault(row['label'], []).append(row)
    def age(r):
        clock = r.get('authorityMs',r.get('observedWireClockMs'))
        return clock-r['deliveredEnd'] if clock is not None and r.get('deliveredEnd') is not None else None
    value = re.compile(field + r'\s+\d')
    def normal(r):
        return any(value.search(t) for t in r['display']) and r.get('confirmedWindow') is not None
    def stale(r):
        return any('No meter reading' in t for t in r['display']) and not any(value.search(t) for t in r['display'])
    for phase in ('normal','recovered'):
        assert any(normal(r) and 0 <= r['authorityMs'] - r['confirmedWindow'] <= 1300 for r in states[phase]), phase
    delayed = [r for r in states['delayed'] if age(r) is not None and age(r)>1300]
    assert delayed and all(stale(r) and r.get('confirmedWindow') is None for r in delayed), 'stale meter shown'
    assert len({r['deliveredEnd'] for r in states['delayed']}) == 1, 'not the same interval'
    assert any(r['rawEnd']>r['deliveredEnd'] for r in delayed), 'no independent server advancement'
    assert any(normal(r) and r['confirmedWindow']>delayed[-1]['deliveredEnd'] for r in states['recovered']), 'no recovery'
    if field == 'Actual draw':
        assert all(r.get('robot',{}).get('status')=='CHARGING' and r['robot'].get('chargeStage')=='DOCKED' for r in rows)
        assert any(any(m.get('chargerSupply')=='POWERED' and m.get('consumedE',0)>0 for m in r['meters']['meters']) for r in rows)
    return len(rows)

if __name__=='__main__':
    folder=Path(__file__).resolve().parents[3] / 'docs/evidence/UI-IMPLEMENT-01-R01/studio'
    for page,field in [('power','Actual output'),('charge','Actual draw')]:
        print(page,check(json.loads((folder/f'{page}.json').read_text()),field),'samples')
