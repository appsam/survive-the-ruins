"""Run the existing 37 task checks; inspect Roblox-only modules under their pinned analysis view."""
from pathlib import Path
from tempfile import TemporaryDirectory
import sys,hashlib,json,shutil,subprocess,os,shlex,argparse
from xml.etree import ElementTree as X
p=argparse.ArgumentParser();p.add_argument('--repo',required=True,type=Path);p.add_argument('--place',required=True,type=Path);p.add_argument('--rojo',required=True,type=Path);p.add_argument('--out',required=True,type=Path);args=p.parse_args()
repo=args.repo.resolve();place=args.place.resolve();out=args.out.resolve();out.mkdir(exist_ok=True,parents=True)
root=Path(__file__).resolve().parent
def walk(parent,path=''):
 for n in parent.findall('Item'):
  key=path+n.findtext("Properties/string[@name='Name']")
  yield key,n
  yield from walk(n,key+'/')
def digest(data):return hashlib.sha256(data).hexdigest()
if digest(place.read_bytes())!='a227b3a2bc380a369a85d86800307a66fb45c3223f2bc4bc181fddb78e9c4121':raise ValueError('Unexpected product')
modules={};results=[]
with TemporaryDirectory() as scratch:
 temp=Path(scratch);flags=temp/'bin';flags.mkdir();all_sources=[]
 for key,n in walk(X.parse(place)):
  s=n.findtext("Properties/*[@name='Source']")
  if s is None:continue
  f=temp/'sources'/(key+'.luau');f.parent.mkdir(parents=True,exist_ok=True);f.write_text(s);all_sources.append(str(f))
  if n.get('class')=='ModuleScript':modules[key+'.luau']=digest(s.encode())
 if len(modules)!=84 or len(all_sources)!=95:raise ValueError('Source count mismatch')
 manifest=temp/'modules.json';manifest.write_text(json.dumps(modules))
 shim=flags/'luau-analyze'
 shim.write_text('#!/bin/sh\nexec '+shlex.join([sys.executable,str(root/'suite_analyzer.py')])+' "$@"\n');shim.chmod(0o755)
 env={**os.environ,'HERO_REAL_ANALYZER':shutil.which('luau-analyze'),'HERO_REAL_COMPILE':shutil.which('luau-compile'),'ART_MODULES':str(manifest),'PATH':str(flags)+os.pathsep+os.environ['PATH'],'PYTHONDONTWRITEBYTECODE':'1'}
 for row in json.loads((root/'suites.json').read_text()):
  key=row['name'];cmd=[str(place) if s=='$PLACE' else str(temp/'source.rbxlx') if s=='$BASE' else s for s in row['args']]
  if key=='rojo-build':cmd[0]=str(args.rojo.resolve())
  if cmd==['$COMPILE_FROZEN']:cmd=['luau-compile','--null',*all_sources]
  local={**env,'HERO_RECEIPT':str(out/(key+'-types.json'))}
  proc=subprocess.run(cmd,cwd=repo,env=local,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
  (out/(key+'.log')).write_text(proc.stdout)
  results.append({'test':key,'exit':proc.returncode,'args':row['args'],'usesPlace':'$PLACE'in row['args'] or key=='compile-sources','typeReceipt':Path(local['HERO_RECEIPT']).is_file()})
  print(key,proc.returncode,flush=True)
(out/'report.json').write_text(json.dumps(results,indent=2));sys.exit(int(any(r['exit']for r in results)))
