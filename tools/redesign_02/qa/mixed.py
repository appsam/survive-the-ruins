"""Read-only CLI probe for the four Notion AUD-10 load profiles. No published services."""
import sys,subprocess,json,tempfile
from pathlib import Path
from playtest import mirror, sha

def run(place,repo,out,count,steps=120,profile=False):
    with tempfile.TemporaryDirectory() as d:
        root=Path(d)
        mirror(place,root)
        fake=repo/'tests/unit/core05/FakeDataStore.luau'
        entry=Path(__file__).with_name('mixed.testcase.luau')
        for source in (fake,entry):
            (root/source.name).write_bytes(source.read_bytes())
        samples=[]
        for n in range(count):
            args=['luau']+(['--profile=1000'] if profile else [])+[entry.name,'-a',str(steps)]
            try:
                x=subprocess.run(args,cwd=root,capture_output=True,text=True,timeout=180)
            except subprocess.TimeoutExpired as exc:
                out.with_suffix('.timeout').write_bytes(exc.stdout or b'')
                raise
            if profile and (root/'profile.out').exists():
                out.with_suffix('.profile').write_text((root/'profile.out').read_text().replace(str(root),'$MIRROR'))
            if x.returncode:
                print(x.stdout[-120:],x.stderr[:850])
                raise SystemExit(x.returncode)
            for line in x.stdout.splitlines():
                if not line.startswith(('P1\t','P2\t','P3\t','P4\t')):continue
                p,*numbers,v=line.split('\t')
                row=dict(zip(('enemies','robots','facilities','low','high','endingRobots','endingFacilities','activeMs','revisions','paths','median','p95','max'),map(float,numbers),strict=True))
                print(n,p,*(round(row[k],3) for k in ('low','high','endingRobots','activeMs','revisions','paths','median','p95','max')),flush=True)
                samples.append(dict(profile=p,run=n,**row,frames=list(map(float,v.split(',')))))
            assert len(samples)==4*(n+1)
        data=dict(steps=steps,profiler=profile,place=sha(place.read_bytes()),driver=sha(entry.read_bytes()),samples=samples,
            scope='Live server services extracted from Place, synthetic initial counts, flat clear map and immediate paths. 50 ms memory-clock steps per row. CPU wall durations only. No physics, network, player or renderer.')
        out.write_text(json.dumps(data,indent=2)+'\n')
if __name__=='__main__':run(*map(Path,sys.argv[1:4]),int(sys.argv[4]),int(sys.argv[5]) if len(sys.argv)>5 else 120,"--profile" in sys.argv)
