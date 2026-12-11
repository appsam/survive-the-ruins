"""Run tests outside the game. No external provider, secret, remote or live UI is used."""
import argparse, json, subprocess, tempfile, shutil, hashlib
from pathlib import Path
from build import HERE,REV,sha
def run(repo, build, dest):
    linked=build/'linked'
    report=json.loads((build/'link.json').read_bytes())
    assert report['revision']==REV and report['active']==False and report['candidate']==sha((build/'S01-PILOT02-DISABLED.rbxlx').read_bytes())
    dest.mkdir(exist_ok=True,parents=True)
    results={}
    with tempfile.TemporaryDirectory() as tmp:
        run=Path(tmp)
        for f in linked.glob('*.luau'):
            key=next(k for k in report['sources'] if k.endswith('/'+f.name.split('.')[0]))
            assert sha(f.read_bytes())==report['sources'][key]
            shutil.copy2(f,run/f.name)
        for name in ['check_images','check_dependencies']:
            (run/(name+'.luau')).write_bytes(subprocess.check_output(['git','-C',repo,'show',REV+':tools/art_pilot_01/candidate/'+name+'.luau']))
        shutil.copy2(HERE/'tests/policy.luau',run)
        allModules=''
        for module in ['PilotBindings','ApprovedCatalog','SourceHashes','Layout','LazyImage','DependencyGate','Selection','PresentationHost','Scope','NativeVisual','Appearance','Runtime']:
            allModules+='modules.'+module+'=(function()\n'+(run/(module+'.luau')).read_text()+'\nend)()\n'
        (run/'adapter.luau').write_text((HERE/'tests/adapter.luau').read_text().replace('-- MODULES',allModules))
        cases={'strict-pure':['luau-analyze']+[n+'.luau' for n in ['PilotBindings','Scope','Selection','LazyImage','PresentationHost','ApprovedCatalog','DependencyGate','SourceHashes','Layout','Registry']]}
        for n in ('check_images','check_dependencies','policy','adapter'): cases[n]=['luau',n+'.luau']
        for name,cmd in cases.items():
            proc=subprocess.run(cmd,cwd=tmp,text=True,stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
            (dest/(name+'.log')).write_text(proc.stdout)
            results[name]={'exit':proc.returncode,'command':cmd,'assertionGroups':proc.stdout.count('PASS\t')}
            print(name,proc.returncode,proc.stdout[-440:])
            if proc.returncode:raise RuntimeError(name)
        (dest/'tests.json').write_text(json.dumps({'suite':results,'candidate':report['candidate'],'engine':False,'network':False,'mode':'Luau CLI, mocks for transport, math and instances. No raster or physics.'},indent=2)+'\n')
if __name__=='__main__':
    p=argparse.ArgumentParser()
    for k in ('repo','build','dest'):p.add_argument('--'+k,type=Path,required=True)
    a=p.parse_args();run(a.repo,a.build,a.dest)
