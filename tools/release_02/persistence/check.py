"""Replay R01 or an assembled R02 close path in isolated Luau. No secrets, services or external writes."""
from __future__ import annotations
from contextlib import redirect_stdout
from hashlib import sha256
from pathlib import Path
import argparse, io, json, re, subprocess, sys, tempfile
from xml.etree import ElementTree as ET

HERE=Path(__file__).resolve().parent
from apply import BASE, apply
TESTS=[
"unit/core05/save_spec", "unit/core06/integration_spec", "unit/proto04/crafting_spec",
"unit/proto05/power_spec", "unit/proto06/robot_spec", "unit/proto09/death_spec",
"unit/proto10/slice_spec", "unit/proto_integration/integration_spec","integration/content06/account"]
def digest(data):
    return sha256(data).hexdigest()

def run(repo, place, destination, assembled):
    if not __debug__: raise RuntimeError("assertions required")
    sys.dont_write_bytecode=True
    sys.path.insert(0,str(repo/"tests/unit/core02"))
    from check_place import read_modules, assert_acyclic
    raw=place.read_bytes()
    locked=digest(raw)
    root=ET.fromstring(raw); del raw
    if assembled:
        patch=None
    else:
        assert locked==BASE
        patch=apply(root)
    modules=read_modules(root)
    main=next(i.findtext("Properties/*[@name='Source']") for i in root.iter("Item") if i.get('class')=="Script" and i.findtext("Properties/*[@name='Name']")=="Main")
    assert "local store = MemoryDataStore(unixMs)" in main and "game:BindToClose" in main
    shutdown=main[main.index("local function close(entry: Binding"):main.index("local function start(player: Player)")]
    assert (HERE/"main_close.luau").read_text().strip() in shutdown
    assert 'if current then close(current, closeClock() + ShutdownDrain.BUDGET_MS) end' in main
    assert 'if current.closing or binding ~= current then' in main
    assert modules["ServerScriptService/Server/persistence/ShutdownDrain"]==(HERE/"ShutdownDrain.luau").read_text()
    assert 'local prototypeMode = false' in main and 'local fixture = prototypeMode and' in main
    assert 'resolveProduct = if fixture then LocalReviveMock.resolve else function() return nil end' in main
    assert 'mockPurchase = if fixture then LocalReviveMock.purchase else nil' in main
    assert "game.GameId==10785089729" in main and "game.PlaceId==134180887388155" in main
    assert not re.search(r'\b(?:GetDataStore|PromptProductPurchase|PromptGamePassPurchase|ProcessReceipt|MarketplaceService)\b', main)
    modules={k:v for k,v in modules.items() if k.startswith(("ServerScriptService/","ReplicatedStorage/")) or k.endswith("/Client/ClientState")}
    assert len(modules)>=52
    assert 'local RETRY_MS = { 2000, 4000, 8000, 15000 }' in modules['ServerScriptService/Server/services/SaveService']
    product=json.loads((repo/"docs/spec/data/products.json").read_bytes())
    assert len(product["passes"])==5 and len(product["developerProducts"])==18
    assert all(x['devPlatformId'] is None and x['prodPlatformId'] is None and not x['enabled'] for x in [*product['passes'],*product['developerProducts']])
    spec={"placeSHA256":locked,"patch":patch,"assembled":assembled, "mainSHA256":digest(main.encode()), "publishedServicesTouched":False,
        "inputs":"R02 assembled modules or patched in-memory R01 XML, synthetic fault injection. Offline Luau CLI, synthetic users/products and time, fake datastore.",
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
        previous=repo/"tools/release_01/persistence"
        for path in ["release_spec.luau","OfflineBoundary.luau"]:
            (root/path).write_bytes((previous/path).read_bytes())
        legacy="legacy_control"
        (root/"Main.server.luau").write_text(main)
        main_check=subprocess.run(["luau-compile","--null","Main.server.luau"],cwd=root,capture_output=True,text=True)
        spec["mainCompile"]={"exit":main_check.returncode,"log":main_check.stderr}
        assert not main_check.returncode
        spec["releaseGate"]={"memoryOnly":True,"checkout":False,"cloudSave":False,"liveReceipts":False,
            "declaredCloseBudgetMs":8000,"normalRetryDelaysMs":[2000,4000,8000,15000],
            "unresolved":["transient data loss if failures outlast close budget","late yielding writes","live multi-server and rollback","real receipt processing and pass reconciliation"]}
        tests=[(legacy,"release_spec.luau")]
        for key in TESTS:
            path=repo/"tests"/(key+".luau")
            dest="_".join(key.split('/')[1:])+".luau"
            (root/dest).write_bytes(path.read_bytes());tests.append((key,dest))
        for path in sorted(HERE.glob("*_spec.luau")):
            data=path.read_text()
            if path.name=="shutdown_spec.luau":
                events=main[main.index("Players.PlayerRemoving:Connect"):main.index("RunService.Heartbeat:Connect",main.index("Players.PlayerRemoving:Connect"))]
                host=(HERE/"host_test.luau").read_text()
                data+="\n"+host.replace("-- HOST_CALLBACKS_FROM_XML",shutdown[:shutdown.index("local sessionGeneration = 0")]+events)
                spec["callbacksSHA256"]=digest((shutdown+events).encode())
            (root/path.name).write_text(data)
            tests.append((path.stem,path.name))
        def invoke(*args):
            return subprocess.run(args,cwd=root,capture_output=True,text=True,timeout=90)
        lua_files=[str(p.relative_to(root)) for p in sorted(root.rglob('*.luau')) if p.name!="Main.server.luau"]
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
    p.add_argument("--assembled",action="store_true")
    args=p.parse_args()
    args.out.mkdir(exist_ok=True,parents=True)
    run(args.repo.resolve(),args.place.resolve(),args.out.resolve(),args.assembled)
