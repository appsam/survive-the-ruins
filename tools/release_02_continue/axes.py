"""Audit sampled Roblox Mesh coordinates against the approved source, before changing orientation."""
import argparse
import base64
import csv
import hashlib
import itertools
import json
import math
import struct
from compression import zstd
from pathlib import Path


def points(path, key):
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != key:
        raise ValueError(key)
    size = struct.unpack_from('<I', data, 12)[0]
    gltf = json.loads(data[20:20+size])
    primitive = gltf['meshes'][0]['primitives'][0]
    accessor = gltf['accessors'][primitive['attributes']['POSITION']]
    view = gltf['bufferViews'][accessor['bufferView']]
    start = 28+size+view.get('byteOffset',0)+accessor.get('byteOffset',0)
    assert accessor['componentType']==5126 and accessor['type']=='VEC3'
    return [struct.unpack_from('<3f',data,start+i*view.get('byteStride',12)) for i in range(accessor['count'])]


def compare(source, live, tol=.00005):
    # Neighbouring grid cells handle points on the rounding boundary.
    bins = {}
    def cell(p):
        return tuple(round(v/(tol*4)) for v in p)
    for point in source:
        bins.setdefault(cell(point),[]).append(point)
    nearby = sorted(itertools.product((-1,0,1),repeat=3), key=lambda t:sum(map(abs,t)))
    def hits(direction):
        count = 0
        for x,y,z in live:
            pos = x*direction,y,z*direction
            a,b,c = cell(pos)
            for u,v,w in nearby:
                group = bins.get((a+u,b+v,c+w))
                if group and any(max(abs(q[j]-pos[j]) for j in range(3))<=tol for q in group):
                    count += 1
                    break
        return count
    return hits(1),hits(-1)


def run(audit, singles, out):
    targets = json.loads((audit/'targets.json').read_text())
    plan = json.loads((audit/'world.json').read_text())
    rows = []
    for asset, keys in targets.items():
        path = audit/'bin'/(asset+'.json')
        if not path.exists():
            continue
        record = json.loads(path.read_text())
        assert record['asset']==asset
        buf = zstd.decompress(base64.b64decode(record['z']))
        sample = list(struct.iter_unpack('<fff',buf))
        assert len(sample)==record.get('samples',record['n'])
        for key in keys:
            assert plan['assets'][key] == asset
            native = plan['meshes'][key]['native']
            src = points(singles/(native+'.glb'),native)
            center = tuple((min(a) + max(a)) * .5 for a in zip(*src))
            src = [(x-center[0], y-center[1], z-center[2]) for x,y,z in src]
            raw, flipped = compare(src,sample)
            total = len(sample)
            verdict = ('symmetric_sample' if raw == flipped == total else
                       'yaw180' if flipped == total else 'identity' if raw==total else 'investigate')
            rows.append(dict(asset=asset,geometry=key,native=native,original=len(src),imported=record['n'],
                             samples=total,raw=raw,yaw180=flipped,verdict=verdict,
                             sampleSHA=hashlib.sha256(buf).hexdigest()))
    with out.open('w',newline='') as f:
        writer=csv.DictWriter(f,fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
    from collections import Counter
    print(len(rows),'rows',len(set(row['asset'] for row in rows)),'IDs',Counter(r['verdict'] for r in rows))
    for row in rows:
        if row['verdict'] in ('investigate','identity'):
            print(row['asset'],row['samples'],row['raw'],row['yaw180'])


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for name in ('audit','singles','out'):
        parser.add_argument(name,type=Path)
    args=parser.parse_args()
    run(args.audit,args.singles,args.out)
