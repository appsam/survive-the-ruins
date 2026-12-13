"""Physical containers only. Use the existing replicated boxes and never enable collision on render meshes."""
import re
from collections import Counter
from xml.etree import ElementTree as ET

def name(item):
    return item.findtext("Properties/*[@name='Name']")

def apply(root):
    [district] = [item for item in root.iter('Item') if name(item)=='RuinsDistrict']
    [buildings] = [item for item in district.findall("Item") if name(item)=='Buildings']
    result = []
    counts = Counter()
    for house in buildings.findall('Item'):
        [sites]=[item for item in house.findall("Item") if name(item)=='LootSites']
        for site in sites.findall('Item'):
            key=name(site)
            prefix=name(house)+'-'
            if not key.startswith(prefix) or not re.fullmatch(r'[SAB][0-9]{2}-BL[0-9]{2}-(CONTAINER|FLOOR)-[0-9]{2}',key):
                raise ValueError(key)
            props=site.find('Properties')
            flag=props.find("*[@name='CanCollide']")
            if site.get('class')!='Part' or flag.text!='false':
                raise ValueError(key)
            if '-FLOOR-' in key:
                counts['floor']+=1
                continue
            size=tuple(round(float(x.text),3) for x in props.find("*[@name='size']"))
            if size!=(2.8,1.8,1.9) or any(props.findtext("*[@name='"+attr+"']")!=v
                        for attr,v in [('Anchored','true'),('CanTouch','false'),('CanQuery','true'),('Transparency','0')]):
                raise ValueError(key)
            counts['box']+=1
            flag.text='true'
            result.append(key)
    if counts!={'box':210,'floor':104} or len(set(result))!=210:
        raise ValueError(counts)
    return sorted(result)
