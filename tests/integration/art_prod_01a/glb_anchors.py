"""Read S01 GLB anchors in world studs for native Studio import calibration."""
import argparse
import json
from pathlib import Path
import struct


def bounds(path):
    file = path.read_bytes()
    magic, version, length, json_size, chunk = struct.unpack_from("<4sIII4s", file)
    assert (magic, version, length, chunk) == (b"glTF", 2, len(file), b"JSON")
    doc = json.loads(file[20:20 + json_size])
    data = memoryview(file)[28 + json_size:]
    anchors = {}
    for node in doc["nodes"]:
        name = node["name"]
        if not (name.startswith("Apron S01-") or "soil plinth" in name):
            continue
        assert not any(k in node for k in ("matrix", "scale", "children"))
        x, y, z, w = node.get("rotation", [0, 0, 0, 1])
        matrix = ((1-2*(y*y+z*z), 2*(x*y-z*w), 2*(x*z+y*w)),
                  (2*(x*y+z*w), 1-2*(x*x+z*z), 2*(y*z-x*w)),
                  (2*(x*z-y*w), 2*(y*z+x*w), 1-2*(x*x+y*y)))
        tx = node.get("translation", [0, 0, 0])
        points = []
        for prim in doc["meshes"][node["mesh"]]["primitives"]:
            accessor = doc["accessors"][prim["attributes"]["POSITION"]]
            assert accessor["componentType"] == 5126 and accessor["type"] == "VEC3"
            view = doc["bufferViews"][accessor["bufferView"]]
            offset = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
            for i in range(accessor["count"]):
                pos = struct.unpack_from("<3f", data, offset + i * view.get("byteStride", 12))
                points.append([(tx[j] + sum(a*b for a,b in zip(matrix[j], pos))) / .28 for j in range(3)])
        limits = [(min(axis), max(axis)) for axis in zip(*points)]
        anchors[name] = {"center": [(lo+hi)/2 for lo,hi in limits], "size": [hi-lo for lo,hi in limits]}
    assert len(anchors) == 7
    return anchors


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("glb", type=Path)
    parser.add_argument("--studio-command", action="store_true",
                        help="emit the one-time Edit command for the native import")
    args = parser.parse_args()
    anchors = bounds(args.glb)
    if args.studio_command:
        rows = [anchors[f"Apron S01-BL{i:02d}"]["center"] for i in range(1, 7)]
        print("local expectedAprons={" + ",".join("{" + ",".join(map(str, row)) + "}" for row in rows) + "}")
        print(Path(__file__).with_name("prepare_native.luau").read_text(), end="")
    else:
        print(json.dumps(anchors, ensure_ascii=False, indent=2))
