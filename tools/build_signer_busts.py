"""Busts of the signers of the Declaration of Independence for Vlorë's
Independence Museum, from Mad_Lobster_Workshop's CC BY 4.0 "1800s Male Busts
Type A" (generic Victorian busts, not likenesses of the signers).

Source: https://sketchfab.com/3d-models/d43a98d302f04117a20e1148199a5cd3
Author: Mad_Lobster_Workshop, licensed CC BY 4.0.
Download the GLB from that page (a Sketchfab account is needed), then:

  python3 tools/build_signer_busts.py source.glb

Plain Python (numpy, Pillow). Keeps the bust's three poses (Bust_1..3, its
"Bronze Patina", "Pose 02" and "Pose 03" meshes), each on its own node at the
origin, base at y = 0, face toward -Z, at the source's 0.5 m. The bronze
patina's maps go out at 1024 px beside the GLB as JPEGs; the poses share its
UV layout. Writes godot/assets/landmarks/signers/.
"""
import hashlib
import io
import sys
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from import_cheetah import Writer, accessor, load_glb  # noqa: E402

SOURCE_SHA256 = 'cc8675535ae4218179ef3a8845fbc555d334518b9bab716a6fafa5fba9c9307b'
OUT = Path(__file__).resolve().parents[1] / 'godot' / 'assets' / 'landmarks' / 'signers'
POSES = {'Bust_1': 'Object_8', 'Bust_2': 'Object_10', 'Bust_3': 'Object_12'}
PATINA = '1800s_Male_Bust_Type_A_Bronze_Patina'
SIZE = 1024


def mesh_of(doc, blob, node_name):
    node = next(n for n in doc['nodes'] if n.get('name') == node_name)
    prim = doc['meshes'][node['mesh']]['primitives'][0]
    at = prim['attributes']
    pos = accessor(doc, blob, at['POSITION']).astype(float)
    nor = accessor(doc, blob, at['NORMAL']).astype(float)
    uv = accessor(doc, blob, at['TEXCOORD_0']).astype(float)
    tri = accessor(doc, blob, prim['indices']).astype(np.int64).reshape(-1, 3)
    return {'pos': pos, 'nor': nor, 'uv': uv, 'tri': tri}


def main():
    if len(sys.argv) != 2:
        raise SystemExit('Expected: source.glb')
    source = Path(sys.argv[1])
    digest = hashlib.sha256(source.read_bytes()).hexdigest()
    if digest != SOURCE_SHA256:
        print('warning: source SHA-256 %s differs from the pinned %s' % (digest, SOURCE_SHA256))
    doc, blob = load_glb(source)
    OUT.mkdir(parents=True, exist_ok=True)
    w = Writer()
    w.doc['asset']['generator'] = 'Vortex tools/build_signer_busts.py'
    w.doc['nodes'][0]['name'] = 'SignerBusts'
    diff = w.texture('signer_bust_diff.jpg')
    mr = w.texture('signer_bust_mr.jpg')
    nor = w.texture('signer_bust_nor.jpg')
    w.material('bronze_patina', {'pbrMetallicRoughness': {'baseColorTexture': {'index': diff},
                                                          'metallicRoughnessTexture': {'index': mr},
                                                          'metallicFactor': 1.0, 'roughnessFactor': 1.0},
                                 'normalTexture': {'index': nor}})
    for name, node in POSES.items():
        part = mesh_of(doc, blob, node)
        # Face toward -Z (the source looks along +Z), base on y = 0.
        part['pos'] = part['pos'] * [-1.0, 1.0, -1.0]
        part['nor'] = part['nor'] * [-1.0, 1.0, -1.0]
        part['pos'][:, 1] -= part['pos'][:, 1].min()
        w.node(name, [('bronze_patina', part)])
        lo, hi = part['pos'].min(0), part['pos'].max(0)
        print('%s: %d triangles, %s .. %s m' % (name, len(part['tri']), np.round(lo, 3), np.round(hi, 3)))
    w.save(OUT / 'signer_busts.glb')
    material = next(m for m in doc['materials'] if m['name'] == PATINA)
    pbr = material['pbrMetallicRoughness']
    for suffix, tex in (('diff', pbr['baseColorTexture']['index']), ('mr', pbr['metallicRoughnessTexture']['index']),
                        ('nor', material['normalTexture']['index'])):
        view = doc['bufferViews'][doc['images'][doc['textures'][tex]['source']]['bufferView']]
        start = view.get('byteOffset', 0)
        img = Image.open(io.BytesIO(blob[start:start + view['byteLength']])).convert('RGB')
        img.resize((SIZE, SIZE), Image.LANCZOS).save(OUT / f'signer_bust_{suffix}.jpg', quality=88)
    print('wrote', OUT)


if __name__ == '__main__':
    main()
