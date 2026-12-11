"""Verify rendered pixels, source provenance and every address used by the Roblox item plate atlas."""
import argparse
import base64
import hashlib
import json
from pathlib import Path
import struct
import subprocess
from xml.etree import ElementTree as ET

ROOT=Path(__file__).resolve().parents[3]
NAME="Properties/string[@name='Name']"
def frame_content_size(stream):
    """Roblox DecompressBuffer needs the original length in the zstd frame header."""
    assert stream[:4]==b"\x28\xb5\x2f\xfd"
    descriptor=stream[4]
    single=bool(descriptor & 32)
    count=(int(single),2,4,8)[descriptor>>6]
    if count==0:
        return None
    offset=5+int(not single)+(0,1,2,4)[descriptor & 3]
    size=int.from_bytes(stream[offset:offset+count],"little")
    return size+256 if count==2 else size

def verify(root,place,sheets):
    manifest=json.loads((root/'assets/source/art-prod-03/ui/render-sources.json').read_text())
    originals=root/'assets/source/skin/content05/exports'
    c_manifest=json.loads((root/'assets/source/art-prod-02/ui/render-manifest.json').read_text())
    expected=manifest["items"]
    assert set(expected)=={p.stem for p in originals.glob("*.glb")}
    canonical=json.loads((root/'docs/spec/data/content.json').read_text())['definitions']
    assert all(d["id"] in expected for d in canonical)
    tree=ET.parse(place); atlas,=(e for e in tree.iter('Item') if e.findtext(NAME)=='FieldPlates')
    seen=set();boxes=[]
    for page in atlas.findall('Item'):
        parts=sorted(page.findall("Item[@class='StringValue']"),key=lambda v:v.findtext(NAME))
        compressed=b''.join(base64.b64decode(p.findtext("Properties/string[@name='Value']"),validate=True) for p in parts)
        raw=subprocess.check_output(['zstd','-dq','--stdout'],input=compressed)
        width,height=struct.unpack_from("<HH",raw)
        assert frame_content_size(compressed)==len(raw)
        assert max(width,height)<=1024 and len(raw)==4+width*height*4
        if sheets:
            subprocess.run(["ffmpeg","-v","error","-y","-f","rawvideo","-pix_fmt","rgba","-s",f"{width}x{height}","-i","pipe:0","-frames:v","1",str(sheets/(page.findtext(NAME)+'.png'))],input=raw[4:],check=True)
        origins=set()
        for icon in page.findall("Item[@class='ImageLabel']"):
            id=icon.findtext(NAME);r=expected[id]
            assert id not in seen and page.findtext(NAME)==f"Page{r['page']}"
            seen.add(id)
            x=icon.find("Properties/Vector2[@name='ImageRectOffset']")
            size=icon.find("Properties/Vector2[@name='ImageRectSize']")
            x,y=int(x.findtext("X")),int(x.findtext("Y"))
            cell=manifest["cell"]
            assert (x,y) not in origins and (x,y)==(cell*r["col"],cell*r["row"])
            origins.add((x,y))
            assert int(size.findtext("X"))==int(size.findtext("Y"))==cell and x+cell<=width and y+cell<=height
            alpha=b"".join(raw[4+((y+j)*width+x)*4+3:4+((y+j)*width+x+cell)*4:4] for j in range(cell))
            outline=[i for i,v in enumerate(alpha) if v>=48];assert outline and max(alpha)>240,id
            xx=[i%cell for i in outline];yy=[i//cell for i in outline]
            span=max(max(xx)-min(xx)+1,max(yy)-min(yy)+1)
            assert cell*.78<=span<=cell*.88 and abs((max(xx)+min(xx)+1)/2-cell/2)<=3 and abs((max(yy)+min(yy)+1)/2-cell/2)<=3,(id,span)
            boxes.append(span)
            if r["source"]=="C02":
                assert r["sha256"]==c_manifest[id]["meshSha256"] and icon.find("Item/Properties/string[.='CSource']") is not None
            else:
                assert hashlib.sha256((root/r['sourceFile']).read_bytes()).hexdigest()==r["sha256"]
    assert seen==expected.keys()
    print(f"{len(seen)} rendered IDs; {len(canonical)} canonical definitions; {len(c_manifest)} C sources; visible silhouettes {min(boxes)}–{max(boxes)}px / {cell}px")

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("place",type=Path);parser.add_argument("--repo",type=Path,default=ROOT)
    parser.add_argument("--export-sheets",type=Path)
    a=parser.parse_args()
    if a.export_sheets:a.export_sheets.mkdir(parents=True,exist_ok=True)
    verify(a.repo,a.place,a.export_sheets)
