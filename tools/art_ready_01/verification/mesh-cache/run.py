"""Run two Luau suites with sources extracted from ART04 LOCAL. Never opens Studio."""
import argparse
import ast
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile
from xml.etree import ElementTree as ET

ROOT=Path(__file__).resolve().parent
PLACE_SHA="a227b3a2bc380a369a85d86800307a66fb45c3223f2bc4bc181fddb78e9c4121"
LIB_SHA="26108055616c51367826574b5fa88e3ec3018803abe13b3adc6a0ce87a2eed51"
HERO_SHA="00cf19aaa63e57c59e45b0ea43002527d4d7c0d8a40bda1f14cbe744264768aa"
TEST_SHA="3f2a2be90575b955618df90b87728587db18898ae7530df1766ffd4a5147afe4"
CASES=["same-key","different-key","hero-image-and-lod","eviction","input-invalidation","part-failure"]
def digest(raw):return hashlib.sha256(raw).hexdigest()
def get_name(node):return node.findtext("Properties/string[@name='Name']")
def one(node,name):
    matches=[c for c in node.findall("Item") if get_name(c)==name]
    assert len(matches)==1,(name,len(matches))
    return matches[0]
def val(node):return node.findtext("Properties/string[@name='Value']")
def source(node):return node.findtext("Properties/*[@name='Source']")
def quoted(s):return json.dumps(s,ensure_ascii=True)
def packet_setup(art,hero):
    ids=("MELEE-02","MAT-02","BOT-01","FAC-01")
    out=[]
    def line(text):out.append(text)
    def transfer(parent,node):
        cls=node.get("class");name=get_name(node)
        assert cls in ("Folder","StringValue")
        line("do local n=child("+parent+","+quoted(cls)+","+quoted(name)+","+("nil" if cls=="Folder" else quoted(val(node)))+")")
        for c in node.findall("Item"):transfer("n",c)
        line("end")
    def packet(parent,node):
        text=val(node);info=json.loads(text)
        joints="{"+",".join("{"+",".join(str(x) for x in j)+"}" for j in info["joints"])+"}"
        sha=quoted(info["sourceSha256"]) if info.get("sourceSha256") else "nil"
        line("do local t=child("+parent+', "StringValue", '+quoted(get_name(node))+","+quoted(text)+")")
        line("parsed[t.Value]={geometry="+quoted(info["geometry"])+",joints="+joints+",sourceSha256="+sha+"};end")
    for id in ids:
        assert one(one(art,"Catalog"),id).get("class")=="Model"
        line('child(catalog,"Model",'+quoted(id)+')')
        packet("packets",one(one(art,"MeshPackets"),id))
        if id in ("FAC-01","BOT-01"):
            line('do local group=child(products,"Folder",'+quoted(id)+')')
            for lod in ("LOD0","LOD1"):packet("group",one(one(one(art,"ProductMeshes"),id),lod))
            line("end")
            transfer("heroModule.Models",one(one(hero,"Models"),id))
    for map_node in one(hero,"Maps").findall("Item"):transfer("heroModule.Maps",map_node)
    return "\n".join(out)

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("place",type=Path)
    parser.add_argument("--legacy-test",type=Path,default=ROOT/"art_cache_check-original.py")
    parser.add_argument("--out",type=Path,default=ROOT/"results")
    parser.add_argument("--luau",default="luau");args=parser.parse_args()
    args.out.mkdir(parents=True,exist_ok=True)
    raw=args.place.read_bytes();assert digest(raw)==PLACE_SHA,"unexpected frozen Place"
    root=ET.fromstring(raw);del raw
    art=root
    for n in ("StarterPlayer","StarterPlayerScripts","Client","art"):art=one(art,n)
    library=one(art,"MeshLibrary");hero=one(library,"HeroSurface04")
    libsrc,herosrc=source(library),source(hero)
    assert digest(libsrc.encode())==LIB_SHA and digest(herosrc.encode())==HERO_SHA
    legacy=args.legacy_test.read_bytes();assert digest(legacy)==TEST_SHA
    constants={s.targets[0].id:ast.literal_eval(s.value) for s in ast.parse(legacy).body
               if isinstance(s,ast.Assign) and isinstance(s.targets[0],ast.Name) and s.targets[0].id in ("ENGINE","ALLOCATOR","SCENARIOS")}
    assert len(constants)==3
    # Preserve the old successful synthetic entries with mesh handles. Only supply
    # the new child dependency; no C product group is exposed in the legacy lane.
    bootstrap='\nlocal childModule={}\nfunction script:WaitForChild(n) assert(n=="HeroSurface04");return childModule end\nlocal function require(x) assert(x==childModule);return {} end\n'
    before,mark,after=libsrc.partition("local acquire = Instance.new")
    assert mark and mark not in after
    compatibility=constants["ENGINE"]+bootstrap+before+constants["ALLOCATOR"]+mark+after+constants["SCENARIOS"]
    template=(ROOT/"engine.luau").read_text()
    assert all(template.count(k)==1 for k in ("--@PACKETS","--@HERO","--@LIBRARY"))
    fixture=template.replace("--@PACKETS",packet_setup(art,hero)).replace("--@HERO",herosrc).replace("--@LIBRARY",libsrc)
    assert fixture.count(herosrc)==1 and fixture.count(libsrc)==1
    ext=(ROOT/"scenarios.luau").read_text()
    stats={"frozenPlaceSha256":PLACE_SHA,"librarySha256":LIB_SHA,"heroSourceSha256":HERO_SHA,
           "legacyOracleSha256":TEST_SHA,"legacyLiteralSha256":{k:digest(v.encode()) for k,v in constants.items()},
           "legacyScenarioAsserts":constants["SCENARIOS"].count("assert("),"legacyAllocatorAsserts":constants["ALLOCATOR"].count("assert("),
           "changedOriginalAssertions":0,"excludedOriginalAssertions":0,"runs":[]}
    with tempfile.TemporaryDirectory() as folder:
        runner=Path(folder)/"case.luau"
        for case in ["original",*CASES]:
            runner.write_text(compatibility if case=="original" else "local testCase="+quoted(case)+"\n"+fixture+"\n"+ext)
            r=subprocess.run([args.luau,str(runner)],capture_output=True,text=True)
            log=(r.stdout+r.stderr).replace(str(runner),"case.luau")
            (args.out/(case+".log")).write_text(log)
            stats["runs"].append({"case":case,"exit":r.returncode,"assertionsPassed":r.returncode==0 and "PASS" in log,
                                  "logSha256":digest(log.encode())})
            print(case,r.returncode,log.splitlines()[-1:] or "")
        # Sensitivity controls use disposable broken copies only. Each must compile and
        # then fail at an assertion in the unchanged test tail, not at fixture startup.
        def change(text,old,new):
            assert text.count(old)==1,old
            return text.replace(old,new)
        mutants=[
            ("old-oracle-no-eviction",compatibility,constants["SCENARIOS"],
             "local function evictIdle(): boolean","local function evictIdle(): boolean\n if true then return false end"),
            ("no-negative-cache","local testCase=\"same-key\"\n"+fixture+"\n"+ext,ext,
             "(unavailable[cacheKey] or 0) <= now","true"),
            ("collapsed-lod-keys","local testCase=\"hero-image-and-lod\"\n"+fixture+"\n"+ext,ext,
             'local cacheKey = if lod then id .. "/" .. lod else id','local cacheKey = id'),
            ("clear-global-on-success","local testCase=\"same-key\"\n"+fixture+"\n"+ext,ext,
             "cache[cacheKey] = entry",'cache[cacheKey] = entry;script:SetAttribute("LastMeshError",nil)'),
        ]
        import re
        stats["negativeControls"]=[]
        for name,text,tail,old,new in mutants:
            mutated=change(text,old,new)
            runner.write_text(mutated)
            compile_result=subprocess.run(["luau-compile","--null",str(runner)],capture_output=True,text=True)
            assert compile_result.returncode==0,(name,compile_result.stderr)
            result=subprocess.run([args.luau,str(runner)],capture_output=True,text=True)
            log=(result.stdout+result.stderr).replace(str(runner),"case.luau")
            (args.out/(name+".log")).write_text(log)
            first=re.search(r"case\.luau:(\d+):",result.stderr)
            start=mutated[:mutated.rindex(tail)].count("\n")+1
            line=int(first[1]) if first else None
            observed=result.returncode!=0 and line is not None and line>=start
            assert observed,(name,line,start,log[-800:])
            stats["negativeControls"].append({"case":name,"compiled":True,"exit":result.returncode,
                                              "failedInScenario":observed,"scenarioLine":line-start+1})
            print("caught",name)
        (args.out/"results.json").write_text(json.dumps(stats,indent=2)+"\n")
        return int(not all(r["assertionsPassed"] for r in stats["runs"]))
if __name__=="__main__":raise SystemExit(main())
