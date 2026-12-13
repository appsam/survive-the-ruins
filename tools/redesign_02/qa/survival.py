"""Create a separate Studio client test. The two variants share the identical public command and observation code."""
from pathlib import Path
import subprocess,sys
def assemble():
    root=Path(__file__).parent
    src=(root/'free_day.luau').read_text()
    adapt=(root/'survival.luau').read_text()
    i=src.index('local function play()')
    a=src.index('    local stops={',i)
    b=src.index('\nend\ntask.spawn(function()',a)
    test=src[:i]+adapt+'\n'+src[i:a]+'    survive()'+src[b:]
    assert test.count('FreeDayResult')==2
    assert all(k not in test for k in ('PivotTo','SetPrimaryPartCFrame','Inventory.plan','world.commit','GRANT','_G.'))
    return test
if __name__=='__main__':
    output=Path(sys.argv[1])
    with output.open('x') as f:f.write(assemble())
    subprocess.run(['luau-compile','--null',str(output)],check=True)
