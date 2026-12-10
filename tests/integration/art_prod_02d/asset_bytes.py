"""Report data sizes of the local art containers, independent of Studio's allocator."""
import argparse
import base64
import hashlib
import json
import struct
from xml.etree import ElementTree as ET


def name(item):
    return item.findtext("Properties/string[@name='Name']")


def value(item):
    return item.findtext("Properties/string[@name='Value']")


def profile(place):
    folders = {name(node): node for node in ET.parse(place).iter("Item")
               if node.get("class") == "Folder" and name(node) in {"Icons","ProductIcons","ConsoleFrame","ProductMeshes","MeshPackets"}}
    result = {"atlases":{}, "meshPackets":{}}
    for key in ("Icons", "ProductIcons", "ConsoleFrame"):
        if key not in folders:
            continue
        text = value(next(item for item in folders[key].findall("Item") if name(item)=="Pixels"))
        packed = base64.b64decode(text,validate=True)
        w,h = struct.unpack_from("<HH",packed)
        result["atlases"][key] = {"width":w,"height":h,"rgbaBytes":w*h*4,"rleBytes":len(packed),"base64Bytes":len(text),
                                  "tileCount":len(folders[key].findall("Item[@class='ImageLabel']"))}
    for key in ("ProductMeshes","MeshPackets"):
        if key not in folders:
            continue
        geometry = [json.loads(value(node))["geometry"] for node in folders[key].iter("Item") if node.get("class")=="StringValue"]
        result["meshPackets"][key] = {"packetCount":len(geometry),"base64Bytes":sum(map(len,geometry)),
                                      "decodedPacketBytes":sum(len(base64.b64decode(g,validate=True)) for g in geometry),
                                      "uniqueGeometryHashes":len({hashlib.sha256(g.encode()).digest() for g in geometry})}
    return result


if __name__ == "__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("place")
    args=parser.parse_args()
    print(json.dumps(profile(args.place),indent=2))
