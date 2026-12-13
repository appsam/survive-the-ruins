"""Use the same item rolls as the playable game. Does not simulate survival."""
import hashlib,json,sys,random,tempfile,subprocess,pathlib,uuid
from pathlib import Path
from playtest import mirror,sha
def run(place,out,source):
    rng=random.Random(10402)
    with tempfile.TemporaryDirectory() as t:
        folder=Path(t)
        names=mirror(place,folder)
        for module,export,extra in [('VerticalWorld','VerticalWorld','VerticalWorld.probeStream=stream'),('ResourceService','Resource','Resource.probeLoot=rollLoot')]:
            f=folder/(names[module]+'.luau')
            code=f.read_text()
            marker='return table.freeze('+export+')'
            assert code.count(marker)==1
            f.write_text(code.replace(marker,extra+'\n'+marker))
        seeds=[str(uuid.UUID(int=rng.getrandbits(128),version=4)) for i in range(10000)]
        (folder/'seeds.luau').write_text('return {'+','.join(map(json.dumps,seeds))+'}')
        (folder/'route_sample.luau').write_bytes(source.read_bytes())
        result=subprocess.check_output(['luau','route_sample.luau'],text=True,cwd=t)
        assert len(result.splitlines())==10
        out.write_text(result)
        out.with_suffix('.json').write_text(json.dumps(dict(place=sha(place.read_bytes()),seed=10402,seedTable=sha((folder/'seeds.luau').read_bytes()),fixtures=10000,scopes=['all first-generation rolls at each location, no drops or harvesting','no assumed travel time, damage, capacity or spending. Each feasibility column is independent.']),indent=2))
        print(result)
if __name__=='__main__':run(*map(Path,sys.argv[1:]))
