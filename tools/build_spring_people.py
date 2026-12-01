"""People filling bottles at Luani, Vlorë's lion spring at Rrapi: three of
Renderpeople's free rigged scans (CC BY 4.0) made light enough for phones.

Sources (download each GLB from its page; a Sketchfab account is needed):
  eric     https://sketchfab.com/3d-models/a46bc9f67aaa415bb4f3241eef900e7f  "Eric Rigged 001"
  carla    https://sketchfab.com/3d-models/acf520f450d14dd799f98a6fede3edf5  "Carla Rigged 001"
  claudia  https://sketchfab.com/3d-models/c659bd0accab47c6bbe390cf822a2b92  "Claudia Rigged 002"
Author: Renderpeople, licensed CC BY 4.0.

  python3 tools/build_spring_people.py eric.glb carla.glb claudia.glb

Plain Python (Pillow). The mesh, skin and skeleton are kept as they are (the
game poses the bones, rrapi_fountain.gd); the embedded maps go out beside
each GLB as JPEGs, colour at 1024 px and normal at 512 px, and the GLB
refers to them by name. Writes godot/assets/models/people/.
"""
import hashlib
import io
import json
import struct
import sys
from pathlib import Path

from PIL import Image

OUT = Path(__file__).resolve().parents[1] / 'godot' / 'assets' / 'models' / 'people'
NAMES = ['eric', 'carla', 'claudia']
SHA256 = {'eric': '5fd39ba813c5c5f40bc2ec1ccb29a81f80c703bec0c863847f3beea99ba8ae5e',
          'carla': '703c65fe8ac02134d6ad189f7c78be12780f24b23c72808d9fefe4fee8f03ec7',
          'claudia': '4567aaaf7338b98ff2e057ecb1269c9ee2147ae298f7133a2170eba7714fabf0'}
SIZES = {'diff': 1024, 'nor': 512}


def load(path):
    data = Path(path).read_bytes()
    if data[:4] != b'glTF':
        raise SystemExit('not a GLB: ' + str(path))
    n = struct.unpack('<I', data[12:16])[0]
    doc = json.loads(data[20:20 + n])
    off = 20 + n
    m = struct.unpack('<I', data[off:off + 4])[0]
    return doc, data[off + 8:off + 8 + m]


def save(path, doc, blob):
    blob = bytes(blob) + b'\x00' * (-len(blob) % 4)
    doc['buffers'] = [{'byteLength': len(blob)}]
    js = json.dumps(doc, separators=(',', ':')).encode()
    js += b' ' * (-len(js) % 4)
    out = struct.pack('<III', 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(blob))
    out += struct.pack('<II', len(js), 0x4E4F534A) + js + struct.pack('<II', len(blob), 0x004E4942) + blob
    Path(path).write_bytes(out)


def convert(name, source):
    digest = hashlib.sha256(Path(source).read_bytes()).hexdigest()
    if digest != SHA256[name]:
        print('warning: %s SHA-256 %s differs from the pinned %s' % (name, digest, SHA256[name]))
    doc, blob = load(source)
    material = doc['materials'][0]
    roles = {doc['textures'][material['pbrMetallicRoughness']['baseColorTexture']['index']]['source']: 'diff'}
    if 'normalTexture' in material:
        roles[doc['textures'][material['normalTexture']['index']]['source']] = 'nor'
    image_views = set()
    for i, img in enumerate(doc['images']):
        role = roles.get(i)
        view = doc['bufferViews'][img['bufferView']]
        image_views.add(img['bufferView'])
        start = view.get('byteOffset', 0)
        if role is None:
            raise SystemExit('%s: unexpected image %d' % (name, i))
        pic = Image.open(io.BytesIO(blob[start:start + view['byteLength']])).convert('RGB')
        pic = pic.resize((SIZES[role], SIZES[role]), Image.LANCZOS)
        pic.save(OUT / f'{name}_{role}.jpg', quality=86)
        doc['images'][i] = {'uri': f'{name}_{role}.jpg'}
    # Repack the buffer without the images' views.
    remap, views, out = {}, [], bytearray()
    for k, view in enumerate(doc['bufferViews']):
        if k in image_views:
            continue
        start = view.get('byteOffset', 0)
        while len(out) % 4:
            out.append(0)
        piece = dict(view, byteOffset=len(out))
        out.extend(blob[start:start + view['byteLength']])
        remap[k] = len(views)
        views.append(piece)
    doc['bufferViews'] = views
    for acc in doc['accessors']:
        if 'bufferView' in acc:
            acc['bufferView'] = remap[acc['bufferView']]
    doc['asset']['generator'] = 'Vortex tools/build_spring_people.py'
    save(OUT / f'{name}.glb', doc, out)
    print('%s: %d kB mesh and skin, maps %s' % (name, len(out) // 1024, sorted(roles.values())))


def main():
    if len(sys.argv) != 1 + len(NAMES):
        raise SystemExit('Expected: eric.glb carla.glb claudia.glb')
    OUT.mkdir(parents=True, exist_ok=True)
    for name, source in zip(NAMES, sys.argv[1:]):
        convert(name, source)


if __name__ == '__main__':
    main()
