"""Gjirokastër castle (Kalaja e Gjirokastrës) on its ridge over the bazaar,
baked from OpenStreetMap.

Writes godot/assets/cities/gjirokaster/castle.json in metres relative to the
`castle_gjirokaster` landmark anchor (x east, z south):
  wall      the curtain wall round the ridge (way 468404999), held clear of
            the race road where Rruga Muzafer Asqeri runs under its north-east
            walls
  towers    flanking towers where the wall turns and at most 60 m apart
  clock     the clock tower's footprint (way 468405002) on the north-east
            bastion, Ali Pasha's Kulla e Sahatit
  halls     the castle's roofed buildings: the great vaulted gallery
            (way 1115516086), the armaments museum, the city museum, the
            former prison
  flag      where the flag flies, the north-east bastion over the town
and drops props.json trees standing on the walls.

Data (c) OpenStreetMap contributors (ODbL).
"""
import json
import math
import os

import numpy as np

from berat_castle import _local, _towers, clear_trees
from common import Proj, log
from rozafa import clean, polygon_area

WALL_WAY = 468404999
CLOCK_WAY = 468405002
HALLS = (1115516086, 468405013, 468405010, 468405008, 468405007)
# The wall stands this far beyond the road's edge where the road runs under it.
CLEARANCE = 5.0


def _track(out_dir, origin):
    tj = json.load(open(os.path.join(out_dir, 'track.json'), encoding='utf8'))
    pts = np.asarray([[p[0] - origin[0], p[2] - origin[1]] for p in tj['pts']], float)
    return pts, float(tj['hw'])


def _clear_of_road(wall, track, hw):
    """Wall vertices closer than hw + CLEARANCE to the lap's centreline move
    straight away from it; the rest stay as mapped."""
    out, moved = [], 0
    seg_a = track
    seg_b = np.roll(track, -1, axis=0)
    d = seg_b - seg_a
    dd = np.maximum((d * d).sum(axis=1), 1e-9)
    for x, z in wall:
        p = np.array([x, z])
        t = np.clip(((p - seg_a) * d).sum(axis=1) / dd, 0.0, 1.0)
        near = seg_a + d * t[:, None]
        dist = np.hypot(*(p - near).T)
        k = int(np.argmin(dist))
        need = hw + CLEARANCE
        if dist[k] < need:
            away = (p - near[k]) / max(dist[k], 1e-6)
            p = near[k] + away * need
            moved += 1
        out.append((round(float(p[0]), 2), round(float(p[1]), 2)))
    return out, moved


def bake(osm_path, out_dir, city):
    proj = Proj(*city['origin'])
    anchor = next(lm for lm in city['landmarks'] if lm['id'] == 'castle_gjirokaster')
    origin = proj.to_xz(*anchor['ll'])
    elements = json.load(open(osm_path, encoding='utf8'))['elements']
    nodes = {e['id']: (e['lat'], e['lon']) for e in elements if e['type'] == 'node' and 'lat' in e}
    ways = {e['id']: e for e in elements if e['type'] == 'way'}
    track, hw = _track(out_dir, origin)
    wall = clean(_local(nodes, proj, origin, ways[WALL_WAY]))
    wall, moved = _clear_of_road(wall, track, hw)
    clock = clean(_local(nodes, proj, origin, ways[CLOCK_WAY]))
    halls = []
    for wid in HALLS:
        if wid not in ways:
            continue
        ring = clean(_local(nodes, proj, origin, ways[wid]))
        if len(ring) >= 3 and polygon_area(ring) > 20.0:
            halls.append({'id': wid, 'name': ways[wid].get('tags', {}).get('name', ''),
                          'ring': [[x, z] for x, z in ring]})
    towers = _towers(wall)
    # Keep towers off the clock tower's bastion.
    cc = np.mean(np.asarray(clock), axis=0)
    towers = [t for t in towers if math.dist(t['at'], cc) > 30.0]
    # The flag on the wall's northern point, over the bazaar and the town.
    north = min(wall, key=lambda p: p[1])
    data = {'wall': [[x, z] for x, z in wall], 'towers': towers, 'clock': [[x, z] for x, z in clock],
            'halls': halls, 'flag': [north[0], north[1] + 4.0], 'lines': [], 'churches': [], 'gate': None}
    with open(os.path.join(out_dir, 'castle.json'), 'w', encoding='utf8') as f:
        json.dump(data, f, separators=(',', ':'), ensure_ascii=False)
    perimeter = sum(math.dist(wall[i], wall[(i + 1) % len(wall)]) for i in range(len(wall)))
    log(f'  castle: curtain wall {perimeter:.0f} m ({moved} points held clear of the road), {len(towers)} towers, '
        f'clock tower, {len(halls)} halls')
    return data, origin


def process_city(cid, city, osm_path, out_dir):
    data, origin = bake(osm_path, out_dir, city)
    clear_trees(os.path.join(out_dir, 'props.json'), data, origin)
