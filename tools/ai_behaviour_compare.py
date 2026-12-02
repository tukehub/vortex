"""Compare two runs of godot/tests/ai_behaviour.tscn (bot-only races).

  python3 tools/ai_behaviour_compare.py before.json after.json

For each metric and difficulty: the mean before and after, the paired mean
difference (same city, difficulty and seed) and its 95 % interval. An AI
change that keeps the bots as good leaves every interval spanning zero, or
differences small against the race-to-race spread.
"""
import json
import math
import sys

METRICS = ['winner_s', 'mean_s', 'spread_s', 'overtakes', 'pickups', 'hits', 'wrecks', 'walls', 'bumps', 'booms']


def load(path):
    return {(r['city'], r['diff'], r['seed']): r for r in json.load(open(path))['rows']}


def main():
    a, b = load(sys.argv[1]), load(sys.argv[2])
    keys = sorted(set(a) & set(b))
    lines = ['| Difficulty | Metric | Before (mean) | After (mean) | Paired diff | 95% CI | Races |',
             '| --- | --- | ---: | ---: | ---: | --- | ---: |']
    for diff in sorted({k[1] for k in keys}):
        ks = [k for k in keys if k[1] == diff]
        for m in METRICS:
            xs = [float(a[k][m]) for k in ks]
            ys = [float(b[k][m]) for k in ks]
            ds = [y - x for x, y in zip(xs, ys)]
            n = len(ds)
            mean_d = sum(ds) / n
            sd = math.sqrt(sum((d - mean_d) ** 2 for d in ds) / (n - 1)) if n > 1 else 0.0
            half = 1.96 * sd / math.sqrt(n) if n > 1 else 0.0
            lines.append(f'| {["easy", "normal", "hard"][diff]} | {m} | {sum(xs) / n:.2f} | {sum(ys) / n:.2f} | '
                         f'{mean_d:+.2f} | [{mean_d - half:+.2f}, {mean_d + half:+.2f}] | {n} |')
    print('\n'.join(lines))


if __name__ == '__main__':
    main()
