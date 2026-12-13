"""First proposed opt-in tranche. Never uploads or requests permission."""
from pathlib import Path
import csv,sys,json,hashlib
def choose(root):
    def rows(k):
        with (root/(k+'.csv')).open() as f:return list(csv.DictReader(f))
    active=['S01/Optimized/047','S02/Optimized/057']
    models=['FAC-01','FAC-14','FAC-06','TOOL-02','TOOL-07','ENEMY-WALKER']
    active+= [f'{name}/{lod}' for name in models for lod in ['LOD0','LOD1']]
    active+= ['FieldPlates/Page3','DetailPlates/TOOL-02','DetailPlates/TOOL-07']
    uses={r['key']:r for r in rows('uses')}
    wanted=set()
    for name in active:
        r=uses[name]
        wanted.add(r['sha256'])
        if r['material'].startswith('{'):wanted.update(json.loads(r['material']).values())
    files=rows('unique')
    selected=[r for r in files if r['sha256'] in wanted and not r['reuseKey']]
    assert {r['sha256'] for r in selected}<=set(r['sha256'] for r in rows('approval'))
    assert len(wanted)==sum(r['sha256'] in wanted for r in files)
    for r in selected:
        assert hashlib.sha256((root/'files'/r['file']).read_bytes()).hexdigest()==r['sha256']
    with (root/'first-only.csv').open('w',newline='') as f:
        w=csv.DictWriter(f,fieldnames=list(selected[0]))
        w.writeheader();w.writerows(selected)
    n=sum(r['kind']=='Mesh' for r in selected)
    result=dict(files=len(selected),meshes=n,models=n,images=len(selected)-n,
                resources=len(selected)+n,bytes=sum(int(r['bytes']) for r in selected),bindings=active,
                owner="11384580889",onlyUniverse="10785089729",onlyPlace="134180887388155",
                expectedPrice=0,restricted=True,rights="PENDING",approval=False)
    (root/'proposal.json').write_text(json.dumps(result,indent=2))
    print(result)
if __name__=='__main__':
    choose(Path(sys.argv[1]))
