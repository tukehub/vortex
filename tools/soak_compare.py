"""Compare two runs of godot/tests/runtime_soak.tscn.

  python3 tools/soak_compare.py before.json after.json

Per scene: objects created per frame (mean / max), process time per frame
(median / p95 / p99), and after every return to the menu the live objects
and static memory, with the growth over the second round (a leak keeps
growing when the same cities come round again).
"""
import json
import sys


def load(path):
    return json.load(open(path))


def main():
    a, b = load(sys.argv[1]), load(sys.argv[2])
    out = ['| Scene | Objects created/frame (mean, max) | Process ms (median, p95, p99) |', '| --- | --- | --- |']
    for x, y in zip(a['scenes'], b['scenes']):
        cx, cy = x['created_per_frame'], y['created_per_frame']
        px, py = x['process_ms'], y['process_ms']
        out.append(f"| {x['kind']} {x['city']} | {cx['mean']:.2f}, {cx['max']} → {cy['mean']:.2f}, {cy['max']} | "
                   f"{px['median']:.2f}, {px['p95']:.2f}, {px['p99']:.2f} → {py['median']:.2f}, {py['p95']:.2f}, {py['p99']:.2f} |")
    out += ['', '| Back at the menu after | Live objects | Static MB |', '| --- | ---: | ---: |']
    for x, y in zip(a['menu'], b['menu']):
        out.append(f"| {x['after']} | {x['objects']} → {y['objects']} | {x['static_mb']:.1f} → {y['static_mb']:.1f} |")
    out += ['', f"Second-round growth (leak check): before {json.dumps(a.get('leak_check'))}, after {json.dumps(b.get('leak_check'))}"]
    print('\n'.join(out))


if __name__ == '__main__':
    main()
