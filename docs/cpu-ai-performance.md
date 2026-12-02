# Simulation, AI and pose CPU cost

Desktop measurements only (Intel Xeon 2.1 GHz container, Godot 4.4.1,
headless). Phones run the same GDScript several times slower; the ratios
carry over, the microseconds do not. No Android device was measured.

## How it is measured

- `tests/sim_benchmark.tscn`: every city both ways plus an arena round,
  3600 ticks at 60 Hz, a seeded bot field and a player on scripted packed
  inputs (the lockstep path, brake assist on). Per run: µs per step (mean,
  median, p95, max), µs per phase (`Race.profile`), the AI's per-tick cost
  distribution (planning ticks show as its p95), and `digest`, a chain of
  `state_hash()` over every tick. `--no-hash` times without hashing.
- `tests/ai_behaviour.tscn` + `tools/ai_behaviour_compare.py`: 144 bot-only
  races (8 cities x 3 difficulties x 6 seeds); finish times, spread,
  overtakes, pickups, hits, wrecks, walls, contacts; paired comparison with
  95 % intervals.

Determinism rule: an optimisation that claims to keep the simulation must
keep all 17 digests. Every change below does.

## Results (`docs/benchmarks/cpu/sim_compare.md`)

Summed step means over all races: **7288 → 5688 µs (−22 %)**; Vlorë −27 to
−30 %; step p95 −27 %; arena −13 %. AI −30 % mean, its planning-tick p95
~295 → ~170 µs.

## What changed

| Where | Change | Exact? |
| --- | --- | --- |
| `track.gd` | `locate()` reuses the last arc position (one float compare when new) | yes |
| `track.gd` | `Sample`: point, tangent, normal, curvature in one lookup (physics) | yes |
| `track.gd` | `curv_bound(s, reach)`: sparse-table maxima of \|K\|, built at load | — |
| `race.gd` AI | 240 m speed scan and brake-assist scan skip or stop once no bend left can lower the result (bound with rounding margin) | yes |
| `race.gd` AI | nitro "straight ahead" answered from the bound when it can | yes |
| `race.gd` | pickups: per-car state hoisted out of the pickup loop, inline lap wrap, world position looked up once per car | yes |
| `race.gd` | collisions: broad-phase reject before `geo()`, `joined()` cached per car and s | yes |
| `race.gd` / `arena.gd` | standings kept when still strictly sorted (then the sort is unique); else sorted as before | yes |
| `race.gd` | rubber band: the leading pair found once per tick, no filtered copy per bot | yes |
| `arena.gd` | car positions read once in pickups and AI | yes |
| `pickup_director.gd` | straight check from the bound | yes |
| `race_scene.gd` | one pose sample per car per frame shared by camera, car visuals and mirror; reflections and rain reuse the player car's track point | render only |
| `car_visual.gd` | ground point reused instead of a second `pos()` | render only |

## Staggered AI planning: measured, left off

All bots re-plan on the same tick every 0.1 s. Spreading them by car id
(`Race.PLAN_PHASES = 6`) halves the AI's per-tick p95. Over 144 races it
changed no behaviour metric significantly (`ai_behaviour_compare.md`: every
95 % interval spans zero), but it does change race outcomes tick for tick,
and `tests/rubber_band` (two seeds, hard difficulty, margins of 0.2 %) then
fails. Difficulty tuning was to be preserved, so it ships off
(`PLAN_PHASES = 1`); turning it on needs that test re-based on more seeds.
