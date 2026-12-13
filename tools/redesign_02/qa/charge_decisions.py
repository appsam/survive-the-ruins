"""Paired tests against the last layout-only control. Loads both real RobotService modules."""
import tempfile,sys,subprocess,json
from pathlib import Path
from playtest import mirror,sha

def probe(place,src):
    with tempfile.TemporaryDirectory() as t:
        base=Path(t)
        mirror(place,base)
        (base/'choices.luau').write_text(src)
        raw=subprocess.check_output(['luau','choices.luau'],cwd=base,text=True,timeout=90)
        out={}
        for l in raw.splitlines():
            row=l.split('\t')
            if len(row)==7:
                assert row[0] not in out
                out[row[0]]=[row[1],row[2],int(row[3]),float(row[4]),int(row[5]),int(row[6])]
        assert len(out)==291
        return out

def run(control,candidate,repo,out):
    source=(repo/'tests/unit/proto06/robot_spec.luau').read_text().split('local function workAndDelivery()')[0]
    source+=Path(__file__).with_suffix('.luau').read_text()
    a,b=probe(control,source),probe(candidate,source)
    assert a.keys()==b.keys()
    changes=[k for k in b if a[k][:4]!=b[k][:4]]
    result=dict(kind="local server service, simulated clock/callbacks/paths",control=sha(control.read_bytes()),place=sha(candidate.read_bytes()),
        caseSHA=sha(source.encode()),cases=len(a),differences=changes,fields=['activity','station','energy','x','requests','cancelled'],
        before=a,after=b,chargeDifferences=[k for k in b if a[k][1:4]!=b[k][1:4]],
        reason="Inaccessible node is now rejected before reservation in wall-200 and wall-948000.")
    out.write_text(json.dumps(result,indent=1)+'\n')
    print(len(a),'cases.',len(changes),'differences.')
    for k in changes[:12]+['tie','forced-powered-far','unreachable-far','manual-200','many-200','remove-960000','long-dock']:
        print(k,a[k],b[k])
    # Charging decisions, coordinates and battery use must not change. In the two
    # wall cases the new preflight is required to reject an impossible harvest
    # path before reserving the tree, instead of losing a tick moving into it.
    assert set(changes)=={'wall-200','wall-948000'}
    for k in changes:
        assert a[k][0]=='MOVING' and b[k][0]=='NO_PATH' and a[k][1:4]==b[k][1:4]
    assert all(b[k][1:4]==a[k][1:4] for k in b)
    assert b["tie"][1]=="a" and b["forced-powered-far"][1]=="b" and b["long-dock"][1]=="a"
    assert b["unreachable-far"][1]=="-" and b["many-200"][-2]<a["many-200"][-2]
if __name__=='__main__':run(*map(Path,sys.argv[1:]))
