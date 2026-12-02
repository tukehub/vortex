"""What a Godot 4 .pck holds, biggest first, and totals by kind and folder.

  python3 tools/pck_report.py game.pck [--top 40] [--json out.json]
  python3 tools/pck_report.py --compare before.json after.json
"""
import argparse
import collections
import json
import struct
import sys


def entries(path):
    with open(path, 'rb') as f:
        if f.read(4) != b'GDPC':
            raise SystemExit('not a pck')
        version, _maj, _min, _pat = struct.unpack('<4I', f.read(16))
        flags = 0
        base = 0
        if version >= 2:
            flags, base = struct.unpack('<IQ', f.read(12))
        f.read(16 * 4)
        if version >= 3:
            dir_offset = struct.unpack('<Q', f.read(8))[0]
            f.seek(dir_offset)
        count = struct.unpack('<I', f.read(4))[0]
        out = []
        for _ in range(count):
            n = struct.unpack('<I', f.read(4))[0]
            name = f.read(n).rstrip(b'\0').decode('utf-8', 'replace')
            offset, size = struct.unpack('<QQ', f.read(16))
            f.read(16)
            if version >= 2:
                f.read(4)
            out.append((name, size))
        return out


def kind(name):
    n = name.lower()
    for ext in ['.ctex', '.scn', '.res', '.mesh', '.sample', '.oggvorbisstr', '.mp3str', '.fontdata', '.gdc', '.gd', '.bin', '.json', '.png', '.jpg', '.hdr', '.exr', '.glb', '.import', '.remap']:
        if n.endswith(ext):
            return ext
    return n.rsplit('.', 1)[-1] if '.' in n else '?'


def report(path, top, out):
    rows = entries(path)
    total = sum(s for _, s in rows)
    if out:
        json.dump({'total': total, 'files': dict(rows)}, open(out, 'w'))
    by_kind = collections.Counter()
    by_dir = collections.Counter()
    for name, size in rows:
        by_kind[kind(name)] += size
        parts = name.replace('res://', '').split('/')
        by_dir['/'.join(parts[:3]) if parts[0] == '.godot' else '/'.join(parts[:2])] += size
    print(f'{path}: {len(rows)} files, {total / 1048576:.1f} MB')
    print('\nby kind:')
    for k, v in by_kind.most_common(15):
        print(f'  {v / 1048576:8.2f} MB  {k}')
    print('\nby folder:')
    for k, v in by_dir.most_common(25):
        print(f'  {v / 1048576:8.2f} MB  {k}')
    print(f'\ntop {top}:')
    for name, size in sorted(rows, key=lambda r: -r[1])[:top]:
        print(f'  {size / 1048576:8.2f} MB  {name}')


def compare(a, b):
    A, B = json.load(open(a)), json.load(open(b))
    print(f"total {A['total'] / 1048576:.1f} MB -> {B['total'] / 1048576:.1f} MB")
    delta = []
    for k in set(A['files']) | set(B['files']):
        d = B['files'].get(k, 0) - A['files'].get(k, 0)
        if d:
            delta.append((d, k))
    for d, k in sorted(delta)[:30]:
        print(f'  {d / 1048576:+8.2f} MB  {k}')


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('pck', nargs='?')
    ap.add_argument('--top', type=int, default=40)
    ap.add_argument('--json')
    ap.add_argument('--compare', nargs=2)
    a = ap.parse_args()
    if a.compare:
        compare(*a.compare)
    else:
        report(a.pck, a.top, a.json)
