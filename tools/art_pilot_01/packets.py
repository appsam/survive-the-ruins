"""Read frozen numeric Roblox environment chunks. Each row carries local vertices and a world pivot."""
import base64, hashlib, json, subprocess
from xml.etree import ElementTree as ET

def name(node):
    return node.findtext("Properties/string[@name='Name']")
def value(node):
    return node.findtext("Properties/string[@name='Value']")
def lods(model):
    for folder in ET.parse(model).iter('Item'):
        mode=name(folder)
        if mode not in ('Optimized','Distant'):
            continue
        values={name(node):value(node) for node in folder.findall('Item')}
        rows=json.loads(values.pop('Manifest'))
        parts=sorted((int(k),v) for k,v in values.items())
        assert [i for i,_ in parts]==list(range(1,len(parts)+1))
        data=subprocess.check_output(['zstd','-dc'],input=base64.b64decode(''.join(v for _,v in parts)))
        for row in rows:
            begin=row['offset']; length=row['nv']*32+row['nf']*12
            chunk=data[begin:begin+length];assert len(chunk)==length
            row['geometrySHA256']=hashlib.sha256(chunk).hexdigest()
        yield mode,rows,data
