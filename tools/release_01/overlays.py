"""Bind reviewed B and D outputs, with a client-only launch gate identical to the private host."""
from pathlib import Path
import xml.etree.ElementTree as ET
import runpy,json
from art_pilot_02.build import nodes,readsrc,CLIENT,ART,patch
HERE=Path(__file__).resolve().parent
def integrate(root,idx,native):
    # Never change the v5 receiver or spoof an Identity to gain Native access.
    source=readsrc(idx[ART+'Scene']).text
    gate=source.split('--!strict')[0]
    assert 'game.GameId==10785089729' in gate and 'LocalPlayer.UserId~=11384580889' in gate
    if native:
        d=runpy.run_path(str(HERE/'ux/apply.py'))
        outcome=d['apply'](root)
        assert len(outcome)==13
        b=runpy.run_path(str(HERE/'world/attach.py'))
        info=b['attach'](ET.ElementTree(root),HERE/'world/WorldPlan.json')
        entry=readsrc(dict(nodes(root))['/StarterPlayer/StarterPlayerScripts/ReleaseWorld'])
        entry.text='--!strict\n'+gate+entry.text.removeprefix('--!strict\n')
        print('bindings',info)
