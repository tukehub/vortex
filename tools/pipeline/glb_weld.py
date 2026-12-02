"""Weld exact duplicate vertices in a GLB, in place.

  python3 tools/pipeline/glb_weld.py godot/assets/cities/*/roads.glb

The street meshes are written quad by quad, each quad with its own four
corners: where two quads meet, the shared corners exist twice with the same
position, normal and UV. Merging vertices whose every attribute is
bit-identical, and pointing the indices at the survivors, removes those
copies without changing a single triangle or attribute value. Primitives
must be indexed, non-sparse and attribute-interleave free (the pipeline's
own output); anything else is left as it was.
"""
import json
import struct
import sys

import numpy as np

CT = {5126: '<f4', 5123: '<u2', 5125: '<u4', 5121: '<u1', 5122: '<i2', 5120: '<i1'}
NC = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}


def read(path):
    data = open(path, 'rb').read()
    magic, version, _length = struct.unpack('<4sII', data[:12])
    assert magic == b'glTF' and version == 2
    jlen = struct.unpack('<I', data[12:16])[0]
    doc = json.loads(data[20:20 + jlen])
    off = 20 + jlen
    blen = struct.unpack('<I', data[off:off + 4])[0]
    return doc, data[off + 8:off + 8 + blen]


def accessor_array(doc, binc, i):
    a = doc['accessors'][i]
    bv = doc['bufferViews'][a['bufferView']]
    dt = np.dtype(CT[a['componentType']])
    n = NC[a['type']]
    start = bv.get('byteOffset', 0) + a.get('byteOffset', 0)
    stride = bv.get('byteStride', dt.itemsize * n)
    return np.ndarray((a['count'], n), dtype=dt, buffer=binc, offset=start, strides=(stride, dt.itemsize)).copy()


def weld(path):
    doc, binc = read(path)
    if any('sparse' in a for a in doc['accessors']):
        print(f'{path}: sparse accessors, skipped')
        return
    arrays = {}       # accessor index -> new numpy data
    before = after = 0
    for mesh in doc['meshes']:
        for prim in mesh['primitives']:
            if 'indices' not in prim or prim.get('mode', 4) != 4 or 'targets' in prim:
                continue
            names = sorted(prim['attributes'])
            attrs = [accessor_array(doc, binc, prim['attributes'][k]) for k in names]
            rows = np.ascontiguousarray(np.hstack([a.view(np.uint8).reshape(len(a), -1) for a in attrs]))
            key = rows.view(np.dtype((np.void, rows.shape[1]))).ravel()
            _, first, inverse = np.unique(key, return_index=True, return_inverse=True)
            # Keep the survivors in their original order (stable, cache friendly).
            order = np.argsort(first)
            rank = np.empty_like(order)
            rank[order] = np.arange(len(order))
            keep = first[order]
            remap = rank[inverse.ravel()]
            before += len(key)
            after += len(keep)
            for k, a in zip(names, attrs):
                arrays[prim['attributes'][k]] = a[keep]
            idx = accessor_array(doc, binc, prim['indices']).ravel()
            new_idx = remap[idx]
            arrays[prim['indices']] = new_idx.astype(np.uint16 if len(keep) < 65536 else np.uint32).reshape(-1, 1)
    if after == before:
        print(f'{path}: nothing to weld')
        return
    # Rebuild the binary buffer: every accessor gets its own tight view.
    out = bytearray()
    views = []
    for i, a in enumerate(doc['accessors']):
        data = arrays.get(i)
        if data is None:
            data = accessor_array(doc, binc, i)
        if i in arrays and doc['accessors'][i].get('componentType') in (5123, 5125) and NC[a['type']] == 1:
            a['componentType'] = 5123 if data.dtype == np.uint16 else 5125
        while len(out) % 4:
            out.append(0)
        raw = np.ascontiguousarray(data).tobytes()
        view = {'buffer': 0, 'byteOffset': len(out), 'byteLength': len(raw)}
        old_view = doc['bufferViews'][a['bufferView']]
        if 'target' in old_view:
            view['target'] = old_view['target']
        views.append(view)
        out += raw
        a['bufferView'] = i
        a['byteOffset'] = 0
        a['count'] = len(data)
        if 'min' in a and NC[a['type']] <= 4 and data.dtype.kind == 'f':
            a['min'] = data.min(axis=0).tolist()
            a['max'] = data.max(axis=0).tolist()
    assert not any(k in doc for k in ('images',)) or all('bufferView' not in im for im in doc.get('images', [])), 'embedded images not handled'
    doc['bufferViews'] = views
    doc['buffers'] = [{'byteLength': len(out)}]
    j = json.dumps(doc, separators=(',', ':')).encode()
    j += b' ' * ((4 - len(j) % 4) % 4)
    while len(out) % 4:
        out.append(0)
    total = 12 + 8 + len(j) + 8 + len(out)
    with open(path, 'wb') as f:
        f.write(struct.pack('<4sII', b'glTF', 2, total))
        f.write(struct.pack('<I4s', len(j), b'JSON') + j)
        f.write(struct.pack('<I4s', len(out), b'BIN\0') + bytes(out))
    print(f'{path}: {before} -> {after} vertices ({(before - after) / before * 100:.0f}% fewer)')


if __name__ == '__main__':
    for p in sys.argv[1:]:
        weld(p)
