"""Check the recorded native receipts, input device, and locale/geometry samples."""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
TRACES = ROOT / 'docs/evidence/UI-IMPLEMENT-01/studio/traces'

def read(name):
    return json.loads((TRACES / f'{name}.json').read_text())

languages = {'ko', 'en', 'ja', 'zh-Hans', 'zh-Hant', 'es', 'pt-BR', 'id', 'th', 'vi', 'fr', 'de'}
mobile = read('frozen-mobile-language-touch')
assert set(mobile) == languages
for lang, evidence in mobile.items():
    assert evidence['actual'] == lang and evidence['input'] == 'Touch' and evidence['title']
    assert not any(evidence[k] for k in ('clip','small','edge'))
for trace in ('final-pc-bounds','mobile-screen-survey'):
    for page, locales in read(trace).items():
        assert set(locales) == languages, page
        for locale, sample in locales.items():
            assert sample['labels'] and sample['controls']
            assert not any(sample[k] for k in ('clip','small','edge')), (trace,page,locale)
r = read('final-craft-partial')['receipt'][-1]
assert r['ok'] and r['code'] == 'PARTIAL' and r['result'] == {'acceptedQuantity':2,'remainingQuantity':4}
q = read('final-charging')['samples']
assert q[0]['robot']['energy'] < q[-1]['robot']['energy']
assert q[-1]['robot']['chargeStage'] == 'DOCKED'
assert any(m.get('chargerSupply') == 'POWERED' and m.get('consumedE',0) > 0 for m in q[-1]['meters'])
assert {s['robot'].get('chargeStage') for s in q} >= {'APPROACH','QUEUED','DOCKED'}
collect = read('final-collect')['view']['robot']
assert collect['storageId'] and collect['targetId']=='FAC-12' and collect['resourceId']=='MAT-03'
death = read('final-death-before-reset')
right = read('final-local-revive-right')
for entry, expected in [(death,0),(right,1)]:
    assert entry['view']['rightsStatus']['state']=='CONFIRMED'
    assert entry['full']['revision']==entry['view']['rightsStatus']['revision'] and entry['full']['rights']==expected
assert read('final-use-existing-right')['phase']=='ACTIVE'
assert read('3b4419a-pc-header')['lines']==1
order = read('3b4419a-mobile-panel')
assert order['hud']>order['touchGui'] and order['input']=='Touch'
print('Native Studio input, locale samples, window bounds and authoritative receipts verified.')
