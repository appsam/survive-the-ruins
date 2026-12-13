"""Replay the approved v5 server in isolated Luau. No secrets, services or external writes."""
from __future__ import annotations
from contextlib import redirect_stdout
from hashlib import sha256
from pathlib import Path
import argparse, io, json, re, subprocess, sys, tempfile
from xml.etree import ElementTree as ET

HERE=Path(__file__).resolve().parent
BASE="faf2ccc40114ce8d08864fccf65f6d3fdd9bbace7b9de8deb47393f178c0404d"
TESTS=[
"unit/core05/save_spec", "unit/core06/integration_spec", "unit/proto04/crafting_spec",
"unit/proto05/power_spec", "unit/proto06/robot_spec", "unit/proto09/death_spec",
"unit/proto10/slice_spec", "unit/proto_integration/integration_spec","integration/content06/account"]
def digest(data):
    return sha256(data).hexdigest()

def run(repo, place, destination):
    if not __debug__: raise RuntimeError("assertions required")
    sys.dont_write_bytecode=True
    sys.path.insert(0,str(repo/"tests/unit/core02"))
    from check_place import read_modules, assert_acyclic
    raw=place.read_bytes()
    locked=digest(raw)
    assert locked in (BASE,"972a6f0729a4b5e0367f816558e455997d1b67803ee761ec0edd435f19d946d5",
                      "0638bebccd55fe9c46529f89119bd1df4301dae67af142d5a9ff6be3f82ac043")
    root=ET.fromstring(raw); del raw
    modules=read_modules(root)
    main=next(i.findtext("Properties/*[@name='Source']") for i in root.iter("Item") if i.get('class')=="Script" and i.findtext("Properties/*[@name='Name']")=="Main")
    assert "local store = MemoryDataStore(unixMs)" in main and "game:BindToClose" in main
    shutdown=main[main.index("local function close(entry: Binding)"):main.index("local function start(player: Player)")]
    assert "local deadline = os.clock() + 8" in shutdown and "task.wait(0.1)" in shutdown
    assert 'SAVE_UNCONFIRMED' in shutdown and 'entry.controller.close()' in shutdown
    assert 'local prototypeMode = false' in main and 'local fixture = prototypeMode and' in main
    assert 'resolveProduct = if fixture then LocalReviveMock.resolve else function() return nil end' in main
    assert 'mockPurchase = if fixture then LocalReviveMock.purchase else nil' in main
    assert "game.GameId==10785089729" in main and "game.PlaceId==134180887388155" in main
    assert not re.search(r'\b(?:GetDataStore|PromptProductPurchase|PromptGamePassPurchase|ProcessReceipt|MarketplaceService)\b', main)
    modules={k:v for k,v in modules.items() if k.startswith(("ServerScriptService/","ReplicatedStorage/")) or k.endswith("/Client/ClientState")}
    assert len(modules)==51
    assert 'local RETRY_MS = { 2000, 4000, 8000, 15000 }' in modules['ServerScriptService/Server/services/SaveService']
    product=json.loads((repo/"docs/spec/data/products.json").read_bytes())
    assert len(product["passes"])==5 and len(product["developerProducts"])==18
    assert all(x['devPlatformId'] is None and x['prodPlatformId'] is None and not x['enabled'] for x in [*product['passes'],*product['developerProducts']])
    spec={"placeSHA256":locked, "mainSHA256":digest(main.encode()), "publishedServicesTouched":False,
        "inputs":"Frozen local XML extracted verbatim. Offline Luau CLI, synthetic users/products and time, fake datastore.",
        "schema":"exact server and shared modules plus ClientState only", "modules":{k:digest(v.encode()) for k,v in sorted(modules.items())},
        "products":{"devProdIds":0,"passesDisabled":5,"productsDisabled":18},"tests":{}}
    buf=io.StringIO()
    with redirect_stdout(buf):assert_acyclic(modules)
    spec['graph']=buf.getvalue().strip()
    with tempfile.TemporaryDirectory(dir=destination) as tmp:
        root=Path(tmp)
        (root/'.luaurc').write_text(json.dumps({"aliases":{"game":"./"}}))
        for key, text in modules.items():
            p=root/(key+".luau");p.parent.mkdir(parents=True,exist_ok=True);p.write_text(text)
        fake=repo/'tests/unit/core05/FakeDataStore.luau'
        (root/fake.name).write_bytes(fake.read_bytes())
        spec["fakeStoreSHA256"]=digest(fake.read_bytes())
        spec["boundarySHA256"]=digest((HERE/'OfflineBoundary.luau').read_bytes())
        spec["releaseGate"]={"memoryOnly":True,"checkout":False,"cloudSave":False,"liveReceipts":False,
            "declaredCloseBudgetMs":8000,"declaredRetryDelaysMs":[2000,4000,8000,15000],
            "unresolved":["transient data loss if failures outlast close budget","late yielding writes","live multi-server and rollback","real receipt processing and pass reconciliation"]}
        tests=[]
        for key in TESTS:
            path=repo/"tests"/(key+".luau")
            dest="_".join(key.split('/')[1:])+".luau"
            (root/dest).write_bytes(path.read_bytes());tests.append((key,dest))
        for path in sorted(HERE.glob("*.luau")):
            (root/path.name).write_bytes(path.read_bytes())
            if path.stem.endswith('_spec'):tests.append((path.stem,path.name))
        def invoke(*args):
            return subprocess.run(args,cwd=root,capture_output=True,text=True,timeout=90)
        lua_files=[str(p.relative_to(root)) for p in sorted(root.rglob('*.luau'))]
        compile_check=invoke("luau-compile","--null",*lua_files)
        analyze=invoke("luau-analyze",*lua_files)
        spec['compile']={"count":len(lua_files),"exit":compile_check.returncode,"log":compile_check.stderr[:1800]}
        spec['analyze']={"count":len(lua_files),"exit":analyze.returncode,"log":(analyze.stdout+analyze.stderr)[:3800]}
        if analyze.returncode: print(spec['analyze']['log'])
        for key,test in tests:
            proc=invoke("luau",test)
            spec['tests'][key]={"exit":proc.returncode,"sha256":digest((root/test).read_bytes()),"log":(proc.stdout+proc.stderr).splitlines()}
            if proc.returncode:print(key,(proc.stdout+proc.stderr)[-700:])
    spec['passed']=sum(x['exit']==0 for x in spec['tests'].values())
    (destination/'raw.json').write_text(json.dumps(spec,ensure_ascii=False,indent=2)+'\n')
    print(spec['graph'],spec["passed"],'/',len(tests),'compile',spec['compile']['exit'],'analysis',spec['analyze']['exit'])
    assert spec['passed']==len(tests) and not compile_check.returncode and not analyze.returncode

if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument('place',type=Path);p.add_argument('--repo',type=Path,default=Path.cwd());p.add_argument('--out',type=Path,default=HERE)
    args=p.parse_args()
    args.out.mkdir(exist_ok=True,parents=True)
    run(args.repo.resolve(),args.place.resolve(),args.out.resolve())
