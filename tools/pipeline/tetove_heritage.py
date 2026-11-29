"""Tetovë's walled landmarks, baked from OpenStreetMap.

Writes godot/assets/cities/tetove/heritage.json, each part in metres
relative to its landmark anchor (x east, z south):
  tekke   Arabati Baba Tekke (way 445676243): the compound's wall, held
          clear of Ljubotenska where the race runs beside it, and where its
          gate opens toward the street. The compound's houses are built by
          old_quarters.py (quarter 'tekke').
  kale    Tetovo Kale on Baltepe above the town (way 33100249): the ruined
          curtain wall and towers where it turns.
Data (c) OpenStreetMap contributors (ODbL).
"""
import json
import math
import os

import numpy as np

from berat_castle import _local, _towers
from common import Proj, log
from gjirokaster_castle import _clear_of_road, _track
from rozafa import clean

TEKKE_WALL = 445676243
KALE_WALL = 33100249


def bake(osm_path, out_dir, city):
    proj = Proj(*city['origin'])
    anchors = {lm['id']: proj.to_xz(*lm['ll']) for lm in city['landmarks']}
    elements = json.load(open(osm_path, encoding='utf8'))['elements']
    nodes = {e['id']: (e['lat'], e['lon']) for e in elements if e['type'] == 'node' and 'lat' in e}
    ways = {e['id']: e for e in elements if e['type'] == 'way'}
    data = {}
    origin = anchors['arabati_tekke']
    track, hw = _track(out_dir, origin)
    wall = clean(_local(nodes, proj, origin, ways[TEKKE_WALL]))
    wall, moved = _clear_of_road(wall, track, hw)
    # The gate: the wall's point nearest the race road.
    d = [float(np.min(np.hypot(track[:, 0] - x, track[:, 1] - z))) for x, z in wall]
    gate = wall[int(np.argmin(d))]
    data['tekke'] = {'wall': [[x, z] for x, z in wall], 'gate': [gate[0], gate[1]]}
    origin = anchors['tetove_kale']
    kale = clean(_local(nodes, proj, origin, ways[KALE_WALL]))
    data['kale'] = {'wall': [[x, z] for x, z in kale], 'towers': _towers(kale)}
    with open(os.path.join(out_dir, 'heritage.json'), 'w', encoding='utf8') as f:
        json.dump(data, f, separators=(',', ':'))
    log(f'  heritage: tekke wall {len(wall)} points ({moved} held clear of the road), '
        f'Kale {len(kale)} points, {len(data["kale"]["towers"])} towers')
    return data


def process_city(cid, city, osm_path, out_dir):
    bake(osm_path, out_dir, city)
