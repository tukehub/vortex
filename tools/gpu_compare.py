"""Before/after GPU comparison: fixed-camera screenshots and GPU frame times
from godot/tests/render_compare.tscn (--profile-frame), per city, weather,
preset and view.

  python3 tools/gpu_compare.py run --label before [--project DIR]
  python3 tools/gpu_compare.py run --label after
  python3 tools/gpu_compare.py compare docs/benchmarks/gpu/before docs/benchmarks/gpu/after

`run` writes <out>/<label>/<env>_<preset>_<view>__<city>.png and results.json
(one row per shot: gpu_ms_median, gpu_ms_min, render_cpu_ms, objects ...).
`compare` writes compare.md and, for each shot, a side-by-side strip with a
x8 difference image (diff/<name>.png), and prints the table. Image change is
the mean absolute difference (0-255) and PSNR over the whole frame.

GPU times are the renderer's own timestamps around the viewport (probe
renders included). On llvmpipe/lavapipe they are CPU rasterisation time:
compare runs on the same machine, sequentially, with nothing else running;
they never stand for a phone's GPU.
"""
import argparse
import json
import math
import os
from pathlib import Path
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
SCENARIOS = {
    'tirane': ['chase', 'road_far', 'street_side', 'car'],
    'vlore': ['chase', 'road_far', 'bay', 'car'],
}
ENVS = ['day', 'night', 'rain']
PRESETS = ['low', 'medium', 'high']


def run(args):
    out = Path(args.out_dir) / args.label
    out.mkdir(parents=True, exist_ok=True)
    project = Path(args.project or ROOT / 'godot')
    rows = []
    for city in args.cities.split(','):
        views = args.views.split(',') if args.views else SCENARIOS[city]
        for env in args.envs.split(','):
            shots = out / f'_{city}_{env}'
            shots.mkdir(exist_ok=True)
            cmd = [args.godot, '--path', str(project), '--rendering-method', args.renderer,
                   '--resolution', args.resolution, 'res://tests/render_compare.tscn', '--',
                   f'--env={env}', f'--city={city}', f'--views={",".join(views)}',
                   f'--qualities={args.presets}', '--profile-frame', '--probe-cost'] + args.extra.split()
            if not os.environ.get('DISPLAY') and shutil.which('xvfb-run'):
                # The project runs fullscreen: the X screen sets the window, the
                # 1280x720 viewport stretches into it.
                cmd = ['xvfb-run', '-a', '-s', '-screen 0 1280x720x24'] + cmd
            env_vars = dict(os.environ, SHOTS=str(shots))
            proc = subprocess.run(cmd, env=env_vars, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                  text=True, timeout=args.timeout)
            found = 0
            for line in proc.stdout.splitlines():
                if line.startswith('FRAME_PROFILE '):
                    row = json.loads(line[len('FRAME_PROFILE '):])
                    rows.append(row)
                    found += 1
                    print(f"  {city} {env} {row['tier']:6s} {row['view']:12s} gpu median {row['gpu_ms_median']:8.1f} ms  "
                          f"objects {row['objects']}  probe update +{row.get('probe_update_extra_ms', 0):.0f} ms", flush=True)
            if found == 0 or 'SCRIPT ERROR' in proc.stdout or 'SHADER ERROR' in proc.stdout:
                print(proc.stdout[-4000:])
                raise SystemExit(f'{city} {env}: render_compare failed')
            for png in shots.glob('*.png'):
                png.replace(out / f'{png.stem}__{city}.png')
            shots.rmdir()
            (out / 'results.json').write_text(json.dumps({'label': args.label, 'rows': rows}, indent=1))


def _key(row):
    return f"{row['env']}_{row['tier']}_{row['view']}__{row['city']}"


def compare(a_dir, b_dir):
    import numpy as np
    from PIL import Image
    a_dir, b_dir = Path(a_dir), Path(b_dir)
    a = {_key(r): r for r in json.loads((a_dir / 'results.json').read_text())['rows']}
    b = {_key(r): r for r in json.loads((b_dir / 'results.json').read_text())['rows']}
    diff_dir = b_dir / 'diff'
    diff_dir.mkdir(exist_ok=True)
    lines = ['| Shot | GPU ms before | GPU ms after | Change | Mean abs diff | PSNR dB |', '| --- | ---: | ---: | ---: | ---: | ---: |']
    totals = {}
    for key in sorted(set(a) & set(b)):
        x, y = float(a[key]['gpu_ms_median']), float(b[key]['gpu_ms_median'])
        pct = (y - x) / x * 100.0 if x else 0.0
        mad, psnr = float('nan'), float('nan')
        pa, pb = a_dir / f'{key}.png', b_dir / f'{key}.png'
        if pa.exists() and pb.exists():
            ia = np.asarray(Image.open(pa).convert('RGB')).astype(np.float32)
            ib = np.asarray(Image.open(pb).convert('RGB')).astype(np.float32)
            d = np.abs(ia - ib)
            mad = float(d.mean())
            mse = float((d ** 2).mean())
            psnr = 99.0 if mse == 0 else 10 * math.log10(255.0 ** 2 / mse)
            amp = np.clip(d * 8.0, 0, 255).astype(np.uint8)
            Image.fromarray(np.concatenate([ia.astype(np.uint8), ib.astype(np.uint8), amp], axis=1)).save(diff_dir / f'{key}.png')
        lines.append(f'| {key} | {x:.1f} | {y:.1f} | {pct:+.1f}% | {mad:.2f} | {psnr:.1f} |')
        group = (a[key]['tier'], a[key]['env'])
        t = totals.setdefault(group, [0.0, 0.0])
        t[0] += x
        t[1] += y
    lines += ['', '| Preset | Weather | Sum GPU ms before | after | Change |', '| --- | --- | ---: | ---: | ---: |']
    for (tier, env), (x, y) in sorted(totals.items()):
        lines.append(f'| {tier} | {env} | {x:.0f} | {y:.0f} | {(y - x) / x * 100.0 if x else 0:+.1f}% |')
    hw = next(iter(b.values()))['hardware']
    lines += ['', f"GPU: {hw['gpu']} ({'software rasteriser: relative only' if hw['software_gpu'] else 'hardware'}), {hw['renderer']}"]
    text = '\n'.join(lines) + '\n'
    (b_dir / 'compare.md').write_text(text)
    print(text)


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest='cmd', required=True)
    r = sub.add_parser('run')
    r.add_argument('--label', required=True)
    r.add_argument('--project', default=None, help='Godot project dir (e.g. a worktree of the "before" commit)')
    r.add_argument('--godot', default=os.environ.get('GODOT', 'godot'))
    r.add_argument('--cities', default=','.join(SCENARIOS))
    r.add_argument('--views', default='')
    r.add_argument('--envs', default=','.join(ENVS))
    r.add_argument('--presets', default=','.join(PRESETS))
    r.add_argument('--resolution', default='1280x720')
    r.add_argument('--renderer', default='mobile')
    r.add_argument('--out-dir', default=str(ROOT / 'docs' / 'benchmarks' / 'gpu'))
    r.add_argument('--timeout', type=int, default=3600)
    r.add_argument('--extra', default='', help='more render_compare arguments, e.g. --sea-first')
    c = sub.add_parser('compare')
    c.add_argument('a')
    c.add_argument('b')
    args = ap.parse_args()
    if args.cmd == 'run':
        run(args)
    else:
        compare(args.a, args.b)


if __name__ == '__main__':
    sys.exit(main())
