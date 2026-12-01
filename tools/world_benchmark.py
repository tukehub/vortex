"""Run tests/world_benchmark for every city and quality preset, one fresh
Godot process each (so load time and memory are clean), and tabulate.

  python3 tools/world_benchmark.py --label baseline
  python3 tools/world_benchmark.py --cities vlore,tirane --presets medium --road-chunk 150 --label chunk150
  python3 tools/world_benchmark.py --compare docs/benchmarks/baseline.json docs/benchmarks/after.json

Each run writes <out-dir>/<label>/<city>_<preset>.json; the label's
summary.json and summary.md gather them. Without a display it runs under
xvfb-run. The report's "hardware" names the GPU: llvmpipe/lavapipe is a
software rasteriser on the CPU, so its frame and GPU times show relative
change on this machine only, never phone frame rates. Draw calls, primitives,
objects and memory are the renderer's own counts and carry over.
"""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1]
CITIES = ['tirane', 'vlore', 'shkoder', 'korce', 'berat', 'gjirokaster', 'tetove', 'prishtine']
PRESETS = ['low', 'medium', 'high']


def run_one(args, city, preset, out_file):
    env = dict(os.environ, CITY=city, PRESET=preset, OUT=str(out_file), POSITIONS=str(args.positions),
               WARM=str(args.warm), MEASURE=str(args.measure))
    if args.road_chunk is not None:
        env['ROAD_CHUNK'] = str(args.road_chunk)
    if args.far_tile is not None:
        env['FAR_TILE'] = str(args.far_tile)
    if args.hlod is not None:
        env['HLOD'] = str(args.hlod)
    if args.disable:
        env['DISABLE'] = args.disable
    if args.attribute:
        env['ATTRIBUTE'] = '1'
    if args.occlusion:
        env['OCCLUSION'] = '1'
    if args.env:
        env['ENV'] = args.env
    cmd = [args.godot, '--path', str(ROOT / 'godot'), '--rendering-method', args.renderer,
           '--resolution', args.resolution, 'res://tests/world_benchmark.tscn']
    if not os.environ.get('DISPLAY') and shutil.which('xvfb-run'):
        cmd = ['xvfb-run', '-a', '-s', '-screen 0 1920x1080x24'] + cmd
    t0 = time.time()
    run = subprocess.run(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=args.timeout)
    errors = [ln for ln in run.stdout.splitlines() if 'SCRIPT ERROR' in ln]
    if errors or not out_file.exists():
        print(run.stdout[-3000:])
        raise SystemExit(f'{city} {preset}: benchmark failed')
    line = next((ln for ln in run.stdout.splitlines() if ln.startswith('WORLD BENCHMARK:')), '')
    print(f'  {line}  ({time.time() - t0:.0f} s)', flush=True)


def run_gameplay(args, city, preset, out_file):
    """The race itself on autopilot (--benchmark): process, physics and
    per-section script time, frame spikes, render counters."""
    cmd = [args.godot, '--path', str(ROOT / 'godot'), '--rendering-method', args.renderer,
           '--resolution', args.resolution, '--', '--scene=race', '--auto', f'--quality={preset}',
           f'--city={city}', f'--benchmark={args.gameplay}']
    if not os.environ.get('DISPLAY') and shutil.which('xvfb-run'):
        cmd = ['xvfb-run', '-a', '-s', '-screen 0 1920x1080x24'] + cmd
    env = dict(os.environ)
    if args.road_chunk is not None:
        env['ROAD_CHUNK'] = str(args.road_chunk)
    t0 = time.time()
    run = subprocess.run(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=args.timeout)
    line = next((ln for ln in run.stdout.splitlines() if ln.startswith('PROFILE: ')), None)
    if line is None:
        print(run.stdout[-3000:])
        raise SystemExit(f'{city} {preset}: gameplay benchmark printed no PROFILE')
    report = json.loads(line[len('PROFILE: '):])
    out_file.write_text(json.dumps(report, indent=1))
    print(f'  gameplay {city} {preset}: process median {report["process"]["median_ms"]:.2f} ms, '
          f'frame p95 {report["frame"]["p95_ms"]:.1f} ms ({time.time() - t0:.0f} s)', flush=True)
    return report


def summarise_gameplay(report, city, preset):
    return {'city': city, 'preset': preset, 'process_ms': round(report['process']['median_ms'], 2),
            'process_p95_ms': round(report['process']['p95_ms'], 2), 'physics_ms': round(report['physics']['median_ms'], 2),
            'frame_p95_ms': round(report['frame']['p95_ms'], 1), 'spikes_over_2x': report['spikes']['over_2x_median'],
            'draw_calls': report['render']['draw_calls'].get('mean', 0), 'sections_ms': report.get('process_sections_ms', {}),
            'load_ms': report.get('load_ms', {}).get('wall', 0), 'gpu': report['hardware']['gpu']}


def summarise(report):
    s = report['summary']
    inv = report['inventory']
    parts = report['load']['parts_ms']
    return {
        'city': report['config']['city'], 'preset': report['config']['preset'],
        'road_chunk_m': report['config']['road_chunk_m'], 'far_tile_cells': report['config'].get('far_tile_cells', 0), 'hlod_group': report['config'].get('hlod_group', 0),
        'draw_calls': s['draw_calls']['mean'], 'draw_calls_p95': s['draw_calls']['p95'],
        'primitives_k': round(s['primitives']['mean'] / 1000.0, 1), 'primitives_p95_k': round(s['primitives']['p95'] / 1000.0, 1),
        'shadow_draw_calls': s['shadow_draw_calls']['mean'], 'shadow_primitives_k': round(s['shadow_primitives']['mean'] / 1000.0, 1),
        'objects': s['objects']['mean'],
        'cpu_render_ms': s['cpu_render_ms']['median'], 'gpu_render_ms': s['gpu_render_ms']['median'],
        'frame_ms_median': report['frame_ms']['median'], 'frame_ms_p95': report['frame_ms']['p95'],
        'frame_ms_max': report['frame_ms']['max'],
        'load_ms': report['load']['scene_ms'], 'load_terrain_ms': parts.get('terrain', 0), 'load_road_ms': parts.get('road', 0),
        'load_buildings_ms': parts.get('buildings', 0), 'load_props_ms': parts.get('props_landmarks', 0),
        'first_frame_max_ms': report['load']['first_frame_ms'].get('max', 0),
        'static_mb': report['memory']['warm']['static_mb'], 'video_mb': report['memory']['warm']['video_mb'],
        'texture_mb': report['memory']['warm']['texture_mb'], 'buffer_mb': report['memory']['warm']['buffer_mb'],
        'scene_instances': inv['total']['instances'], 'scene_triangles_k': round(inv['total']['triangles'] / 1000.0, 1),
        'shadow_casters': inv['total']['shadow_casters'], 'unbounded': inv['total']['unbounded'],
        'road_instances': inv.get('road', {}).get('instances', 0), 'terrain_instances': inv.get('terrain', {}).get('instances', 0),
        'gpu': report['hardware']['gpu'], 'software_gpu': report['hardware']['software_gpu'],
    }


COLUMNS = [('city', 'City'), ('preset', 'Preset'), ('draw_calls', 'Draw calls'), ('primitives_k', 'Primitives (k)'),
           ('primitives_p95_k', 'Prim. p95 (k)'), ('shadow_draw_calls', 'Shadow DC'), ('shadow_primitives_k', 'Shadow prim. (k)'),
           ('cpu_render_ms', 'CPU render ms'), ('gpu_render_ms', 'GPU ms*'), ('frame_ms_p95', 'Frame p95 ms*'),
           ('load_ms', 'Load ms'), ('static_mb', 'RAM MB'), ('video_mb', 'VRAM MB'), ('scene_triangles_k', 'Scene tris (k)')]


def markdown(rows, title):
    out = [f'### {title}', '', '| ' + ' | '.join(c[1] for c in COLUMNS) + ' |', '|' + ' --- |' * len(COLUMNS)]
    for r in rows:
        cells = []
        for key, _ in COLUMNS:
            v = r[key]
            cells.append(f'{v:.1f}' if isinstance(v, float) else str(v))
        out.append('| ' + ' | '.join(cells) + ' |')
    if rows:
        out.append('')
        out.append(f'\\* {rows[0]["gpu"]}' + (' (software rasteriser: relative only)' if rows[0]['software_gpu'] else ''))
    return '\n'.join(out) + '\n'


def compare(a_path, b_path):
    a = {(r['city'], r['preset']): r for r in json.loads(Path(a_path).read_text())['rows']}
    b = {(r['city'], r['preset']): r for r in json.loads(Path(b_path).read_text())['rows']}
    keys = ['draw_calls', 'primitives_k', 'shadow_draw_calls', 'cpu_render_ms', 'gpu_render_ms', 'frame_ms_p95', 'load_ms', 'static_mb', 'video_mb']
    lines = ['| City | Preset | ' + ' | '.join(keys) + ' |', '|' + ' --- |' * (len(keys) + 2)]
    for key in sorted(set(a) & set(b)):
        cells = []
        for k in keys:
            x, y = float(a[key][k]), float(b[key][k])
            pct = (y - x) / x * 100.0 if x else 0.0
            cells.append(f'{x:.1f} → {y:.1f} ({pct:+.0f}%)')
        lines.append(f'| {key[0]} | {key[1]} | ' + ' | '.join(cells) + ' |')
    print('\n'.join(lines))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--godot', default=os.environ.get('GODOT', 'godot'))
    ap.add_argument('--cities', default=','.join(CITIES))
    ap.add_argument('--presets', default=','.join(PRESETS))
    ap.add_argument('--positions', type=int, default=16)
    ap.add_argument('--warm', type=int, default=3)
    ap.add_argument('--measure', type=int, default=4)
    ap.add_argument('--resolution', default='640x360')
    ap.add_argument('--renderer', default='mobile')
    ap.add_argument('--road-chunk', type=float, default=None)
    ap.add_argument('--far-tile', type=int, default=None)
    ap.add_argument('--hlod', type=int, default=None)
    ap.add_argument('--disable', default='')
    ap.add_argument('--env', default='')
    ap.add_argument('--attribute', action='store_true')
    ap.add_argument('--occlusion', action='store_true')
    ap.add_argument('--gameplay', type=int, default=0, help='seconds of autopilot racing per city (RaceBenchmark) instead of the world flythrough')
    ap.add_argument('--label', default='run')
    ap.add_argument('--out-dir', default=str(ROOT / 'docs' / 'benchmarks'))
    ap.add_argument('--timeout', type=int, default=1800)
    ap.add_argument('--compare', nargs=2, metavar=('A', 'B'))
    args = ap.parse_args()
    if args.compare:
        compare(*args.compare)
        return
    out = Path(args.out_dir) / args.label
    out.mkdir(parents=True, exist_ok=True)
    if args.gameplay:
        rows = []
        for city in args.cities.split(','):
            for preset in args.presets.split(','):
                report = run_gameplay(args, city, preset, out / f'gameplay_{city}_{preset}.json')
                rows.append(summarise_gameplay(report, city, preset))
                (out / 'gameplay_summary.json').write_text(json.dumps({'label': args.label, 'rows': rows}, indent=1))
        return
    rows = []
    for city in args.cities.split(','):
        for preset in args.presets.split(','):
            path = out / f'{city}_{preset}.json'
            print(f'[{args.label}] {city} {preset}', flush=True)
            run_one(args, city, preset, path)
            rows.append(summarise(json.loads(path.read_text())))
            (out / 'summary.json').write_text(json.dumps({'label': args.label, 'rows': rows}, indent=1))
    (out / 'summary.md').write_text(markdown(rows, args.label))
    print(markdown(rows, args.label))


if __name__ == '__main__':
    sys.exit(main())
