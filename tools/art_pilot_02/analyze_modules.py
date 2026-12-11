"""Only copies are given the lexical engine signatures. No source or runner assertions are suppressed."""
from pathlib import Path
import argparse, json, tempfile, subprocess
from build import HERE,sha
def check(linked,dest):
    prelude=(HERE/'tests/api.types.luau').read_bytes()
    modules=sorted(f for f in linked.glob('*.luau') if not f.name.endswith('.client.luau') and f.stem not in ['policy','adapter'])
    assert len(modules)==15
    evidence={'prelude':sha(prelude),'modules':{},'negative':[]}
    with tempfile.TemporaryDirectory() as tmp:
        for f in modules:
            payload=f.read_bytes()
            prefix,rest=payload.split(b'\n',1)
            assert prefix==b'--!strict'
            attach=f.stem in {'Entry','ImageFetch','Runtime','NativeVisual','Appearance'}
            view=prefix+b'\n'+(prelude if attach else b'')+rest
            assert (view.replace(prelude,b'',1) if attach else view)==payload
            (Path(tmp)/f.name).write_bytes(view)
            evidence['modules'][f.stem]={'frozen':sha(payload),'analysis':sha(view)}
        def analyze(files):
            return subprocess.run(['luau-analyze',*files],cwd=tmp,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
        r=analyze([f.name for f in modules])
        if r.returncode:
            print('\n'.join(l[:220] for l in r.stdout.splitlines() if 'Error:' in l)[:2400])
            raise RuntimeError('engine surface analysis failed')
        for source,before,after in [('NativeVisual','p.CanQuery=false','p.CanQuery="no"'),
             ('Appearance','p.TextureContent','p.UndefinedContent'),('Entry','game.CreatorType.Name','game.BadCreatorType.Name'),
             ('ImageFetch','provider:PreloadAsync','provider:PreloadUnsafe')]:
            f=Path(tmp)/(source+'.luau');original=f.read_text()
            assert before in original;f.write_text(original.replace(before,after))
            check=analyze([f.name]);assert check.returncode and 'TypeError:' in check.stdout,(before,check.stdout[:300])
            f.write_text(original)
            evidence['negative'].append({'case':after,'diagnostic':next(s[:180] for s in check.stdout.splitlines() if 'TypeError:' in s)})
        assert all(sha(f.read_bytes())==evidence['modules'][f.stem]['frozen'] for f in modules)
        dest.write_text(json.dumps(evidence,indent=2)+'\n')
        print('PASS 15 modules with scoped engine type environment, 4 rejected controls')
if __name__=='__main__':
    a=argparse.ArgumentParser();a.add_argument('linked',type=Path);a.add_argument('dest',type=Path)
    c=a.parse_args(); check(c.linked,c.dest)
