"""Build one city for the game from cached OSM + DEM data.

Outputs to godot/assets/cities/<city>/:
  track.json       closed centreline (x,y,z) every ~6 m, half width, start index
  terrain.json     heightmap metadata (near/far grids, origins, cell size)
  terrain_near.bin float32 heights (row major, row 0 = north), conformed to the track
  terrain_far.bin  float32 heights for the distant ring
  splat.png        RGBA ground mask: R road, G vegetation, B water, A urban
  buildings.glb    extruded OSM buildings, chunked 250 m, vertex colours for tint
  showcase_facades.glb  Tirana-only street frontage relief
  props.json       street lamps, trees (positions), landmarks (x,y,z,yaw,id)
  map.png          debug map (not shipped)
Data (c) OpenStreetMap contributors (ODbL); elevation (c) Copernicus DEM.
"""
import heapq
import math
import os
import sys
import zlib
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, os.path.dirname(__file__))
from common import CACHE, OUT, Proj, ensure_dir, load_json, log, save_json  # noqa: E402
from cities import CITIES, ROAD_WIDTH, ROUTABLE, ROUTE_COST  # noqa: E402
from glb import GLB, earcut  # noqa: E402
from water import process_city as build_water_mask  # noqa: E402
import coastal_macro
import coastal_vegetation
import vlore_terrain_detail
import seafront  # noqa: E402
import street_props  # noqa: E402
import rozafa  # noqa: E402
from river import River  # noqa: E402
import old_quarters  # noqa: E402
import berat_castle
import gjirokaster_castle  # noqa: E402
import tetove_heritage  # noqa: E402
import vlore_boulevard  # noqa: E402
import vlore_infill  # noqa: E402
import finish_line  # noqa: E402
import fetch_dem  # noqa: E402
from showcase_facades import bake as bake_showcase_facades
from vlore_facades import bake as bake_vlore_facades
from side_roads import build_side_roads

SAMPLE = 2.0          # m, centreline sample spacing used for smoothing
OUT_SPACING = 6.0     # m, spacing of exported control points
SPLAT_SIZE = 2048
SPLAT_SPAN = 6000.0   # m
CHUNK = 250.0
BUILD_RADIUS = 2300.0
BUILD_NEAR = 650.0
PROP_RADIUS = 1500.0

SEAFRONT_PASTELS = [(0.96, 0.95, 0.92), (0.95, 0.94, 0.90), (0.97, 0.96, 0.94), (0.95, 0.80, 0.80),
                    (0.97, 0.90, 0.62), (0.80, 0.90, 0.86), (0.78, 0.86, 0.95), (0.96, 0.85, 0.72)]
PALETTES = {
    'tirana': [(0.93, 0.55, 0.20), (0.95, 0.80, 0.25), (0.35, 0.62, 0.85), (0.45, 0.72, 0.42), (0.92, 0.50, 0.62),
               (0.85, 0.82, 0.76), (0.78, 0.76, 0.72), (0.60, 0.62, 0.66), (0.90, 0.88, 0.80), (0.55, 0.60, 0.70)],
    'old': [(0.90, 0.86, 0.76), (0.86, 0.78, 0.62), (0.80, 0.74, 0.62), (0.93, 0.90, 0.84), (0.75, 0.66, 0.52), (0.84, 0.80, 0.70)],
    'stone': [(0.56, 0.56, 0.54), (0.62, 0.60, 0.56), (0.70, 0.68, 0.62), (0.50, 0.50, 0.50), (0.78, 0.76, 0.70)],
    'seaside': [(0.95, 0.94, 0.90), (0.90, 0.88, 0.80), (0.86, 0.82, 0.74), (0.80, 0.86, 0.90), (0.96, 0.90, 0.78)],
    # Prishtina's blocks: cream, sand and pale grey render with a few
    # muted colours, under flat roofs.
    'modern': [(0.90, 0.87, 0.80), (0.84, 0.80, 0.72), (0.78, 0.78, 0.76), (0.88, 0.82, 0.66), (0.80, 0.70, 0.60),
               (0.72, 0.78, 0.82), (0.86, 0.74, 0.66), (0.70, 0.72, 0.70)],
}

GREEN_LANDUSE = {'grass', 'forest', 'meadow', 'orchard', 'vineyard', 'farmland', 'farmyard', 'cemetery', 'recreation_ground',
                 'village_green', 'allotments', 'greenfield', 'plant_nursery'}
URBAN_LANDUSE = {'residential', 'commercial', 'retail', 'industrial', 'construction', 'garages', 'religious', 'education',
                 'institutional', 'brownfield', 'military', 'railway'}


def h32(s):
    return zlib.crc32(str(s).encode()) & 0xFFFFFFFF


def rnd(seed, i=0):
    return ((h32(f'{seed}:{i}') % 100000) / 100000.0)


# --------------------------------------------------------------------------- OSM parsing
class Osm:
    def __init__(self, path, proj):
        raw = load_json(path)
        self.nodes = {}
        self.ways = {}
        self.rels = []
        for el in raw['elements']:
            t = el['type']
            if t == 'node':
                x, z = proj.to_xz(el['lat'], el['lon'])
                self.nodes[el['id']] = (x, z, el.get('tags'))
            elif t == 'way':
                self.ways[el['id']] = el
            elif t == 'relation':
                self.rels.append(el)
        log(f'  osm: {len(self.nodes)} nodes, {len(self.ways)} ways, {len(self.rels)} relations')

    def coords(self, way):
        return [(self.nodes[n][0], self.nodes[n][1]) for n in way['nodes'] if n in self.nodes]

    def rings_of_relation(self, rel):
        """Assemble outer rings from member ways (returns list of coord lists)."""
        segs = []
        for m in rel.get('members', []):
            if m['type'] == 'way' and m.get('role', 'outer') in ('outer', ''):
                w = self.ways.get(m['ref'])
                if w:
                    segs.append(list(w['nodes']))
        rings = []
        while segs:
            cur = segs.pop()
            guard = 0
            while cur[0] != cur[-1] and guard < 200:
                guard += 1
                for i, s in enumerate(segs):
                    if s[0] == cur[-1]:
                        cur += s[1:]
                        segs.pop(i)
                        break
                    if s[-1] == cur[-1]:
                        cur += s[::-1][1:]
                        segs.pop(i)
                        break
                else:
                    break
            if len(cur) >= 4 and cur[0] == cur[-1]:
                rings.append([(self.nodes[n][0], self.nodes[n][1]) for n in cur if n in self.nodes])
        return rings


# --------------------------------------------------------------------------- routing
class Graph:
    def __init__(self, osm, exclude_pedestrian=False, race_ways=(), race_connectors=()):
        self.adj = {}
        self.pos = {}
        roads = list(osm.ways.items())
        roads.extend((-i - 1, {'nodes': pair, 'tags': {'highway': 'residential'}})
                     for i, pair in enumerate(race_connectors))
        for way_id, w in roads:
            tags = w.get('tags') or {}
            hw = tags.get('highway')
            race_way = way_id in race_ways
            if hw not in ROUTABLE or (exclude_pedestrian and hw == 'pedestrian' and not race_way):
                continue
            if tags.get('area') == 'yes' or (tags.get('tunnel') in ('yes', 'building_passage') and not race_way):
                continue
            cost = ROUTE_COST.get(hw, 1.5)
            if tags.get('bridge') == 'yes':
                cost *= 1.05
            nodes = [n for n in w['nodes'] if n in osm.nodes]
            for a, b in zip(nodes, nodes[1:]):
                pa, pb = osm.nodes[a], osm.nodes[b]
                d = math.hypot(pa[0] - pb[0], pa[1] - pb[1])
                if d == 0:
                    continue
                self.adj.setdefault(a, []).append((b, d * cost, hw))
                self.adj.setdefault(b, []).append((a, d * cost, hw))
                self.pos[a] = (pa[0], pa[1])
                self.pos[b] = (pb[0], pb[1])
        self.ids = np.array(list(self.pos.keys()))
        self.xy = np.array([self.pos[i] for i in self.ids]) if len(self.ids) else np.zeros((0, 2))
        # degree for junction detection
        self.deg = {k: len(v) for k, v in self.adj.items()}
        # largest connected component
        seen = set()
        best = set()
        for start in self.adj:
            if start in seen:
                continue
            comp = {start}
            stack = [start]
            while stack:
                u = stack.pop()
                for v, _, _ in self.adj[u]:
                    if v not in comp:
                        comp.add(v)
                        stack.append(v)
            seen |= comp
            if len(comp) > len(best):
                best = comp
        self.main = best
        log(f'  graph: {len(self.pos)} nodes, main component {len(best)}')

    def nearest(self, x, z, major_only=True):
        d = np.hypot(self.xy[:, 0] - x, self.xy[:, 1] - z)
        order = np.argsort(d)[:120]
        if major_only:
            for i in order:
                nid = int(self.ids[i])
                if nid not in self.main:
                    continue
                if any(h in ('primary', 'secondary', 'tertiary', 'trunk', 'primary_link', 'secondary_link', 'unclassified', 'residential', 'living_street', 'pedestrian')
                       for _, _, h in self.adj[nid]) and self.deg[nid] >= 2:
                    return nid
        for i in order:
            if int(self.ids[i]) in self.main:
                return int(self.ids[i])
        return int(self.ids[order[0]])

    def dijkstra(self, src, dst, blocked, penalty_nodes):
        dist = {src: 0.0}
        prev = {}
        pq = [(0.0, src)]
        while pq:
            d, u = heapq.heappop(pq)
            if u == dst:
                break
            if d > dist.get(u, 1e18):
                continue
            for v, w, _ in self.adj.get(u, []):
                if v in blocked and v != dst:
                    continue
                nd = d + w * (6.0 if v in penalty_nodes and v != dst else 1.0)
                if nd < dist.get(v, 1e18):
                    dist[v] = nd
                    prev[v] = u
                    heapq.heappush(pq, (nd, v))
        if dst not in dist:
            return None
        path = [dst]
        while path[-1] != src:
            path.append(prev[path[-1]])
        return path[::-1]


def route_loop(graph, waypoints_xz, leg_clearance=0.0):
    """Shortest disjoint legs between consecutive waypoints. With leg_clearance
    (metres), a leg also keeps that far from earlier legs except within
    2 x leg_clearance of its own ends, so a dual carriageway cannot carry the
    loop out on one side and back on the other."""
    wp = [graph.nearest(x, z) for x, z in waypoints_xz]
    loop = []
    used = set()
    n = len(wp)
    for i in range(n):
        a, b = wp[i], wp[(i + 1) % n]
        blocked = set(used)
        blocked.discard(a)
        if i == n - 1:
            blocked.discard(wp[0])
        if leg_clearance > 0.0 and used:
            ends = np.array([graph.pos[a], graph.pos[b]])
            used_xy = np.array([graph.pos[u] for u in used])
            for idx in range(len(graph.ids)):
                nid = int(graph.ids[idx])
                p = graph.xy[idx]
                if nid in blocked or np.min(np.hypot(*(ends - p).T)) < 2.0 * leg_clearance:
                    continue
                if np.min(np.hypot(*(used_xy - p).T)) < leg_clearance:
                    blocked.add(nid)
        path = graph.dijkstra(a, b, blocked, set())
        if path is None:
            log(f'  leg {i}: no disjoint path, allowing reuse with penalty')
            path = graph.dijkstra(a, b, set(), used)
        if path is None:
            raise RuntimeError(f'no route for leg {i}')
        if loop:
            path = path[1:]
        loop += path
        used.update(path)
    if loop[0] == loop[-1]:
        loop = loop[:-1]
    pts = np.array([graph.pos[i] for i in loop])
    dup = len(loop) - len(set(loop))
    log(f'  route: {len(loop)} nodes, {dup} revisited')
    return pts


# --------------------------------------------------------------------------- centreline
def resample_closed(pts, spacing):
    p = np.vstack([pts, pts[:1]])
    seg = np.linalg.norm(np.diff(p, axis=0), axis=1)
    cum = np.concatenate([[0], np.cumsum(seg)])
    total = cum[-1]
    n = max(8, int(total / spacing))
    s = np.linspace(0, total, n, endpoint=False)
    out = np.zeros((n, p.shape[1]))
    for k in range(p.shape[1]):
        out[:, k] = np.interp(s, cum, p[:, k])
    return out, total


def smooth_closed(a, radius, passes):
    out = a.copy()
    kernel = np.ones(2 * radius + 1) / (2 * radius + 1)
    for _ in range(passes):
        for k in range(out.shape[1]):
            col = out[:, k]
            padded = np.concatenate([col[-radius:], col, col[:radius]])
            out[:, k] = np.convolve(padded, kernel, mode='valid')
    return out


def route_vlore_turnaround(raw, city, proj):
    """Cut the coastal detour with a south-facing hairpin after the tunnel."""
    approach, inland = [np.array(proj.to_xz(*ll)) for ll in city['turnaround']]
    first, last = [int(np.argmin(np.linalg.norm(raw - p, axis=1))) for p in (approach, inland)]
    if first >= last or any(np.linalg.norm(raw[i] - p) > 3.0 for i, p in ((first, approach), (last, inland))):
        raise ValueError('Vlorë turnaround must join the coastal and inland legs in order')
    radius = 36.0
    theta = np.linspace(0.0, np.pi, 25)[1:]
    arc = raw[first] + radius * np.column_stack((1.0 - np.cos(theta), np.sin(theta)))
    exit_join = arc[-1] + np.array([[6.0, -26.0], [28.0, -49.0], [75.0, -63.0], [138.0, -68.0]])
    return np.vstack((raw[:first + 1], arc, exit_join, raw[last:]))


def _path_through(graph, waypoints_xz):
    """Shortest path through consecutive waypoints, roads may be reused."""
    nodes = [graph.nearest(x, z) for x, z in waypoints_xz]
    path = []
    for a, b in zip(nodes, nodes[1:]):
        leg = graph.dijkstra(a, b, set(), set())
        if leg is None:
            raise RuntimeError(f'no road between waypoints {a} and {b}')
        path += leg[1:] if path else leg
    return np.array([graph.pos[i] for i in path], float)


def _resample_open(pts, spacing):
    seg = np.linalg.norm(np.diff(pts, axis=0), axis=1)
    cum = np.concatenate([[0.0], np.cumsum(seg)])
    s = np.arange(0.0, cum[-1], spacing)
    return np.column_stack([np.interp(s, cum, pts[:, k]) for k in range(2)])


def _through_centre(centreline, centre, radius):
    """Replace the mapped ring of a roundabout by a line through its centre,
    so offset carriageways pass either side of the island."""
    d = np.linalg.norm(centreline - centre, axis=1)
    inside = np.where(d < radius * 1.6)[0]
    if len(inside) == 0:
        raise ValueError('roundabout centre is not on the shared road')
    first, last = inside[0], inside[-1]
    head = centreline[:first] if first > 0 else centreline[:0]
    tail = centreline[last + 1:]
    return np.vstack([head, [centre], tail])


def route_out_and_back(graph, city, proj, hw):
    """A street circuit raced both ways on the same roads (right-hand traffic):
    the outbound leg keeps to the right carriageway of the shared roads, the
    return to the other, `offset` metres either side of the mapped centreline,
    so a kerbed divider runs between them. At each roundabout on the way both
    legs swing out to the ring radius, outbound round one side of the island
    and back round the other; at the near end the return turns anticlockwise
    round the first roundabout into the outbound leg. The far end is an
    one-way loop (`loop` waypoints, from the merge point round to the road
    that comes back to it).
    Returns the closed raw centreline."""
    spec = city['out_and_back']
    offset = float(spec['offset'])
    rings = [(np.asarray(proj.to_xz(*ll), float), float(r)) for ll, r in spec['roundabouts']]
    near_centre, near_radius = rings[0]
    shared = _path_through(graph, [proj.to_xz(*ll) for ll in spec['shared']])
    shared = _resample_open(shared, SAMPLE)
    if 'detour' in spec:
        shared = _detour(shared, [proj.to_xz(*ll) for ll in spec['detour']])
    shared = np.vstack([[near_centre], shared[np.linalg.norm(shared - near_centre, axis=1) >= near_radius * 1.6]])
    for centre, radius in rings[1:]:
        shared = _through_centre(shared, centre, radius)
    shared = _resample_open(shared, SAMPLE)
    shared = smooth_closed(np.vstack([shared, shared[::-1]]), 5, 2)[:len(shared)]
    tangent = np.gradient(shared, axis=0)
    tangent /= np.maximum(np.linalg.norm(tangent, axis=1, keepdims=True), 1e-9)
    right = np.column_stack((-tangent[:, 1], tangent[:, 0]))
    off = np.full(len(shared), offset)
    for centre, radius in rings:
        d = np.linalg.norm(shared - centre, axis=1)
        reach = radius * 2.4
        bulge = np.where(d < reach, 0.5 + 0.5 * np.cos(np.pi * np.clip(d / reach, 0.0, 1.0)), 0.0)
        off = np.maximum(off, offset + (radius - offset) * bulge)
    outbound = shared + right * off[:, None]
    back = (shared - right * off[:, None])[::-1]
    if 'return_via' in spec:
        back = _return_via(back, spec['return_via'], proj, near_centre, near_radius, -right[0])
    # Near end: anticlockwise round the island from the return into the outbound leg.
    t0, r0 = tangent[0], right[0]
    theta = np.linspace(0.0, np.pi, 24)[1:-1]
    arc = near_centre + near_radius * (np.cos(theta)[:, None] * -r0 + np.sin(theta)[:, None] * -t0)
    # Far end: the one-way loop from the merge point back to it.
    # Open: it ends on the inland road short of the junction, and the merge
    # join below turns it into the return carriageway.
    loop_wps = [proj.to_xz(*ll) for ll in spec['loop']]
    loop = _path_through(graph, loop_wps)
    if 'turnaround' in city:
        loop = route_vlore_turnaround(loop, city, proj)
    merge = shared[-1]
    keep = np.linalg.norm(loop - merge, axis=1) > spec.get('merge_trim', 45.0)
    loop = loop[int(np.argmax(keep)):]
    loop, back, join = _merge_join(loop, back, outbound, hw)
    log(f'  out-and-back: shared {np.sum(np.linalg.norm(np.diff(shared, axis=0), axis=1)):.0f} m, '
        f'loop {np.sum(np.linalg.norm(np.diff(loop, axis=0), axis=1)):.0f} m, offset {offset} m, '
        f'merge turn radius {join["radius"]:.0f} m, clearance {join["clearance"]:.1f} m, cut {join["cut"]:.0f} m')
    return np.vstack([outbound, loop, back, arc])


def _detour(line, points, lead=30.0):
    """Leave the mapped road `line` at the sample nearest the first of
    `points` and rejoin it at the sample nearest the last, by a Hermite
    spline through `points` (where no street runs: Vlorë's road past the
    Independence Museum). At the ends its tangent is the road's own, taken
    over `lead` metres, so it leaves and rejoins along the road without a
    kink; between, Catmull-Rom tangents."""
    points = np.asarray(points, float)
    i0 = int(np.argmin(np.linalg.norm(line - points[0], axis=1)))
    i1 = int(np.argmin(np.linalg.norm(line - points[-1], axis=1)))
    k = int(lead / SAMPLE)
    if not k <= i0 < i1 < len(line) - k:
        raise ValueError('detour must leave and rejoin the shared road in order, inside it')
    ctrl = np.vstack([line[i0], points[1:-1], line[i1]])
    tangents = np.zeros_like(ctrl)
    for j in range(1, len(ctrl) - 1):
        tangents[j] = (ctrl[j + 1] - ctrl[j - 1]) * 0.5
    for j, (a, b) in ((0, (i0 - k, i0)), (len(ctrl) - 1, (i1, i1 + k))):
        road = line[b] - line[a]
        span = np.linalg.norm(ctrl[1] - ctrl[0]) if j == 0 else np.linalg.norm(ctrl[-1] - ctrl[-2])
        tangents[j] = road / np.linalg.norm(road) * span
    out = []
    for j in range(len(ctrl) - 1):
        p0, p1, m0, m1 = ctrl[j], ctrl[j + 1], tangents[j], tangents[j + 1]
        steps = max(4, int(np.linalg.norm(p1 - p0) / (SAMPLE * 0.5)))
        for u in np.linspace(0.0, 1.0, steps, endpoint=False):
            u2, u3 = u * u, u * u * u
            out.append((2 * u3 - 3 * u2 + 1) * p0 + (u3 - 2 * u2 + u) * m0 + (-2 * u3 + 3 * u2) * p1 + (u3 - u2) * m1)
    return _resample_open(np.vstack([line[:i0], out, line[i1:]]), SAMPLE)


def _return_via(back, via, proj, centre, radius, east):
    """The return leaves the shared road at `via['from']` and comes home by
    its own streets (`via['path']`, lat/lon, followed as given) to the
    near roundabout, which it joins on the side opposite the outbound
    (centre + `east` * radius), where the turn round the island begins."""
    leave = np.asarray(proj.to_xz(*via['from']), float)
    k = int(np.argmin(np.linalg.norm(back - leave, axis=1)))
    path = np.asarray([proj.to_xz(*ll) for ll in via['path']], float)
    end = centre + east * radius
    tail = _resample_open(np.vstack([back[k], path, end]), SAMPLE)
    return np.vstack([back[:k], tail])


def check_carriageways_apart(dense, hw, gap=0.5):
    """An out-and-back lap passes the same roads twice; nowhere may the two
    passes' road surfaces touch (closest approach of samples more than 50 m
    apart along the lap: two half widths plus `gap`)."""
    from scipy.spatial import cKDTree
    n = len(dense)
    apart = int(50 / SAMPLE)
    for i, j in cKDTree(dense).query_pairs(2 * hw + gap):
        if min(j - i, n - (j - i)) > apart:
            raise ValueError(f'out-and-back: carriageways touch at {dense[i].round(1)} / {dense[j].round(1)}')


def _rot(v, phi):
    c, s_ = np.cos(phi), np.sin(phi)
    return np.array([c * v[0] - s_ * v[1], s_ * v[0] + c * v[1]])


def _merge_join(loop, back, outbound, hw):
    """Where the far loop comes back to the shared road, turn it into the
    return carriageway (Dhimitër Konomi into the shore road at Vlorë): the
    loop is cut short of the junction, runs straight on, turns on a circle
    of radius R (either hand) and runs straight into the return leg. The turn and
    the kept end of the loop must clear the outbound carriageway (and the
    loop leaving the junction) by a road width plus SMOOTH_MARGIN. The
    shortest cut (longest on the mapped road) wins, then the widest turn."""
    from scipy.spatial import cKDTree
    SMOOTH_MARGIN = 2.5
    loop = _resample_open(loop, SAMPLE)
    avoid = cKDTree(np.vstack([outbound, loop[:int(150 / SAMPLE)]]))
    back_tree = cKDTree(back[:int(200 / SAMPLE)])
    need = 2.0 * hw + 1.0 + SMOOTH_MARGIN
    tail = int(30 / SAMPLE)
    right = lambda t: np.array([-t[1], t[0]])
    for cut in range(0, int(200 / SAMPLE)):
        e = len(loop) - 1 - cut
        if e < 4 or avoid.query(loop[max(0, e - tail):e + 1])[0].min() < need:
            continue
        t0 = loop[e] - loop[e - 3]
        t0 /= np.linalg.norm(t0)
        for radius in np.arange(40.0, 11.9, -2.0):
            for j in range(3, int(150 / SAMPLE)):
                v = back[j + 3] - back[j - 3]
                v /= np.linalg.norm(v)
                # Right-hand (+1) or left-hand (-1) turn, whichever is shorter.
                turn = float(np.arctan2(t0[0] * v[1] - t0[1] * v[0], t0 @ v))
                side = 1.0 if turn >= 0.0 else -1.0
                turn = abs(turn)
                rhs = back[j] - loop[e] - side * radius * (right(t0) - right(v))
                m = np.column_stack([t0, v])
                if abs(np.linalg.det(m)) < 1e-6:
                    continue
                run_in, run_out = np.linalg.solve(m, rhs)
                if run_in < 0.0 or run_out < 0.0:
                    continue
                centre = loop[e] + run_in * t0 + side * radius * right(t0)
                phi = np.linspace(0.0, turn, max(6, int(radius * turn / SAMPLE) + 2))
                arc = np.array([centre - side * radius * _rot(right(t0), side * f) for f in phi])
                path = np.vstack([loop[e] + np.outer(np.linspace(0, 1, 6), t0 * run_in), arc,
                                  arc[-1] + np.outer(np.linspace(0, 1, 6), v * run_out)])
                path = _resample_open(path, SAMPLE)
                # Where it has settled onto the return carriageway it is a
                # divider from the outbound by design; elsewhere, full margin.
                gaps = avoid.query(path)[0]
                on_back = back_tree.query(path)[0] < 1.5
                if np.any(gaps < np.where(on_back, 2.0 * hw + 1.0, need)):
                    continue
                clearance = float(gaps[~on_back].min()) if np.any(~on_back) else float(gaps.min())
                return (np.vstack([loop[:e], path]), back[j:],
                        {'radius': float(radius), 'clearance': clearance, 'cut': cut * SAMPLE})
    raise ValueError('out-and-back: no merge hairpin clears the outbound carriageway')


def separate_vlore_coastal_legs(dense, proj):
    # Duro Shaska and the coastal road converge near the seafront. Give
    # their full-width racing ribbons clearance along this shared slope.
    at = np.array(proj.to_xz(40.43081, 19.49412))
    i = int(np.argmin(np.linalg.norm(dense - at, axis=1)))
    span = int(100.0 / SAMPLE)
    distances = np.arange(-span, span + 1)
    weight = 0.5 + 0.5 * np.cos(np.pi * distances / span)
    dense[i + distances] += weight[:, None] * [9.0, 9.0]
    return dense


def smooth_tirana_jog(dense):
    """Remove a tiny OSM carriageway switch that folds the 20 m race road.

    A Hermite curve joins the long straight to its continuation, keeping the
    existing entry and exit tangents. Coordinates are local to Tirana's origin.
    The result is a deliberate racing adaptation within the road corridor.
    """
    start = np.array([-194.94, -3.21])
    end = np.array([-223.98, -168.48])
    i = int(np.argmin(np.linalg.norm(dense - start, axis=1)))
    j = int(np.argmin(np.linalg.norm(dense - end, axis=1)))
    if i < 1 or j <= i + 10 or j >= len(dense) - 1:
        raise ValueError('Tirana jog endpoints do not match expected route')
    p0, p1 = dense[i], dense[j]
    span = np.linalg.norm(p1 - p0)
    t0, t1 = dense[i + 1] - dense[i - 1], dense[j + 1] - dense[j - 1]
    t0 = t0 / np.linalg.norm(t0) * span
    t1 = t1 / np.linalg.norm(t1) * span
    t = np.linspace(0.0, 1.0, j - i + 1)[:, None]
    out = dense.copy()
    out[i:j + 1] = ((2*t**3 - 3*t**2 + 1) * p0 + (t**3 - 2*t**2 + t) * t0
                    + (-2*t**3 + 3*t**2) * p1 + (t**3 - t**2) * t1)
    if np.linalg.norm(out[i:j + 1] - dense[i:j + 1], axis=1).max() > 18.0:
        raise ValueError('Tirana jog correction exceeds 18 metres')
    return out


def repair_road_bends(dense, half_width, sigma=8):
    """Smooth tight sections before terrain and scenery clearance are built.

    Sharp changes in the centerline otherwise fold the inside edge of a 20m
    road back over itself. Only neighborhoods of unsafe edges are smoothed;
    the remaining OSM-derived route stays in place.
    """
    tangent = np.roll(dense, -1, axis=0) - np.roll(dense, 1, axis=0)
    tangent /= np.maximum(np.linalg.norm(tangent, axis=1, keepdims=True), 1e-9)
    normals = np.stack((-tangent[:, 1], tangent[:, 0]), axis=1)
    delta = np.roll(dense, -1, axis=0) - dense
    normal_delta = np.roll(normals, -1, axis=0) - normals
    forward = np.sum(delta * tangent, axis=1)
    inward_loss = half_width * np.abs(np.sum(normal_delta * tangent, axis=1))
    unsafe = forward - inward_loss < SAMPLE * 0.45
    if not np.any(unsafe):
        return dense
    influence = np.zeros(len(dense))
    fade = 2.5 * sigma
    for offset in range(-5 * sigma, 5 * sigma + 1):
        distance = abs(offset)
        blend = 1.0 if distance <= fade else 0.5 + 0.5 * np.cos(np.pi * (distance - fade) / fade)
        influence = np.maximum(influence, np.roll(unsafe, offset) * blend)
    support = range(-3 * sigma, 3 * sigma + 1)
    weights = np.exp(-0.5 * (np.array(support) / sigma) ** 2)
    weights /= weights.sum()
    smoothed = sum(np.roll(dense, offset, axis=0) * weight
                   for offset, weight in zip(support, weights))
    return dense + influence[:, None] * (smoothed - dense)


def route_tirana_square(dense):
    """Add a fictional racing loop through the pedestrian square.

    Skanderbeg Square is pedestrianised; for the game only, join Toptani to
    the boulevard via a 270-degree loop around its monument. Coordinates are
    metres in the Tirana projection, and both joins preserve the OSM route's
    tangent. Rebuilding from this source also clears buildings, props, side
    roads and conforms terrain along the new race corridor.
    """
    from scipy.interpolate import CubicSpline

    start = np.array([185.0, 23.0])
    end = np.array([33.0, 175.0])
    i = int(np.argmin(np.linalg.norm(dense - start, axis=1)))
    j = int(np.argmin(np.linalg.norm(dense - end, axis=1)))
    if i < 1 or j <= i + 10 or j >= len(dense) - 1:
        raise ValueError('Tirana square endpoints do not match expected route')
    if np.linalg.norm(dense[i] - start) > 10 or np.linalg.norm(dense[j] - end) > 10:
        raise ValueError('Tirana square route no longer connects to OSM route')
    waypoints = np.asarray([
        dense[i], [150, 27], [110, 32], [80, 32], [52, 25], [30, 10],
        [20, -20], [13, -60], [0, -115], [-35, -150], [-75, -155],
        [-115, -125], [-130, -85], [-125, -45], [-105, -10], [-70, 20],
        [-38, 40], [-5, 60], [15, 90], [22, 120], [27, 145], dense[j],
    ], dtype=float)
    along = np.r_[0.0, np.cumsum(np.linalg.norm(np.diff(waypoints, axis=0), axis=1))]
    t0 = dense[i + 1] - dense[i - 1]
    t1 = dense[j + 1] - dense[j - 1]
    t0 /= np.linalg.norm(t0)
    t1 /= np.linalg.norm(t1)
    spline = CubicSpline(along, waypoints, axis=0, bc_type=((1, t0), (1, t1)))
    inserted = spline(np.linspace(0.0, along[-1], int(along[-1] / SAMPLE) + 1))
    return np.vstack([dense[:i], inserted, dense[j + 1:]])


def _spline_section(points, start_tangent, end_tangent):
    """Smooth a short racing adaptation with joins aligned to the roads."""
    from scipy.interpolate import CubicSpline
    points = np.asarray(points, dtype=float)
    along = np.r_[0.0, np.cumsum(np.linalg.norm(np.diff(points, axis=0), axis=1))]
    start_tangent = start_tangent / np.linalg.norm(start_tangent)
    end_tangent = end_tangent / np.linalg.norm(end_tangent)
    spline = CubicSpline(along, points, axis=0,
                         bc_type=((1, start_tangent), (1, end_tangent)))
    return spline(np.linspace(0.0, along[-1], max(3, int(along[-1] / SAMPLE) + 1)))


def apply_shortcuts(dense, city, proj):
    """Replace short knots in the mapped route with a smooth racing line.

    city['shortcuts']: [{'from': ll, 'via': [ll, ...], 'to': ll}], each
    'from' before 'to' along the lap. Where the mapped streets meet in a
    zig-zag (or OSM leaves a gap between two segments of one street), the
    20 m race road runs a spline through 'via' instead, tangent to the route
    at both joins. Buildings, props and terrain then follow the new line.
    """
    for cut in city.get('shortcuts', ()):
        a = np.asarray(proj.to_xz(*cut['from']))
        b = np.asarray(proj.to_xz(*cut['to']))
        i = int(np.argmin(np.linalg.norm(dense - a, axis=1)))
        j = int(np.argmin(np.linalg.norm(dense - b, axis=1)))
        if i < 1 or j <= i + 2 or j >= len(dense) - 1:
            raise ValueError(f'shortcut {cut} does not follow the route order')
        if np.linalg.norm(dense[i] - a) > 15 or np.linalg.norm(dense[j] - b) > 15:
            raise ValueError(f'shortcut {cut} ends are off the route')
        points = [dense[i]] + [list(proj.to_xz(*ll)) for ll in cut.get('via', ())] + [dense[j]]
        inserted = _spline_section(points, dense[i + 1] - dense[i - 1], dense[j + 1] - dense[j - 1])
        dense = np.vstack([dense[:i], inserted, dense[j + 1:]])
    return dense


def route_tirana_polytechnic_uturn(dense):
    """A separated return past Polytechnic, towards Blloku.

    The real boulevard's carriageways are closer than the game's 20 m road.
    Offset the return slightly west as a racing adaptation to avoid overlapping
    racing surfaces/barriers, then follow Ismail Qemali into Blloku.
    """
    stadium = np.array([209.69, 1007.23])
    blloku = np.array([-40.09, 736.43])
    i = int(np.argmin(np.linalg.norm(dense - stadium, axis=1)))
    j = int(np.argmin(np.linalg.norm(dense - blloku, axis=1)))
    if i < 1 or j <= i + 10 or j >= len(dense) - 1:
        raise ValueError('Polytechnic U-turn endpoints do not match expected OSM route')
    points = [dense[i], [220, 1050], [228, 1095], [225, 1120],
              [207, 1133], [185, 1120], [176, 1090], [168, 1050],
              [157, 1000], [145, 940], [133, 880], [122, 820],
              [112, 760], [105, 725], [90, 710], [50, 716], [0, 725], dense[j]]
    inserted = _spline_section(points, dense[i + 1] - dense[i - 1],
                               dense[j + 1] - dense[j - 1])
    return np.vstack([dense[:i], inserted, dense[j + 1:]])


def smooth_tirana_stadium_approach(dense):
    """Smooth a short OSM carriageway jog on the stadium approach."""
    start = np.array([320.0, 849.0])
    end = np.array([340.0, 915.0])
    i = int(np.argmin(np.linalg.norm(dense - start, axis=1)))
    j = int(np.argmin(np.linalg.norm(dense - end, axis=1)))
    if i < 1 or j <= i + 10 or j >= len(dense) - 1:
        raise ValueError('Stadium approach endpoints do not match expected route')
    inserted = _spline_section([dense[i], [337, 849], [352, 855], [361, 867],
                                [359, 882], [351, 899], dense[j]],
                               dense[i + 1] - dense[i - 1], dense[j + 1] - dense[j - 1])
    return np.vstack([dense[:i], inserted, dense[j + 1:]])


def clear_tirana_stadium_corner(dense):
    """Keep the 20 m racing surface outside the stadium's northwest corner.

    The underlying OSM street is narrower than the raceway. A tapered local
    shift of up to 12 m provides clearance while keeping the mapped stadium in
    its surveyed location and the route on the approach beside it.
    """
    centre = np.array([351.3, 922.9])
    distance = np.linalg.norm(dense - centre, axis=1)
    weight = np.exp(-0.5 * (distance / 35.0) ** 2)
    return dense + weight[:, None] * np.array([-12.0, -12.0]) / np.sqrt(2.0)


def route_tirana_museum_front(dense):
    """Join the Eye to Xhorxh W. Bush by the Museum's square-side facade.

    Part of Skanderbeg Square is pedestrianised in real life; the short link
    is a fictional race event adaptation, keeping the museum's footprint clear.
    """
    eye = np.array([-209.53, -78.29])
    i = int(np.argmin(np.linalg.norm(dense - eye, axis=1)))
    if i < 1 or i >= len(dense) - 10:
        raise ValueError('Museum approach does not match the expected route')
    points = [dense[i], [-219, -135], [-205, -148], [-170, -145],
              [-130, -145], [-80, -145], [-15, -145], [50, -130],
              [110, -100], [170, -75], [230, -65], [270, -90], dense[0]]
    inserted = _spline_section(points, dense[i + 1] - dense[i - 1], dense[1] - dense[-1])
    return np.vstack([dense[:i], inserted[:-1]])


def place_tirana_finish(points, city, proj):
    """Start/finish at the National Museum's square-side frontage."""
    x, z = proj.to_xz(41.3288475, 19.8164193)
    start = min(range(len(points)), key=lambda i: (points[i][0] - x) ** 2 + (points[i][2] - z) ** 2)
    return points[start:] + points[:start]


def smooth_elevation(y, spacing, max_grade=0.085):
    """Smooth the lap's profile until no step is steeper than `max_grade`
    (8.5 %; Gjirokastër's old-town streets keep their real 13 %)."""
    y = smooth_closed(y[:, None], 16, 4)[:, 0]
    for _ in range(12):
        slope = np.abs(np.diff(np.concatenate([y, y[:1]]))) / spacing
        if slope.max() < max_grade:
            break
        y = smooth_closed(y[:, None], 12, 1)[:, 0]
    return y


class TrackRef:
    """Distance queries against the dense centreline."""

    def __init__(self, xz, y):
        self.xz = xz
        self.y = y
        n = len(xz)
        nxt = np.roll(xz, -1, axis=0)
        t = nxt - xz
        t /= np.linalg.norm(t, axis=1)[:, None]
        self.tan = t
        self.nrm = np.stack([-t[:, 1], t[:, 0]], axis=1)  # left normal in xz
        # grid index for fast queries
        self.cell = 40.0
        self.grid = {}
        for i, (x, z) in enumerate(xz):
            self.grid.setdefault((int(x // self.cell), int(z // self.cell)), []).append(i)

        self.coarse = xz[::8]

    def coarse_dist(self, x, z):
        return float(np.min(np.hypot(self.coarse[:, 0] - x, self.coarse[:, 1] - z)))

    def nearest(self, x, z, rad_cells=2):
        cx, cz = int(x // self.cell), int(z // self.cell)
        best, bi = 1e18, -1
        # expand rings until a hit is found (then one more ring for safety)
        r = 0
        while r <= rad_cells:
            for dx in range(-r, r + 1):
                for dz in range(-r, r + 1):
                    if max(abs(dx), abs(dz)) != r:
                        continue
                    for i in self.grid.get((cx + dx, cz + dz), ()):
                        d = (self.xz[i, 0] - x) ** 2 + (self.xz[i, 1] - z) ** 2
                        if d < best:
                            best, bi = d, i
            if bi >= 0 and r >= 1 and math.sqrt(best) <= (r - 0.5) * self.cell:
                break
            r += 1
        if bi < 0:
            d = np.hypot(self.xz[:, 0] - x, self.xz[:, 1] - z)
            bi = int(np.argmin(d))
            best = d[bi] ** 2
        return math.sqrt(best), bi

    def signed_lateral(self, x, z):
        d, i = self.nearest(x, z)
        v = np.array([x, z]) - self.xz[i]
        lat = float(v @ self.nrm[i])
        return d, lat, i


# --------------------------------------------------------------------------- terrain
def _other_legs_low(ref, x, z, i, radius):
    """The lowest road point within `radius` of (x, z) that lies more than
    three radii along the lap from point `i` (another leg), minus 0.5 m; inf
    when there is none."""
    n = len(ref.xz)
    spacing = float(np.mean(np.linalg.norm(np.diff(ref.xz[:64], axis=0), axis=1)))
    apart = int(3.0 * radius / max(spacing, 1e-6))
    low = np.inf
    cx, cz = int(x // ref.cell), int(z // ref.cell)
    reach = int(math.ceil(radius / ref.cell))
    for dx in range(-reach, reach + 1):
        for dz in range(-reach, reach + 1):
            for j in ref.grid.get((cx + dx, cz + dz), ()):
                gap = abs(j - i)
                if min(gap, n - gap) <= apart:
                    continue
                if (ref.xz[j, 0] - x) ** 2 + (ref.xz[j, 1] - z) ** 2 <= radius * radius:
                    low = min(low, ref.y[j] - 0.5)
    return low


def conform_terrain(h, x0, z0, cell, ref, hw, fill=False):
    """Carve every grid corner supporting the road below its lowest nearby height.

    A 15 m DEM cell straddles narrow roads. Averaging heights only inside the
    road width leaves uphill corners poking through when Godot interpolates the
    grid, especially on hairpins. Include a full cell diagonal and take the
    minimum nearby road elevation instead of averaging opposing slopes.
    """
    n = h.shape[0]
    inner = hw + math.sqrt(2.0) * cell + 3.0
    outer = inner + 2.0 * cell
    r = int(math.ceil(outer / cell)) + 1
    target = np.full_like(h, np.inf)
    for i, (x, z) in enumerate(ref.xz):
        cx = int(round((x - x0) / cell))
        cz = int(round((z - z0) / cell))
        for dz in range(-r, r + 1):
            rz = cz + dz
            if not 0 <= rz < n:
                continue
            for dx in range(-r, r + 1):
                rx = cx + dx
                if not 0 <= rx < n:
                    continue
                d = math.hypot(x0 + rx * cell - x, z0 + rz * cell - z)
                if d <= outer:
                    target[rz, rx] = min(target[rz, rx], ref.y[i] - 0.5)
    for rz, rx in zip(*np.nonzero(np.isfinite(target))):
        d, i = ref.nearest(x0 + rx * cell, z0 + rz * cell)
        if fill:
            # Steep streets and switchbacks (Gjirokastër): the ground follows
            # the nearest road, not the lowest one within 60 m, which on a
            # 13 % grade is the same street 8 m further down and at a
            # switchback the leg below; a corner that carries another leg's
            # carriageway still goes down to that leg.
            target[rz, rx] = min(ref.y[i] - 0.5, _other_legs_low(ref, x0 + rx * cell, z0 + rz * cell, i, hw + 1.5 * cell))
        u = min(1.0, max(0.0, (d - inner) / (outer - inner)))
        blend = 1.0 - u * u * (3.0 - 2.0 * u)
        # Only cut terrain; do not raise it above a lower road on a nearby bend.
        shaped = h[rz, rx] * (1 - blend) + target[rz, rx] * blend
        # `fill`: also bank the ground up to a road the profile holds above it
        # (target is the lowest road nearby, so no lower road is buried).
        h[rz, rx] = max(h[rz, rx], shaped) if fill and shaped > h[rz, rx] else min(h[rz, rx], shaped)
    if fill:
        _settle_under_road(h, x0, z0, cell, ref, hw)
    return h


def _settle_under_road(h, x0, z0, cell, ref, hw, clearance=0.2, passes=6):
    """Following the nearest road point, a corner on the inside of a climbing
    bend can take a height from further up the street and lift the ground
    through the carriageway's edge. Lower the four corners round any point of
    the carriageway the ground stands within `clearance` of."""
    n = h.shape[0]
    for _ in range(passes):
        changed = False
        for i in range(len(ref.xz)):
            for lat in (-hw, -0.5 * hw, 0.0, 0.5 * hw, hw):
                px = ref.xz[i, 0] + ref.nrm[i, 0] * lat
                pz = ref.xz[i, 1] + ref.nrm[i, 1] * lat
                fx = (px - x0) / cell
                fz = (pz - z0) / cell
                ix, iz = int(math.floor(fx)), int(math.floor(fz))
                if not (0 <= ix < n - 1 and 0 <= iz < n - 1):
                    continue
                tx, tz = fx - ix, fz - iz
                g = (h[iz, ix] * (1 - tx) * (1 - tz) + h[iz, ix + 1] * tx * (1 - tz)
                     + h[iz + 1, ix] * (1 - tx) * tz + h[iz + 1, ix + 1] * tx * tz)
                excess = g - (ref.y[i] - clearance)
                if excess > 0.0:
                    h[iz:iz + 2, ix:ix + 2] -= excess + 0.02
                    changed = True
        if not changed:
            break


def min_filter(h):
    p = np.pad(h, 1, mode='edge')
    out = h.copy()
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            out = np.minimum(out, p[1 + dy:1 + dy + h.shape[0], 1 + dx:1 + dx + h.shape[1]])
    return out


def mean_filter(h):
    p = np.pad(h, 1, mode='edge')
    acc = np.zeros_like(h)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            acc += p[1 + dy:1 + dy + h.shape[0], 1 + dx:1 + dx + h.shape[1]]
    return acc / 9.0


def sample_grid(h, x0, z0, cell, x, z):
    n = h.shape[0]
    fx = np.clip((np.asarray(x) - x0) / cell, 0, n - 1.001)
    fz = np.clip((np.asarray(z) - z0) / cell, 0, n - 1.001)
    ix, iz = np.floor(fx).astype(int), np.floor(fz).astype(int)
    tx, tz = fx - ix, fz - iz
    return (h[iz, ix] * (1 - tx) * (1 - tz) + h[iz, ix + 1] * tx * (1 - tz)
            + h[iz + 1, ix] * (1 - tx) * tz + h[iz + 1, ix + 1] * tx * tz)


# --------------------------------------------------------------------------- buildings
def parse_height(tags, seed, style):
    h = tags.get('height')
    if h:
        try:
            return max(3.0, float(str(h).replace('m', '').strip().split(';')[0]))
        except ValueError:
            pass
    lv = tags.get('building:levels')
    if lv:
        try:
            return max(3.0, float(str(lv).split(';')[0]) * 3.1 + 1.0)
        except ValueError:
            pass
    b = tags.get('building', 'yes')
    if b in ('house', 'detached', 'semidetached_house', 'bungalow', 'hut', 'shed', 'garage', 'garages'):
        return 4.0 + 4.0 * rnd(seed, 1)
    if b in ('apartments', 'commercial', 'office', 'hotel'):
        return 14.0 + 16.0 * rnd(seed, 1)
    if style in ('tirana', 'modern'):
        return 7.0 + 12.0 * rnd(seed, 1)
    return 5.5 + 6.0 * rnd(seed, 1)


def poly_area(p):
    a = 0.0
    for i in range(len(p)):
        x0, y0 = p[i]
        x1, y1 = p[(i + 1) % len(p)]
        a += x0 * y1 - x1 * y0
    return abs(a) / 2


def clean_ring(ring):
    if len(ring) > 1 and ring[0] == ring[-1]:
        ring = ring[:-1]
    out = []
    for p in ring:
        if not out or math.hypot(p[0] - out[-1][0], p[1] - out[-1][1]) > 0.3:
            out.append(p)
    if len(out) > 2 and math.hypot(out[0][0] - out[-1][0], out[0][1] - out[-1][1]) <= 0.3:
        out.pop()
    # enforce counter-clockwise in (x, z) plane mathematically (x right, z down => visually clockwise)
    if len(out) >= 3:
        a = 0.0
        for i in range(len(out)):
            x0, y0 = out[i]
            x1, y1 = out[(i + 1) % len(out)]
            a += x0 * y1 - x1 * y0
        if a < 0:
            out.reverse()
    return out


def landmark_clearance_zones(city, proj, margin=1.0):
    """Small local keepouts around explicitly relocated racing landmarks."""
    zones = []
    for ll, (hx, hz) in city.get('scenery_clearances', ()):
        x, z = proj.to_xz(*ll)
        zones.append((x - hx, z - hz, x + hx, z + hz))
    for landmark in city.get('landmarks', []):
        if 'clear_half' not in landmark:
            continue
        x, z = proj.to_xz(*landmark['ll'])
        x += landmark.get('offset_x', 0)
        z += landmark.get('offset_z', 0)
        hx, hz = landmark['clear_half']
        zones.append((x - hx - margin, z - hz - margin, x + hx + margin, z + hz + margin))
    return zones


def overlaps_landmark_bounds(points, zones):
    """Conservatively reject footprints or points inside landmark keepouts."""
    arr = np.asarray(points)
    xmin, zmin = arr.min(axis=0)
    xmax, zmax = arr.max(axis=0)
    return any(xmax >= x0 and xmin <= x1 and zmax >= z0 and zmin <= z1
               for x0, z0, x1, z1 in zones)


def sightline_rays(city, proj, ref, terrain_sample):
    """city['sightlines']: [{'eyes': [ll, ...], 'targets': [(ll, rise m), ...]}].
    Eye points every ~10 m along each polyline of road positions, 2 m above
    the road (the chase camera); targets `rise` above their ground. Returns
    [(eye xyz, target xyz)] for blocks_sightline()."""
    rays = []
    for line in city.get('sightlines', ()):
        pts = np.array([proj.to_xz(*ll) for ll in line['eyes']], float)
        eyes = []
        for a, b in zip(pts[:-1], pts[1:]):
            n = max(1, int(np.linalg.norm(b - a) / 10.0))
            eyes += [a + (b - a) * k / n for k in range(n)]
        eyes.append(pts[-1])
        for ll, rise in line['targets']:
            tx, tz = proj.to_xz(*ll)
            target = np.array([tx, float(terrain_sample(np.array([tx]), np.array([tz]))[0]) + rise, tz])
            for e in eyes:
                y = ref.y[ref.nearest(e[0], e[1])[1]] + 2.0
                rays.append((np.array([e[0], y, e[1]]), target))
    return rays


def _inside(poly, x, z):
    """Even-odd test of points (x, z arrays) against a polygon ring."""
    inside = np.zeros(len(x), bool)
    n = len(poly)
    for i in range(n):
        x0, z0 = poly[i]
        x1, z1 = poly[(i + 1) % n]
        cross = (z0 > z) != (z1 > z)
        with np.errstate(divide='ignore', invalid='ignore'):
            xi = x0 + (z - z0) * (x1 - x0) / (z1 - z0)
        inside ^= cross & (x < xi)
    return inside


def blocks_sightline(ring, top, rays):
    """True when a building (footprint ring, roof height `top`) stands in front
    of a target along any (eye, target) ray: the ray passes over its footprint
    lower than its roof."""
    arr = np.asarray(ring, float)
    lo, hi = arr.min(axis=0) - 1.0, arr.max(axis=0) + 1.0
    for eye, target in rays:
        e, t = eye[[0, 2]], target[[0, 2]]
        if (max(e[0], t[0]) < lo[0] or min(e[0], t[0]) > hi[0] or max(e[1], t[1]) < lo[1] or min(e[1], t[1]) > hi[1]):
            continue
        steps = np.linspace(0.0, 1.0, max(2, int(np.linalg.norm(t - e) / 1.5)))
        pts = e[None, :] + steps[:, None] * (t - e)[None, :]
        near = (pts[:, 0] >= lo[0]) & (pts[:, 0] <= hi[0]) & (pts[:, 1] >= lo[1]) & (pts[:, 1] <= hi[1])
        if not near.any():
            continue
        hit = _inside(arr, pts[near, 0], pts[near, 1])
        if hit.any():
            line_y = eye[1] + steps[near][hit] * (target[1] - eye[1])
            if (top > line_y).any():
                return True
    return False


def build_buildings(osm, ref, hw, terrain_sample, style, out_path, landmark_buildings=(), landmark_zones=(), height_fn=None, radius=BUILD_RADIUS, palette=None, sightlines=()):
    excluded_ids = set(landmark_buildings)
    excluded_ways = set(excluded_ids)
    for rel in osm.rels:
        if rel['id'] in excluded_ids:
            excluded_ways.update(m['ref'] for m in rel.get('members', []) if m['type'] == 'way')
    footprints = []
    for w in osm.ways.values():
        tags = w.get('tags') or {}
        if w['id'] in excluded_ways:
            continue
        if 'building' not in tags or tags.get('building') == 'no':
            continue
        if w['nodes'][0] != w['nodes'][-1]:
            continue
        footprints.append((w['id'], tags, osm.coords(w)))
    for rel in osm.rels:
        if rel['id'] in excluded_ids:
            continue
        tags = rel.get('tags') or {}
        if 'building' not in tags:
            continue
        for k, ring in enumerate(osm.rings_of_relation(rel)):
            footprints.append((f"r{rel['id']}_{k}", tags, ring))
    log(f'  buildings: {len(footprints)} footprints')

    chunks = {}
    kept = 0
    cleared = 0
    pal = PALETTES.get(palette or style, PALETTES['old'])
    for bid, tags, ring in footprints:
        ring = clean_ring(ring)
        if len(ring) < 3:
            continue
        if overlaps_landmark_bounds(ring, landmark_zones):
            continue
        arr = np.array(ring)
        cx, cz = arr.mean(axis=0)
        if math.hypot(cx, cz) > radius:
            continue
        area = poly_area(ring)
        if area < 12:
            continue
        # keep buildings near the track; distant ones only when tall enough to show on the skyline
        d_track = ref.coarse_dist(cx, cz)
        pre_h = parse_height(tags, bid, style)
        override = height_fn(ref, bid, tags, cx, cz) if height_fn else None
        if override is not None:
            pre_h = override
        if d_track > BUILD_NEAR and not (pre_h > 22 and d_track < BUILD_RADIUS):
            continue
        # push away from the track corridor
        lats = []
        dmin = 1e9
        for (x, z) in ring:
            d, lat, i = ref.signed_lateral(x, z)
            lats.append(lat)
            dmin = min(dmin, d)
        if dmin < hw + 2.5:
            if min(lats) < 0 < max(lats) or dmin < 1.0 and min(abs(l) for l in lats) < 1.0:
                continue  # straddles the centreline
            side = 1.0 if np.mean(lats) > 0 else -1.0
            push = (hw + 2.5) - min(abs(l) for l in lats)
            d0, _, i0 = ref.signed_lateral(cx, cz)
            nrm = ref.nrm[i0] * side
            arr = arr + nrm[None, :] * push
            ring = [tuple(p) for p in arr]
            cx, cz = arr.mean(axis=0)
            if math.hypot(cx, cz) > radius:
                continue
            # still intersecting? (corner cases around curves)
            if min(ref.nearest(x, z)[0] for x, z in ring) < hw + 1.0:
                continue
        if overlaps_landmark_bounds(ring, landmark_zones):
            continue
        height = override if override is not None else parse_height(tags, bid, style)
        base = float(terrain_sample(arr[:, 0], arr[:, 1]).min()) - 0.6
        top = base + height
        if sightlines and blocks_sightline(ring, top + 2.0, sightlines):
            cleared += 1
            continue
        seed_c = rnd(bid, 2)
        col = pal[int(seed_c * len(pal)) % len(pal)]
        if override is not None:
            # Lungomare's blocks: mostly white, some in seaside pastels.
            col = SEAFRONT_PASTELS[int(seed_c * len(SEAFRONT_PASTELS)) % len(SEAFRONT_PASTELS)]
        shade = 0.85 + 0.3 * rnd(bid, 3)
        col = tuple(min(1.0, c * shade) for c in col)
        # Seaside high-rises are plastered apartment blocks, not glass towers.
        tall_glass = height > 30 and rnd(bid, 4) < 0.6 and style != 'seaside'
        glass = 1.0 if tall_glass or tags.get('building') in ('office', 'hotel') and height > 18 else 0.0
        if glass:
            col = (0.35, 0.45, 0.55)
        kind = 1.0 if glass else 0.0
        key = (int(math.floor(cx / CHUNK)), int(math.floor(cz / CHUNK)))
        ch = chunks.setdefault(key, {'wall': [], 'roof': []})

        # walls
        n = len(ring)
        wp, wn, wuv, wc, wi = ch['wall'] and ch['wall'][-1] or ([], [], [], [], [])
        if not ch['wall']:
            ch['wall'].append((wp, wn, wuv, wc, wi))
        u = 0.0
        for i in range(n):
            x0, z0 = ring[i]
            x1, z1 = ring[(i + 1) % n]
            L = math.hypot(x1 - x0, z1 - z0)
            if L < 0.2:
                continue
            nx, nz = (z1 - z0) / L, -(x1 - x0) / L   # outward normal for CCW (x, z) rings
            k = len(wp)
            wp += [(x0, base, z0), (x1, base, z1), (x1, top, z1), (x0, top, z0)]
            wn += [(nx, 0, nz)] * 4
            wuv += [(u, 0), (u + L, 0), (u + L, height), (u, height)]
            wc += [(col[0], col[1], col[2], kind)] * 4
            wi += [(k, k + 2, k + 1), (k, k + 3, k + 2)]
            u += L
        # roof
        rp, rn, ruv, rc, ri = ch['roof'] and ch['roof'][-1] or ([], [], [], [], [])
        if not ch['roof']:
            ch['roof'].append((rp, rn, ruv, rc, ri))
        small = area < 320 and height < 12
        k0 = len(rp)
        if small and style in ('old', 'stone', 'seaside') and n <= 8:
            ridge = min(3.2, 0.28 * math.sqrt(area)) + 0.5
            rcol = (0.62, 0.36, 0.25) if style != 'stone' else (0.45, 0.45, 0.45)
            rp.append((cx, top + ridge, cz))
            rn.append((0, 1, 0))
            ruv.append((cx, cz))
            rc.append((rcol[0], rcol[1], rcol[2], 0.5))
            for i in range(n):
                x0, z0 = ring[i]
                x1, z1 = ring[(i + 1) % n]
                k = len(rp)
                rp += [(x0, top, z0), (x1, top, z1)]
                ex, ez = x1 - x0, z1 - z0
                nx, ny, nz = ez, (ex * ex + ez * ez) ** 0.5 * 0.9, -ex
                ln = (nx * nx + ny * ny + nz * nz) ** 0.5 or 1
                rn += [(nx / ln, ny / ln, nz / ln)] * 2
                ruv += [(x0, z0), (x1, z1)]
                rc += [(rcol[0], rcol[1], rcol[2], 0.5)] * 2
                ri.append((k0, k + 1, k))
        else:
            tris = earcut(ring)
            rcol = (0.30, 0.30, 0.32) if not glass else (0.25, 0.30, 0.35)
            for (x, z) in ring:
                rp.append((x, top, z))
                rn.append((0, 1, 0))
                ruv.append((x, z))
                rc.append((rcol[0], rcol[1], rcol[2], 0.5))
            for a, b, c in tris:
                ri.append((k0 + a, k0 + c, k0 + b))
        kept += 1

    g = GLB()
    m_wall = g.material('facade', (0.8, 0.8, 0.8, 1), 0.0, 0.7)
    m_roof = g.material('roof', (0.35, 0.35, 0.35, 1), 0.0, 0.9)
    roots = []
    tri_total = 0
    for (kx, kz), ch in sorted(chunks.items()):
        ox, oz = (kx + 0.5) * CHUNK, (kz + 0.5) * CHUNK
        prims = []
        for name, mat in (('wall', m_wall), ('roof', m_roof)):
            for (p, nrm, uv, c, idx) in ch[name]:
                if not idx:
                    continue
                pos = np.array(p, dtype=np.float32)
                pos[:, 0] -= ox
                pos[:, 2] -= oz
                prims.append({'pos': pos, 'nrm': np.array(nrm, np.float32), 'uv': np.array(uv, np.float32),
                              'col': np.array(c, np.float32), 'idx': np.array(idx, np.uint32).ravel(), 'mat': mat})
                tri_total += len(idx)
        mi = g.mesh(f'chunk_{kx}_{kz}', prims)
        if mi is not None:
            roots.append(g.node(f'chunk_{kx}_{kz}', mi, (ox, 0, oz)))
    size = g.write(out_path, roots)
    log(f'  buildings kept {kept}, cleared {cleared} from sight lines, chunks {len(roots)}, tris {tri_total}, glb {size // 1024} kB')
    return kept


# --------------------------------------------------------------------------- splat + props
def build_splat(osm, ref, hw, out_png, map_draw=None, map_tf=None, span=SPLAT_SPAN):
    S = SPLAT_SIZE
    k = S / span

    def tf(p):
        return ((p[0] + span / 2) * k, (p[1] + span / 2) * k)

    road = Image.new('L', (S, S), 0)
    green = Image.new('L', (S, S), 0)
    water = Image.new('L', (S, S), 0)
    urban = Image.new('L', (S, S), 0)
    dr, dg, dw, du = ImageDraw.Draw(road), ImageDraw.Draw(green), ImageDraw.Draw(water), ImageDraw.Draw(urban)

    def polys(filter_fn):
        for w in osm.ways.values():
            tags = w.get('tags') or {}
            if filter_fn(tags) and w['nodes'][0] == w['nodes'][-1]:
                yield osm.coords(w)
        for rel in osm.rels:
            tags = rel.get('tags') or {}
            if filter_fn(tags):
                for ring in osm.rings_of_relation(rel):
                    yield ring

    for ring in polys(lambda t: t.get('landuse') in URBAN_LANDUSE):
        du.polygon([tf(p) for p in ring], fill=255)
    for ring in polys(lambda t: t.get('landuse') in GREEN_LANDUSE or t.get('leisure') in ('park', 'pitch', 'garden')
                      or t.get('natural') in ('wood', 'scrub', 'grassland')):
        dg.polygon([tf(p) for p in ring], fill=255)
    for ring in polys(lambda t: t.get('natural') == 'water' or t.get('landuse') == 'reservoir' or t.get('water')):
        dw.polygon([tf(p) for p in ring], fill=255)
    for w in osm.ways.values():
        tags = w.get('tags') or {}
        ww = tags.get('waterway')
        if ww in ('river', 'canal', 'stream'):
            width = {'river': 14, 'canal': 8, 'stream': 3}[ww]
            dw.line([tf(p) for p in osm.coords(w)], fill=255, width=max(2, int(width * k)))
        hw_tag = tags.get('highway')
        if hw_tag and hw_tag in ROAD_WIDTH and tags.get('area') != 'yes':
            width = ROAD_WIDTH[hw_tag]
            dr.line([tf(p) for p in osm.coords(w)], fill=255, width=max(1, int(round(width * k))), joint='curve')
    # the race track itself (wider than its OSM street)
    track_pts = [tf(p) for p in ref.xz] + [tf(ref.xz[0])]
    dr.line(track_pts, fill=255, width=max(2, int(round((2 * hw + 4) * k))), joint='curve')
    # buildings footprints raise the "urban" channel too
    for ring in polys(lambda t: 'building' in t):
        du.polygon([tf(p) for p in ring], fill=255)
    urban = urban.filter(ImageFilter.MaxFilter(9)).filter(ImageFilter.GaussianBlur(2))
    green = green.filter(ImageFilter.GaussianBlur(1))
    water = water.filter(ImageFilter.GaussianBlur(0.6))
    road = road.filter(ImageFilter.GaussianBlur(0.5))
    img = Image.merge('RGBA', (road, green, water, urban))
    img.save(out_png, optimize=True)
    return img


def median_ends(ref, proj, cfg):
    """[[x, z], [x, z]] where a median {'from': ll, 'to': ll} starts and ends,
    snapped to the lap's first pass by that stretch."""
    idx = seafront.stretch(ref, proj, cfg)
    return [[round(float(v), 2) for v in ref.xz[i]] for i in (idx[0], idx[-1])]


def build_props(osm, ref, hw, terrain_sample, city, proj, out_json, landmark_tf, seafront_props=None):
    lamps, trees = [], []
    radius = city.get("prop_radius", PROP_RADIUS)
    for nid, (x, z, tags) in osm.nodes.items():
        if not tags or math.hypot(x, z) > radius:
            continue
        d, lat, i = ref.signed_lateral(x, z)
        if tags.get('highway') == 'street_lamp' and d > hw + 1.0:
            lamps.append([round(x, 1), round(float(terrain_sample([x], [z])[0]), 1), round(z, 1)])
        elif tags.get('natural') == 'tree' and d > hw + 2.0:
            trees.append([round(x, 1), round(float(terrain_sample([x], [z])[0]), 1), round(z, 1), round(0.8 + 0.6 * rnd(nid), 2)])
    # scatter trees in parks/woods
    rng = np.random.default_rng(h32(city))
    for w in osm.ways.values():
        tags = w.get('tags') or {}
        if not (tags.get('leisure') in ('park', 'garden') or tags.get('landuse') in ('forest', 'grass', 'cemetery') or tags.get('natural') == 'wood'):
            continue
        if w['nodes'][0] != w['nodes'][-1]:
            continue
        ring = clean_ring(osm.coords(w))
        if len(ring) < 3:
            continue
        arr = np.array(ring)
        if math.hypot(*arr.mean(axis=0)) > radius:
            continue
        area = poly_area(ring)
        n = min(400, int(area / 220))
        if n == 0:
            continue
        mn, mx = arr.min(axis=0), arr.max(axis=0)
        img = Image.new('L', (64, 64), 0)
        sc = 64 / np.maximum(mx - mn, 1e-3)
        ImageDraw.Draw(img).polygon([((p[0] - mn[0]) * sc[0], (p[1] - mn[1]) * sc[1]) for p in ring], fill=255)
        mask = np.array(img)
        cand = rng.uniform(mn, mx, size=(n * 3, 2))
        for (x, z) in cand:
            px, pz = int((x - mn[0]) * sc[0]), int((z - mn[1]) * sc[1])
            if 0 <= px < 64 and 0 <= pz < 64 and mask[pz, px] and ref.nearest(x, z)[0] > hw + 3.0:
                trees.append([round(float(x), 1), round(float(terrain_sample([x], [z])[0]), 1), round(float(z), 1), round(0.7 + 0.7 * rng.random(), 2)])
                if len(trees) >= 6000:
                    break
        if len(trees) >= 6000:
            break
    # Wooded hillsides named in the config (Berat's castle hill and the slope
    # above Gorica): trees on open ground, never on a mapped building or the road.
    if city.get('woods'):
        from PIL import Image as _Image, ImageDraw as _Draw
        quarters = [p for name, p in old_quarters.quarter_polygons(city.get('old_quarters', {}), osm, proj)]
        for wood in city['woods']:
            poly = [proj.to_xz(lat, lon) for lat, lon in wood['poly']]
            every = float(wood.get('every', 210.0))
            arr = np.array(poly)
            mn, mx = arr.min(axis=0), arr.max(axis=0)
            res = 2.0
            wpx, hpx = int((mx[0] - mn[0]) / res) + 1, int((mx[1] - mn[1]) / res) + 1
            mask = _Image.new('L', (wpx, hpx), 0)
            md = _Draw.Draw(mask)
            md.polygon([((p[0] - mn[0]) / res, (p[1] - mn[1]) / res) for p in poly], fill=255)
            if not wood.get('in_quarters', False):
                for q in quarters:
                    if len(q) > 2:
                        md.polygon([((x - mn[0]) / res, (z - mn[1]) / res) for x, z in q], fill=0)
            for w in osm.ways.values():
                if 'building' not in (w.get('tags') or {}):
                    continue
                ring = osm.coords(w)
                if not ring or not any(mn[0] - 20 < x < mx[0] + 20 and mn[1] - 20 < z < mx[1] + 20 for x, z in ring[:1]):
                    continue
                md.polygon([((x - mn[0]) / res, (z - mn[1]) / res) for x, z in ring], fill=0, outline=0)
            mask = np.array(mask.filter(ImageFilter.MinFilter(5)))
            area = float((mask > 0).sum()) * res * res
            n = int(area / every)
            cand = rng.uniform(mn, mx, size=(n * 3, 2))
            planted = 0
            for x, z in cand:
                px, pz = int((x - mn[0]) / res), int((z - mn[1]) / res)
                if 0 <= px < wpx and 0 <= pz < hpx and mask[pz, px] and ref.nearest(x, z)[0] > hw + 6.0:
                    trees.append([round(float(x), 1), round(float(terrain_sample([x], [z])[0]), 1), round(float(z), 1), round(0.75 + 0.75 * rng.random(), 2)])
                    planted += 1
                    if planted >= n:
                        break
            log(f'  woods: {planted} trees on {area / 10000:.1f} ha')
    # lamps along the track every 28 m, alternating sides, where OSM has none nearby
    track_lamps = []
    step = int(28 / SAMPLE)
    for i in range(0, len(ref.xz), step):
        side = 1 if (i // step) % 2 == 0 else -1
        p = ref.xz[i] + ref.nrm[i] * (hw + 1.2) * side
        track_lamps.append([round(float(p[0]), 1), round(float(ref.y[i]), 1), round(float(p[1]), 1), round(float(math.atan2(-ref.tan[i][0], -ref.tan[i][1])), 3)])
    zones = landmark_clearance_zones(city, proj)
    lamps = [l for l in lamps if not overlaps_landmark_bounds([(l[0], l[2])], zones)]
    trees = [t for t in trees if not overlaps_landmark_bounds([(t[0], t[2])], zones)]
    # Preserve the landmark sightline without clearing the surrounding grove.
    trees = [t for t in trees if not any((t[0] - x) ** 2 + (t[2] - z) ** 2 <= radius ** 2
                                         for x, z, radius in city.get('tree_view_exclusions', ()))]
    landmarks = []
    for lm in city.get('landmarks', []):
        x, z = proj.to_xz(*lm['ll'])
        x += lm.get('offset_x', 0)
        z += lm.get('offset_z', 0)
        y = float(terrain_sample([x], [z])[0]) + lm.get('offset_y', 0.0)
        entry = {'id': lm['id'], 'x': round(x, 1), 'y': round(y, 1), 'z': round(z, 1), 'yaw': lm.get('yaw', 0)}
        if 'island' in lm:
            # A roundabout island the race circles: as big as asked, but its
            # kerb 0.8 m clear of the road as built (bend smoothing pulls the
            # road in round the ring).
            gap = float(np.min(np.hypot(ref.xz[:, 0] - x, ref.xz[:, 1] - z))) - hw - 0.8
            entry['radius'] = round(min(float(lm['island']), gap), 1)
        landmarks.append(entry)
    cafes = []
    if city.get('style') == 'tirana':
        mask = blloku_building_mask(os.path.join(os.path.dirname(out_json), 'buildings.glb'))
        cafes = blloku_cafe_anchors(ref, hw, proj, terrain_sample, zones, mask)
    palms = []
    if seafront_props:
        mask = blloku_building_mask(os.path.join(os.path.dirname(out_json), 'buildings.glb'))
        idx, side = seafront_props['idx'], seafront_props['side']
        # Out-and-back: the land side of the seafront pass is the return
        # carriageway; terraces and palms stand beyond it.
        land_hw = hw + 2.0 * city['out_and_back']['offset'] if 'out_and_back' in city else hw
        sea_cafes = cafe_strip_anchors(ref, land_hw, terrain_sample, zones, mask, idx, (-side,), seafront.CAFE_SPACING, parasols=True, road_hw=hw)
        cafes += sea_cafes
        # A second row of palms along the land-side pavement, between terraces.
        land_palms = seafront.palms(ref, land_hw, idx, -side, *seafront_props['water'], terrain_sample, seafront_props['surface'], rnd,
                                    offset=2.6, avoid=[(c[0], c[2]) for c in sea_cafes], seed=500, road_hw=hw)
        palms = seafront_props['palms'] + land_palms
        # The promenade has its palms; drop mapped trees that would crowd them.
        trees = [t for t in trees if min((t[0] - q[0]) ** 2 + (t[2] - q[2]) ** 2 for q in palms) > 36.0] if palms else trees
    data = {'lamps': lamps, 'track_lamps': track_lamps, 'trees': trees, 'landmarks': landmarks, 'cafes': cafes}
    if palms:
        data['palms'] = palms
    if seafront_props:
        def in_building(x, z, r=1.5):
            square = [np.array([x + dx, z + dz]) for dx in (-r, r) for dz in (-r, r)]
            return blloku_building_overlap(square, mask)
        line = seafront.promenade(ref, hw, seafront_props['idx'], seafront_props['side'], *seafront_props['water'],
                                  terrain_sample, in_building)
        data['seafront'] = {'hw': hw, 'line': line}
    save_json(out_json, data)
    if palms or seafront_props:
        log(f'  seafront: {len(palms)} palms, {len(cafes)} café terraces')
    log(f'  props: {len(lamps)} lamps, {len(track_lamps)} track lamps, {len(trees)} trees, {len(landmarks)} landmarks')


def blloku_building_mask(path):
    """Read the extruded façade wall segments from this pipeline's GLB."""
    import json
    import struct
    with open(path, 'rb') as f:
        magic, version, _, json_len, _ = struct.unpack('<4sIIII', f.read(20))
        if magic != b'glTF' or version != 2:
            raise ValueError('Unexpected building GLB')
        gltf = json.loads(f.read(json_len))
        binary_len, _ = struct.unpack('<II', f.read(8))
        binary = f.read(binary_len)
    starts, ends = [], []
    for node in gltf['nodes']:
        primitive = gltf['meshes'][node['mesh']]['primitives'][0]
        accessor = gltf['accessors'][primitive['attributes']['POSITION']]
        view = gltf['bufferViews'][accessor['bufferView']]
        if accessor['componentType'] != 5126 or accessor['type'] != 'VEC3':
            raise ValueError('Unexpected building vertex format')
        offset = view.get('byteOffset', 0) + accessor.get('byteOffset', 0)
        vertices = np.frombuffer(binary, dtype='<f4', count=accessor['count'] * 3, offset=offset).reshape(-1, 3).copy()
        vertices += np.asarray(node.get('translation', (0, 0, 0)))
        if len(vertices) % 4:
            raise ValueError('Unexpected building facade layout')
        walls = vertices.reshape(-1, 4, 3)
        starts.append(walls[:, 0, :][:, [0, 2]])
        ends.append(walls[:, 1, :][:, [0, 2]])
    return np.concatenate(starts), np.concatenate(ends)


def blloku_building_overlap(corners, walls):
    """Check footprint corners, centre and edges against extruded buildings."""
    if walls is None:
        return False
    a, b = walls
    corners = np.asarray(corners)
    for point in list(corners) + [corners.mean(axis=0)]:
        upward = (a[:, 1] <= point[1]) & (b[:, 1] > point[1])
        downward = (b[:, 1] <= point[1]) & (a[:, 1] > point[1])
        intersection = (b[:, 0] - a[:, 0]) * (point[1] - a[:, 1]) / (b[:, 1] - a[:, 1] + 1e-20) + a[:, 0]
        right = point[0] < intersection
        if int(np.count_nonzero(upward & right)) != int(np.count_nonzero(downward & right)):
            return True
    # Corners are ordered around the footprint rather than across diagonals.
    for i, j in ((0, 1), (1, 3), (3, 2), (2, 0)):
        c, d = corners[i], corners[j]
        def cross2(x, y):
            return x[..., 0] * y[..., 1] - x[..., 1] * y[..., 0]
        overlaps_bounds = ((np.maximum(a[:, 0], b[:, 0]) >= min(c[0], d[0]))
                           & (np.minimum(a[:, 0], b[:, 0]) <= max(c[0], d[0]))
                           & (np.maximum(a[:, 1], b[:, 1]) >= min(c[1], d[1]))
                           & (np.minimum(a[:, 1], b[:, 1]) <= max(c[1], d[1])))
        if np.any(overlaps_bounds & (cross2(b - a, c - a) * cross2(b - a, d - a) <= 0)
                  & (cross2(d - c, a - c) * cross2(d - c, b - c) <= 0)):
            return True
    return False


def blloku_cafe_anchors(ref, hw, proj, terrain_sample, zones, walls=None):
    """Paired terraces on the Polytechnic-to-cathedral return via Blloku."""
    centre = np.asarray(proj.to_xz(41.3208399, 19.8182188))
    middle = int(np.argmin(np.linalg.norm(ref.xz - centre, axis=1)))
    spacing = float(np.median(np.linalg.norm(np.diff(ref.xz, axis=0), axis=1)))
    first = max(0, middle - int(180 / spacing))
    last = min(len(ref.xz), middle + int(300 / spacing) + 1)
    return cafe_strip_anchors(ref, hw, terrain_sample, zones, walls, list(range(first, last)), (-1.0, 1.0), 48.0)


def cafe_strip_anchors(ref, hw, terrain_sample, zones, walls, idx, sides, every, parasols=False, road_hw=None):
    """Terraces along the track samples `idx` on the given sides (+1 = +normal),
    `hw` + 4.5 m out; none within `road_hw` + 1 m of any road centreline.

    Keep the whole terrace, not just its centre, outside all track sections.
    Store the road and terrain elevations separately so foundations are only
    as tall as needed on the conformed road embankment.
    """
    spacing = float(np.median(np.linalg.norm(np.diff(ref.xz, axis=0), axis=1)))
    shift_step = max(1, int(round(6 / spacing)))
    anchors = []
    for k in range(0, len(idx), max(1, int(round(every / spacing)))):
        for side in sides:
            for shift in (0, 1, -1, 2, -2):
                kk = k + shift * shift_step
                if kk < 0 or kk >= len(idx):
                    continue
                j = idx[kk]
                tangent, normal = ref.tan[j], ref.nrm[j]
                yaw = math.atan2(-float(tangent[1]), float(tangent[0]))
                pos = ref.xz[j] + side * (hw + 4.5) * normal
                corners = [pos + dx * tangent + dz * normal
                           for dx in (-2.8, 2.8) for dz in (-1.55, 1.55)]
                if any(ref.nearest(*corner)[0] < (road_hw or hw) + 1.0 for corner in corners):
                    continue
                if overlaps_landmark_bounds([tuple(p) for p in corners], zones) or blloku_building_overlap(corners, walls):
                    continue
                ground = float(terrain_sample([pos[0]], [pos[1]])[0])
                anchors.append([round(float(pos[0]), 1), round(ground, 1),
                                round(float(pos[1]), 1), round(yaw, 3),
                                int(side), round(float(ref.y[j]), 2)] + ([1] if parasols else []))
                break
    return anchors


# --------------------------------------------------------------------------- debug map
def debug_map(osm, ref, hw, city, proj, path, span=4200, size=2100):
    k = size / span
    img = Image.new('RGB', (size, size), (24, 26, 30))
    d = ImageDraw.Draw(img)

    def tf(p):
        return ((p[0] + span / 2) * k, (p[1] + span / 2) * k)

    for w in osm.ways.values():
        tags = w.get('tags') or {}
        if 'building' in tags and w['nodes'][0] == w['nodes'][-1]:
            d.polygon([tf(p) for p in osm.coords(w)], fill=(60, 62, 70))
    for w in osm.ways.values():
        tags = w.get('tags') or {}
        hwt = tags.get('highway')
        if hwt in ROAD_WIDTH:
            col = (160, 160, 165) if hwt in ('primary', 'secondary', 'trunk') else (105, 105, 110)
            d.line([tf(p) for p in osm.coords(w)], fill=col, width=max(1, int(ROAD_WIDTH[hwt] * k)))
    if span <= 2500:
        seen = set()
        for w in osm.ways.values():
            tags = w.get('tags') or {}
            name = tags.get('name')
            if not name or tags.get('highway') not in ('primary', 'secondary', 'tertiary', 'trunk', 'residential', 'unclassified', 'pedestrian', 'living_street'):
                continue
            c = osm.coords(w)
            if len(c) < 2:
                continue
            mid = c[len(c) // 2]
            if math.hypot(*mid) > span / 2 or name in seen:
                continue
            seen.add(name)
            x, z = tf(mid)
            d.text((x, z), name[:28], fill=(230, 230, 120))
    pts = [tf(p) for p in ref.xz] + [tf(ref.xz[0])]
    d.line(pts, fill=(255, 60, 60), width=max(2, int(2 * hw * k)))
    d.ellipse([tf(ref.xz[0])[0] - 12, tf(ref.xz[0])[1] - 12, tf(ref.xz[0])[0] + 12, tf(ref.xz[0])[1] + 12], fill=(60, 255, 90))
    for i, (lat, lon) in enumerate(city['waypoints']):
        x, z = tf(proj.to_xz(lat, lon))
        d.ellipse([x - 7, y - 7, x + 7, y + 7] if False else [x - 7, z - 7, x + 7, z + 7], outline=(90, 180, 255), width=3)
        d.text((x + 9, z - 6), str(i), fill=(90, 180, 255))
    for lm in city.get('landmarks', []):
        x, z = tf(proj.to_xz(*lm['ll']))
        d.rectangle([x - 8, z - 8, x + 8, z + 8], outline=(255, 220, 60), width=3)
        d.text((x + 11, z - 6), lm['id'], fill=(255, 220, 60))
    d.text((10, 10), f"{city['name']}  track {ref.length:.0f} m  hw {hw} m", fill=(255, 255, 255))
    img.save(path)


# --------------------------------------------------------------------------- main
def build(cid, route_only=False):
    city = CITIES[cid]
    lat0, lon0 = city['origin']
    proj = Proj(lat0, lon0, city.get('latitude_compression', ()))
    hw = city['half_width']
    splat_span = city.get('splat_span', SPLAT_SPAN)
    out = ensure_dir(os.path.join(OUT, cid))
    log(f'[{cid}] build')
    osm = Osm(os.path.join(CACHE, 'osm', f'{cid}.json'), proj)

    # 1. route the loop
    g = Graph(osm, exclude_pedestrian=city.get('exclude_pedestrian', False), race_ways=city.get('race_ways', ()),
              race_connectors=city.get('race_connectors', ()))
    wps = [proj.to_xz(lat, lon) for lat, lon in city['waypoints']]
    if 'out_and_back' in city:
        raw = route_out_and_back(g, city, proj, hw)
    else:
        raw = route_loop(g, wps, city.get('leg_clearance', 0.0))
        if len(raw) != len(set(map(tuple, raw))):
            raise RuntimeError(f'{cid}: route doubles back; correct the city waypoints before export')
        if 'turnaround' in city:
            raw = route_vlore_turnaround(raw, city, proj)
    dense, length = resample_closed(raw, SAMPLE)
    dense = smooth_closed(dense, 7, 3)
    dense, length = resample_closed(dense, SAMPLE)
    if cid == 'tirane':
        dense = route_tirana_polytechnic_uturn(dense)
        dense = smooth_tirana_stadium_approach(dense)
        dense = clear_tirana_stadium_corner(dense)
        dense, length = resample_closed(dense, SAMPLE)
        dense = route_tirana_museum_front(dense)
        dense, length = resample_closed(dense, SAMPLE)
        dense = repair_road_bends(dense, hw)
        dense, length = resample_closed(dense, SAMPLE)
    if city.get('shortcuts'):
        dense = apply_shortcuts(dense, city, proj)
        dense, length = resample_closed(dense, SAMPLE)
    if city.get('repair_bends'):
        for sigma in (8, 12, 20):
            dense = repair_road_bends(dense, hw + 1.5, sigma)
            dense, length = resample_closed(dense, SAMPLE)
    if cid == 'vlore':
        if 'out_and_back' not in city:
            dense = separate_vlore_coastal_legs(dense, proj)
            dense, length = resample_closed(dense, SAMPLE)
        # Round the tight mapped junctions before baking terrain and meshes.
        for sigma in (8, 8, 12, 20, 24, 28):
            dense = repair_road_bends(dense, hw + 1.5, sigma)
            dense, length = resample_closed(dense, SAMPLE)
    if 'out_and_back' in city:
        check_carriageways_apart(dense, hw)
    log(f'  track length {length:.0f} m, {len(dense)} samples')

    # 2. terrain
    meta = load_json(os.path.join(CACHE, 'dem', f'{cid}_dem.json'))
    near = np.load(os.path.join(CACHE, 'dem', f'{cid}_near.npy'))
    far = np.load(os.path.join(CACHE, 'dem', f'{cid}_far.npy'))
    near = mean_filter(min_filter(near))
    nm = meta['near']
    y_raw = sample_grid(near, nm['x0'], nm['z0'], nm['cell'], dense[:, 0], dense[:, 1])
    river = None
    if city.get('river'):
        # The river's level comes from the DEM before any road shaping; the
        # race road is held at deck height where it crosses.
        river = River(city['river'], osm, near, nm)
        y_raw = river.hold_riverside(dense, y_raw)
        y_raw = river.lift_crossings(dense, y_raw, SAMPLE)
        log(f'  river {city["river"]["way_name"]}: {len(river.pts) * 5.0:.0f} m, surface '
            f'{river.surface[0]:.1f}..{river.surface[-1]:.1f} m, {len(river._cross)} crossings')
    if city.get('sea'):
        y_raw = np.maximum(y_raw, 1.5)
    if 'tunnel' in city:
        portals = [proj.to_xz(*ll) for ll in city['tunnel']]
        first, last = [int(np.argmin(np.linalg.norm(dense - p, axis=1))) for p in portals]
        # The DSM reports the top of the ridge above the tunnel. Hold the
        # coastal road at approach grade through the bore.
        approach = max(0, first - 24)
        exit = min(len(dense) - 1, last + 24)
        y_raw[approach:exit + 1] = np.linspace(y_raw[approach], y_raw[exit], exit - approach + 1)
    y = smooth_elevation(y_raw.astype(np.float64), SAMPLE, city.get('max_grade', 0.085))
    ref = TrackRef(dense, y)
    ref.length = length
    map_span = max(4200, city.get('osm_radius', 0) * 2)
    if route_only:
        debug_map(osm, ref, hw, city, proj, os.path.join(CACHE, f'{cid}_map.png'), span=map_span)
        debug_map(osm, ref, hw, city, proj, os.path.join(CACHE, f'{cid}_zoom.png'), span=1800, size=1800)
        return
    near = conform_terrain(near, nm['x0'], nm['z0'], nm['cell'], ref, hw, city.get('fill_terrain', False))
    if river is not None:
        river.fit_to_track(ref, hw)
        river.find_footbridges(osm)
        carved = river.carve(near, ref, hw)
        save_json(os.path.join(out, 'river.json'), river.to_json())
        log(f'  river: {carved} terrain cells carved, {len(river.bridges)} bridges, '
            f'{len(river.footbridges)} footbridges, '
            f'walls {int(river.bank_l.sum() + river.bank_r.sum()) * 5} m')
    sea = bool(city.get('sea') or city.get('lake'))
    sea_level = 0.3 if city.get('sea') else (float(np.percentile(near, 2)) + 0.5 if city.get('lake') else -50.0)
    if sea:
        near = np.maximum(near, sea_level - 2.0) if city.get('sea') else near
    near.astype('<f4').tofile(os.path.join(out, 'terrain_near.bin'))
    far.astype('<f4').tofile(os.path.join(out, 'terrain_far.bin'))
    save_json(os.path.join(out, 'terrain.json'), {
        'near': {'x0': nm['x0'], 'z0': nm['z0'], 'cell': nm['cell'], 'n': nm['n']},
        'far': {'x0': meta['far']['x0'], 'z0': meta['far']['z0'], 'cell': meta['far']['cell'], 'n': meta['far']['n']},
        'splat': {'span': splat_span, 'size': SPLAT_SIZE},
        'sea_level': sea_level,
        'origin': {'lat': lat0, 'lon': lon0},
    }, compact=False)

    def terrain_sample(x, z):
        return sample_grid(near, nm['x0'], nm['z0'], nm['cell'], np.asarray(x, float), np.asarray(z, float))

    # 3. track export
    step = int(OUT_SPACING / SAMPLE)
    pts = [[round(float(dense[i, 0]), 2), round(float(y[i]), 2), round(float(dense[i, 1]), 2)] for i in range(0, len(dense), step)]
    if cid == 'tirane':
        pts = place_tirana_finish(pts, city, proj)
    elif 'start_line' in city:
        pts, info = finish_line.place_line_at(pts, np.asarray(proj.to_xz(*city['start_line']['ll']), float))
        log(f'  start/finish {info}')
    elif 'sprint' in city:
        fin = city['sprint'].get('finish_ll')
        pts, sprint = finish_line.place_sprint(pts, np.asarray(proj.to_xz(*city['sprint']['ll']), float),
                                               None if fin is None else np.asarray(proj.to_xz(*fin), float))
        log(f'  sprint {sprint}')
    elif 'finish_before' in city:
        spec = city['finish_before']
        pts, info = finish_line.place_finish_before(pts, np.asarray(proj.to_xz(*spec['ll']), float), float(spec.get('metres', 100.0)))
        log(f'  start/finish {info}')
    save_json(os.path.join(out, 'track.json'), {
        'id': cid, 'name': city['name'], 'hw': hw, 'length': round(length, 1), 'pts': pts,
        'style': city['style'], 'sea_level': sea_level,
        **({'tunnel': portals} if 'tunnel' in city else {}),
        **{key: [proj.to_xz(*ll) for ll in city[key]] for key in ('stone_street', 'setts', 'turnaround') if key in city},
        # A mountable median down the middle of a joined road: entry and exit
        # on the first pass (the game finds the other pass alongside).
        **({'median': median_ends(ref, proj, city['median'])} if 'median' in city else {}),
        # Lanes per carriageway and one-way traffic (an out-and-back circuit
        # races each direction on its own carriageway).
        **({'lanes': city['lanes']} if 'lanes' in city else {}),
        **({'sprint': sprint} if 'sprint' in city else {}),
        # Where the two passes part with an island between (RaceTrack.splits).
        **({'splits': [[*(round(float(v), 2) for v in proj.to_xz(*ll)), r] for ll, r in city['splits']]} if 'splits' in city else {}),
        **({'one_way': True} if 'out_and_back' in city else {}),
    })
    log(f'  track.json {len(pts)} control points, elevation {y.min():.1f}..{y.max():.1f} m')

    # 4. buildings, splat, props
    # The splat and water mask come first: the seafront needs to know which
    # side of the road the sea is on before buildings and props are placed.
    build_splat(osm, ref, hw, os.path.join(out, 'splat.png'), span=splat_span)
    if sea:
        build_water_mask(cid, os.path.dirname(out))
    height_fn, seafront_props = None, None
    if city.get('seafront'):
        cfg = city['seafront']
        idx = seafront.stretch(ref, proj, cfg)
        mask, wnm = seafront.load_water(out)
        side = seafront.sea_side(ref, hw, idx, mask, wnm)
        surface = load_json(os.path.join(out, 'terrain.json'))['water']['surface']
        height_fn = seafront.frontage_height(cfg, idx, side, rnd)
        seafront_props = {'idx': idx, 'side': side, 'water': (mask, wnm), 'surface': surface,
                          'palms': seafront.palms(ref, hw, idx, side, mask, wnm, terrain_sample, surface, rnd)}
        log(f'  seafront: {len(idx) * SAMPLE:.0f} m of road, sea on the {"+" if side > 0 else "-"} normal side')
    quarter_houses, quarter_polys = {}, []
    if city.get('old_quarters'):
        quarter_polys = old_quarters.quarter_polygons(city['old_quarters'], osm, proj)
        quarter_houses = old_quarters.select(osm, quarter_polys, city.get('landmark_buildings', ()))
        # A landmark's keepout clears the quarter's houses as it does other buildings.
        zones = landmark_clearance_zones(city, proj)
        quarter_houses = {wid: q for wid, q in quarter_houses.items()
                          if not overlaps_landmark_bounds(osm.coords(osm.ways[wid]), zones)}
    build_buildings(osm, ref, hw, terrain_sample, city['style'], os.path.join(out, 'buildings.glb'), list(city.get('landmark_buildings', ())) + list(quarter_houses), landmark_clearance_zones(city, proj), height_fn, city.get('building_radius', BUILD_RADIUS), city.get('palette'),
                    sightline_rays(city, proj, ref, terrain_sample))
    if quarter_houses:
        baked = old_quarters.bake(osm, quarter_houses, quarter_polys, terrain_sample, river, ref, hw,
                                  city.get('quarter_style', 'berat'))
        save_json(os.path.join(out, 'houses.json'), baked)
        counts = {name: sum(1 for h in baked['houses'] if h['q'] == i) for i, name in enumerate(baked['quarters'])}
        log(f'  old quarters: {len(baked["houses"])} houses {counts}')
    if cid == 'tirane':
        bake_showcase_facades(Path(out))
    elif cid == "vlore":
        bake_vlore_facades(Path(out))
        coastal_macro.bake(Path(out))
    build_side_roads(osm, ref, hw, terrain_sample, os.path.join(out, 'roads.glb'), radius=city.get('osm_radius', 2600))
    # Quads are written with their own corners: share the identical ones.
    from glb_weld import weld  # noqa: E402
    weld(os.path.join(out, 'roads.glb'))
    build_props(osm, ref, hw, terrain_sample, city, proj, os.path.join(out, 'props.json'), None, seafront_props)
    # Roundabout islands, as baked into props (capped to the road), go to
    # the track too: the game runs the road up to each island's kerb.
    props_out = load_json(os.path.join(out, 'props.json'))
    if river is not None:
        # Nothing mapped stands in the river or on its gravel banks.
        kept = [t for t in props_out['trees'] if not river.water_at(t[0], t[2])]
        log(f'  river: {len(props_out["trees"]) - len(kept)} trees off the water and banks')
        props_out['trees'] = kept
        props_out['lamps'] = [l for l in props_out['lamps'] if not river.water_at(l[0], l[2])]
        save_json(os.path.join(out, 'props.json'), props_out)
    islands = [[a['x'], a['z'], a['radius']] for a in props_out.get('landmarks', []) if 'radius' in a]
    # Landmarks the race must show from the road: no corner board stands
    # within `open_view` metres of them (the game reads track.json 'views').
    views = []
    for lm in city.get('landmarks', []):
        if 'open_view' in lm:
            vx, vz = proj.to_xz(*lm['ll'])
            views.append([round(vx + lm.get('offset_x', 0), 1), round(vz + lm.get('offset_z', 0), 1), float(lm['open_view'])])
    if islands or views:
        track_out = load_json(os.path.join(out, 'track.json'))
        if islands:
            track_out['islands'] = islands
        if views:
            track_out['views'] = views
        save_json(os.path.join(out, 'track.json'), track_out)
    # Street furniture near the circuit (3.4): its own small Overpass fetch.
    street_props.process_city(cid)
    if cid == 'shkoder':
        rozafa.process_city()
    if cid == 'berat':
        berat_castle.process_city(cid, city, os.path.join(CACHE, 'osm', f'{cid}.json'), out)
    if cid == 'gjirokaster':
        gjirokaster_castle.process_city(cid, city, os.path.join(CACHE, 'osm', f'{cid}.json'), out)
    if cid == 'tetove':
        tetove_heritage.process_city(cid, city, os.path.join(CACHE, 'osm', f'{cid}.json'), out)
    if cid == "vlore":
        coastal_vegetation.bake(Path(out))
        vlore_terrain_detail.bake(Path(out))
    if 'boulevard' in city:
        vlore_boulevard.bake(out, city)
        vlore_infill.bake(out, city)
    debug_map(osm, ref, hw, city, proj, os.path.join(CACHE, f'{cid}_map.png'), span=map_span)
    debug_map(osm, ref, hw, city, proj, os.path.join(CACHE, f'{cid}_zoom.png'), span=1800, size=1800)
    log(f'  done -> {out}')


if __name__ == '__main__':
    ids = [a for a in sys.argv[1:] if not a.startswith('-')]
    for c in ids or ['tirane']:
        build(c, route_only='--route-only' in sys.argv)
