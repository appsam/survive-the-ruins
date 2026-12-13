"""Attach a single server-side study to a new, isolated local-only Studio copy."""
from pathlib import Path
import sys,hashlib,xml.etree.ElementTree as ET
def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()
def study(place,target,scenario):
    assert target.parent==place.parent and not target.exists() and target.name.startswith('QA-')
    assert scenario in ('gate','worker','rotation')
    code=Path(__file__).with_name(scenario+'.server.luau').read_text()
    root=ET.parse(place)
    def scripts(x):
        return {i.findtext("Properties/string[@name='Name']"):i.find("Properties/*[@name='Source']") for i in x.iter('Item') if i.find("Properties/*[@name='Source']") is not None}
    nodes=scripts(root)
    assert 'local store = MemoryDataStore(unixMs)' in nodes['Main'].text
    before={n:v.text for n,v in nodes.items()}
    nodes['Main'].text+='\nif game.GameId==0 and game.PlaceId==0 and RunService:IsStudio() then\n'+code+'\nend\n'
    with target.open('xb') as f:root.write(f,encoding='utf-8')
    assert [n for n,v in scripts(ET.parse(target)).items() if v.text!=before[n]]==['Main']
    print('Studio study only',scenario,digest(place),digest(target))
if __name__=='__main__':study(Path(sys.argv[1]),Path(sys.argv[2]),sys.argv[3])
