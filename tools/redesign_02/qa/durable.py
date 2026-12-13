"""Exercise shutdown and fake-store failure cases on the actual local Place modules.
Usage: python3 -B durable.py PLACE REPO REPORT.json
"""
import json
from pathlib import Path
import re
import subprocess
import sys
from tempfile import TemporaryDirectory

from check import parse
from playtest import mirror, sha


def verify(place, repo, outfile):
    before=repo/'tools/release_01/persistence'
    release=repo/'tools/release_02/persistence'
    sources=parse(place)
    main=sources['Main']
    assert 'local store = MemoryDataStore(unixMs)' in main
    assert 'local prototypeMode = false' in main and 'local fixture = prototypeMode and' in main
    assert 'game.GameId==0 and game.PlaceId==0' in main and 'if not ownerReview then return end' in main
    assert 'resolveProduct = if fixture then LocalReviveMock.resolve else function() return nil end' in main
    assert 'mockPurchase = if fixture then LocalReviveMock.purchase else nil' in main
    assert not re.search(r'\b(?:GetDataStore|ProcessReceipt|PromptProductPurchase|PromptGamePassPurchase|MarketplaceService)\b',main)
    products=json.loads((repo/'docs/spec/data/products.json').read_bytes())
    assert all(not x['enabled'] and x['devPlatformId'] is None and x['prodPlatformId'] is None
               for x in products['passes']+products['developerProducts'])
    shutdown=main[main.index("local function close(entry: Binding"):main.index("local sessionGeneration = 0")]
    assert (release/'main_close.luau').read_text().strip() in shutdown
    assert sources['ShutdownDrain']==(release/'ShutdownDrain.luau').read_text()
    start=main.index('Players.PlayerRemoving:Connect')
    callbacks=shutdown+main[start:main.index("RunService.Heartbeat:Connect",start)]
    host=(release/'host_test.luau').read_text()
    assert host.count('-- HOST_CALLBACKS_FROM_XML')==1
    suite=(release/'shutdown_spec.luau').read_text()+'\n'+host.replace('-- HOST_CALLBACKS_FROM_XML',callbacks)
    report=dict(place=sha(place.read_bytes()),main=sha(main.encode()),callbacks=sha(callbacks.encode()),
                activeCloud=False,environment='Luau CLI, FakeDataStore, synthetic accounts, clocks and receipts',
                inactivePasses=len(products['passes']),inactiveProducts=len(products['developerProducts']),tests={})
    with TemporaryDirectory() as tmp:
        work=Path(tmp)
        paths=mirror(place,work)
        for src in [repo/'tests/unit/core05/FakeDataStore.luau',before/'OfflineBoundary.luau',before/'release_spec.luau']:
            (work/src.name).write_bytes(src.read_bytes())
        (work/'shutdown_spec.luau').write_text(suite)
        for name in ('release_spec.luau','shutdown_spec.luau'):
            test=subprocess.run(['luau',name],capture_output=True,cwd=work,text=True,timeout=90)
            report['tests'][name]=dict(rc=test.returncode,sha256=sha((work/name).read_bytes()),log=(test.stdout+test.stderr).replace(tmp,'$MIRROR').splitlines())
            print(name,test.returncode,report['tests'][name]['log'][-3:])
        subset=sorted(n+'.luau' for n in paths.values() if n.startswith(('ServerScriptService/','ReplicatedStorage/')) or n.endswith('/ClientState'))
        test=subprocess.run(['luau-analyze',*subset],cwd=work,capture_output=True,text=True,timeout=60)
        report['types']=dict(rc=test.returncode,modules=len(subset),messages=(test.stdout+test.stderr).replace(tmp,'$MIRROR').splitlines())
        print('server and shared',len(subset),test.returncode,report['types']['messages'][:3])
    outfile.write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
    assert not any(v['rc'] for v in report['tests'].values()) and not report['types']['rc']


if __name__=='__main__':
    verify(*[Path(p).resolve() for p in sys.argv[1:]])
