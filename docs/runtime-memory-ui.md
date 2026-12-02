# Runtime memory, allocation and UI processing

Desktop, headless Godot 4.4.1 (same allocations and nodes as a rendered run,
no GPU). Phones were not measured; leaks and allocation counts carry over,
milliseconds do not.

## How it is measured

`tests/runtime_soak.tscn` drives the real menu and loading transitions:
every city's race and a points round, twice, 10 s of autopilot racing each.

- Objects created per frame: Godot gives every new Object (node, resource,
  tween, RefCounted) a validator one higher than the last; the difference
  between two probes a frame apart is how many were created.
- After each return to the menu: live objects, nodes, resources, orphan
  nodes, static memory, and the size of the static caches that outlive a
  race. A leak is growth that continues when the same cities come round
  again (the second round).
- `tools/soak_compare.py before.json after.json` tabulates two runs.
- `--verbose` at exit lists objects nobody freed (cycles): only Sfx's three
  looping streams, the same after one race or three.

## The leak

`CarVisual._wheel_cache` and `_lamp_bounds` were keyed by mesh instance id.
Car models are loaded again for every race, so every race added new
entries: a stripped wheel mesh plus copies of its vertex arrays, about 12
objects and 1.4-2.1 MB per race, for as long as the game ran. Present since
before this work (commit ccc1844 shows it). Both caches are now keyed by the
mesh's resource path (stale id-keyed entries dropped), so the wheels are
stripped once per session instead of once per race.

Second round of the soak (all 8 cities and the arena again):

| | Before | After |
| --- | ---: | ---: |
| Live objects | +122 | +2 |
| Static memory | +20.5 MB | +0.5 MB |
| Static memory after 18 scenes | 187.8 MB | 149.7 MB |

Full table: `docs/benchmarks/runtime/soak_compare.md`.

Also bounded: the announcer's log of lines said (64 kept; it grew forever).

## Allocation per frame

Objects created per racing frame: mean ~1.1 → ~1.0, worst frame 31 → 3-19.

| Where | Was | Now |
| --- | --- | --- |
| `render_pose.gd`, `race_scene.gd` | a new pose dictionary per car per step and per frame | each car's dictionaries written in place (`capture_into`, `sample_into`) |
| `arena_scene.gd` | the same, for the square | the same fix; no weapon units built when nothing flies |
| `fx_visual.gd` | units, groups and the wanted set rebuilt every frame, also with nothing in flight; decorations and lights re-applied recursively for every unit every frame | nothing done when nothing flies; a unit's budget applied only when it changes; child lookups by precompiled NodePath |
| `driving_particles.gd` | a candidate list, a sorting closure and an "id:side" string per emitter every frame | one list, a method comparator, keys built once |
| `hud.gd` standings | three rows freed and rebuilt (labels, colour dots) at every overtake | three rows built once; re-labelled, taken out of the list or put back |

## HUD and background processing

| Where | Change |
| --- | --- |
| `hud.gd` | place, lap, clock, speed and gap texts rebuilt only when what they show changes; layout only when the hand setting or width changes; corner hint after 4 m, 0.25 s or a lap change; item hint 20 times a second and at once when the items change; health bar redrawn only on a health or shield change |
| `combat_hud.gd` | state timers and health text only on a change of tenths/percent; the critical frame redrawn only while it shows. Threat warnings stay per frame |
| `arena_hud.gd` | score, combo, place, clock (whole seconds), health and the six rows only on change |
| `race_views.gd` | the rear camera placed only on frames the mirror renders (one in `mirror_interval`); mirror meshes may use coarser LODs (`mesh_lod_threshold` 4) — weapons and cars stay in the mirror |
| `sfx.gd`, `race_scene.gd` | landmark reverb looked up 5 times a second; the mix stops touching the audio buses once settled |

Weather was already change-driven (material uniforms pushed only while it
moves, lamps every 0.15 s) and is unchanged.
