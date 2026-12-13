"""Run repository assertions against the *shipped* modules in an isolated Luau mirror.
Inputs are read-only. The CLI has no Studio, datastore or purchasing credentials.
Usage: python3 -B playtest.py FILE.rbxlx REPO OUTPUT_FOLDER
"""
import hashlib, pathlib, subprocess, json, re, tempfile, sys, xml.etree.ElementTree as ET
from pathlib import Path
def sha(buf):
    return hashlib.sha256(buf).hexdigest()
def modules(place):
    items = {}
    def walk(item,parts):
        for node in item.findall('Item'):
            name=node.findtext("Properties/string[@name='Name']")
            path=parts+[name]
            if node.get('class')=='ModuleScript':
                assert all(p and re.fullmatch(r'[\w-]+',p) for p in path),path
                key='/'.join(path)
                assert key not in items
                items[key]=node.findtext("Properties/*[@name='Source']") or ""
            walk(node,path)
    walk(ET.parse(place).getroot(),[])
    return items
def mirror(place,target):
    mods=modules(place)
    names={}
    (target/".luaurc").write_text('{"aliases":{"game":"./"}}')
    for name,code in mods.items():
        mod=name.split('/')[-1]
        assert mod not in names
        names[mod]=name
        f=target/(name+'.luau')
        f.parent.mkdir(parents=True,exist_ok=True)
        f.write_text(code)
    assert names['RuntimeData'].startswith('ServerScriptService/')
    assert all(not name.startswith('ReplicatedStorage/') for name in [names[k] for k in ('SaveService','ServerState','MonetizationService')])
    return names
def run(place,repo,out,*,profile=False):
    out.mkdir(parents=True,exist_ok=True)
    blob=sha(place.read_bytes())
    if place.with_suffix('.json').exists():
        ledger=json.loads(place.with_suffix('.json').read_text())
        assert blob==ledger.get('sha256',ledger.get('output'))
    unit=repo/'tests/unit'
    integration=repo/'tests/integration'
    cases=sorted(p for p in unit.glob('*/*_spec.luau') if p.name!='baseline_spec.luau')
    cases += [unit/x for x in ['core01/check_modules.luau','core02/run.luau','content02/matrix.luau','content02/growth.luau']]
    cases += [integration/x for x in ['content06/account.luau','content05/feedback_spec.luau','content05/presentation_spec.luau','content05/ui_spec.luau','proto10_mobile/client_spec.luau','ui_design_05/switchboard_spec.luau','ui_design_05/console_r01_spec.luau','art_prod_03d/recipe_progress_spec.luau']]
    results=[]
    with tempfile.TemporaryDirectory() as d:
        t=Path(d)
        names=mirror(place,t)
        def testcode(path):
            # Test-only relative repo aliases. No changes to game modules, assertions or fixtures.
            def relocate(m):
                name=m[1].split('/')[-1]
                if name not in names:return m[0]
                return 'require("@game/'+names[name]+'")'
            return re.sub(r'require\("((?:\.\./)+src/[^"]+)"\)',relocate,path.read_text())
        for h in ('core02/FakePorts','core05/FakeDataStore','content02/EconomyWorld'):
            s=unit/(h+'.luau')
            (t/s.name).write_text(testcode(s))
        for path in cases:
            key=str(path.relative_to(repo/'tests')).removesuffix('.luau')
            filename='test_'+key.replace('/','_')+'.luau'
            code=testcode(path)
            if profile:
                import expectations
                code=expectations.change(key,code)
            (t/filename).write_text(code)
            result=subprocess.run(['luau',filename],cwd=t,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,timeout=120)
            output=result.stdout.replace(str(t),'$MIRROR')
            log=out/(filename[:-5]+'.txt')
            log.write_text(output)
            results.append(dict(suite=key,testSHA=sha(path.read_bytes()),entrySHA=sha((t/filename).read_bytes()),
                passed=result.returncode==0,code=result.returncode,log=log.name))
            print('OK' if result.returncode==0 else 'FAIL',key,(output.strip().splitlines() or [''])[-1 if result.returncode==0 else 0][:120],flush=True)
    result={'profile':('RD02' if profile else 'historical'),'placeSHA256':blob,'moduleCount':len(names),'total':len(results),'passed':sum(r['passed'] for r in results),'tests':results}
    (out/'results.json').write_text(json.dumps(result,indent=2)+'\n')
    print(result['passed'], '/',result['total'])
    return int(result['passed']!=result['total'])
if __name__=='__main__':sys.exit(run(*[Path(p).resolve() for p in sys.argv[1:4]],profile=sys.argv[4:]==['--rd02']))
