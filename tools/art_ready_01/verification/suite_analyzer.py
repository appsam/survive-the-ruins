import json,sys,subprocess,os,hashlib
from pathlib import Path
from tempfile import TemporaryDirectory
here=Path(__file__).resolve().parent/'engine-types';sys.path.insert(0,str(here))
from compare_inputs import HERO
args=sys.argv[1:];real=os.environ['HERO_REAL_ANALYZER']
if HERO not in args:os.execv(real,[real,*args])
modules=json.loads(Path(os.environ['ART_MODULES']).read_text())
if not set(modules)<=set(args):raise ValueError('Expected all frozen ModuleScripts')
extra={k:hashlib.sha256(Path(k).read_bytes()).hexdigest()for k in args if k not in modules}
with TemporaryDirectory() as tmp:
 f=Path(tmp)/'manifest.json';f.write_text(json.dumps({'modules':modules,'runnerInputs':extra}))
 proc=subprocess.run([sys.executable,str(here/'analyze_view.py'),*args],env={**os.environ,'HERO_INPUT_MANIFEST':str(f)})
 sys.exit(proc.returncode)
