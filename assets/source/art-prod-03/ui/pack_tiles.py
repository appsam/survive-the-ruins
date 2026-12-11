"""Store the transparent FieldLibrary contact sheets in independently loadable local atlas pages."""
import argparse
import base64
import json
import struct
import subprocess
from pathlib import Path
from xml.etree import ElementTree as ET

def item(parent, kind, name):
    out=ET.SubElement(parent,"Item",{"class":kind})
    props=ET.SubElement(out,"Properties")
    ET.SubElement(props,"string",name="Name").text=name
    return out,props

def vector(props,name,x,y):
    rect=ET.SubElement(props,"Vector2",name=name)
    ET.SubElement(rect,"X").text=str(x)
    ET.SubElement(rect,"Y").text=str(y)

def normalize_page(pixels, width, height, entries, cell, occupancy):
    # A rig can have authored helper vertices outside its visible silhouette.
    # Size by the rendered alpha contour; retain two anti-aliased edge pixels.
    out=bytearray(len(pixels))
    for info in entries.values():
        left=info["col"]*cell
        top=info["row"]*cell
        tile=b"".join(pixels[((top+y)*width+left)*4:((top+y)*width+left+cell)*4] for y in range(cell))
        visible=[i for i,alpha in enumerate(tile[3::4]) if alpha>=16]
        if not visible: raise ValueError("Empty rendered model")
        x0=max(0,min(i%cell for i in visible)-2)
        y0=max(0,min(i//cell for i in visible)-2)
        x1=min(cell,max(i%cell for i in visible)+3)
        y1=min(cell,max(i//cell for i in visible)+3)
        w,h=x1-x0,y1-y0
        scale=(cell*occupancy+4)/max(w,h)
        target_w,target_h=max(1,round(w*scale)),max(1,round(h*scale))
        vf=f"crop={w}:{h}:{x0}:{y0},scale={target_w}:{target_h}:flags=lanczos,pad={cell}:{cell}:(ow-iw)/2:(oh-ih)/2:color=black@0"
        result=subprocess.check_output(["ffmpeg","-v","error","-f","rawvideo","-pix_fmt","rgba","-s",f"{cell}x{cell}","-i","pipe:0","-vf",vf,"-frames:v","1","-f","rawvideo","-pix_fmt","rgba","pipe:1"],input=tile)
        for y in range(cell):
            idx=((top+y)*width+left)*4
            out[idx:idx+cell*4]=result[y*cell*4:(y+1)*cell*4]
    return out


def build(plates, target):
    rows=json.loads((plates/"render-sources.json").read_text())
    root=ET.Element("roblox",version="4");folder,_=item(root,"Folder","FieldPlates")
    cell=rows["cell"]
    for page in sorted({r["page"] for r in rows["items"].values()}):
        group,_=item(folder,"Folder",f"Page{page}")
        keys={k:r for k,r in rows["items"].items() if r["page"]==page}
        width=rows["columns"]*cell;height=(max(r["row"] for r in keys.values())+1)*cell
        src=plates/f"Page{page}.png"
        pixels=subprocess.check_output(["ffmpeg","-v","error","-i",str(src),"-frames:v","1","-f","rawvideo","-pix_fmt","rgba","pipe:1"])
        if len(pixels)!=width*height*4:raise ValueError(src)
        stream=struct.pack("<HH",width,height)+normalize_page(pixels,width,height,keys,cell,rows["occupancy"])
        compressed=subprocess.check_output(["zstd","-q","-10","--stdout",f"--stream-size={len(stream)}"],input=stream)
        # Small values avoid per-property size limits in Studio/serialization.
        for i,start in enumerate(range(0,len(compressed),120000),1):
            _,part=item(group,"StringValue",f"Pixels{i:02}")
            ET.SubElement(part,"string",name="Value").text=base64.b64encode(compressed[start:start+120000]).decode()
        for content,r in keys.items():
            rect,props=item(group,"ImageLabel",content)
            vector(props,"ImageRectOffset",cell*r["col"],cell*r["row"])
            vector(props,"ImageRectSize",cell,cell)
            if r["source"]=="C02":item(rect,"BoolValue","CSource")
    ET.ElementTree(root).write(target,encoding="utf-8")

if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("plates",type=Path);cli.add_argument("target",type=Path)
    args=cli.parse_args();build(args.plates,args.target)
