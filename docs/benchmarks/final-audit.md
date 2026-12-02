# Vortex final QA and performance audit

The original source revision is [`ccc1844`](https://github.com/tukehub/vortex/commit/ccc1844). It has the benchmark harness and precedes the world chunking, shader LOD, and simulation optimizations. The audited code is [`b1f60ad`](https://github.com/tukehub/vortex/commit/b1f60ad3b2fd57b1053f8715c3d536937a4f931c), which includes the Race/Arena refactor and the fixes found in this audit. [Measurement data](final-audit-data.json)

The lab ran Godot 4.4.1 on Linux with two CPU cores of quota. The renderer was Mobile Vulkan on Mesa lavapipe, identified by Godot as llvmpipe. ADB listed no physical Android devices. Hardware GPU times, sustained device FPS, temperatures and throttling are unavailable.

## Coverage and regressions

| Area | Coverage |
| --- | --- |
| Cities and presets | Built and inspected scene inventories in all eight race cities and both points arenas at Low, Medium and High, on both revisions. |
| Vehicles | Exercised GT, Sprint, Kombi and Gepard in seeded simulations and ran the vehicle-model, rig and visual regressions. The rig test now checks that processed wheels share geometry during use and release it on teardown. |
| Modes | Covered free races, reverse routes, the Vlorë sprint, Cup and tutorial, LAN play, and two- and three-minute points rounds. |
| Weather | Passed all 48 sky and wetness checks for night, dusk, sunset, day, golden hour, daytime rain, night rain and snow in Tirana and Vlorë at all three presets. |
| Physics and combat | All 28 state-and-event replay digests matched across 33,600 fixed ticks. The replay included forward and reverse city races, weather configurations, all four vehicle models and Arena timer completion. |
| Multiplayer | Lockstep replay, network-session and two-peer LAN flow tests passed. |
| Saved data | Progress, settings and vehicle tests covered existing data, migration and damaged-save recovery. |

The final regression results are listed below. The renderer-specific CI checks run headlessly, including the Mobile and Forward+ capability and profile checks.

| Automated suite | Result |
| --- | --- |
| Godot 4.4.1 | 63 passed, including 50 scenes, 12 renderer and profile checks, and the texture budget |
| City pipeline | 78 passed |
| Android export helpers | 3 passed |
| Legacy simulation smoke tests | 33 races finished and 3 points rounds passed |
| Signed APK verification | The audited package passed. The pre-fix package was rejected for the missing sunset sky. |

<details>
<summary>All 63 passing native checks</summary>

`readiness`, `city_worlds`, `flow_test`, `wall_contact`, `driving_dynamics`, `road_geometry`, `lana_river`, `simulation_timing`, `reverse_race`, `car_visual_regression`, `tirana_turns`, `adaptive_pickups`, `two_thumb_controls`, `combat_recovery`, `combat_ui`, `visual_performance`, `route_readability`, `string_table`, `progress`, `music`, `camera_dynamics`, `handling`, `rubber_band`, `combat_counterplay`, `ui_motion`, `arena_sim`, `arena_flow`, `cup`, `shop`, `tutorial`, `audio_mix`, `announcer`, `player_name`, `lockstep_replay`, `net_session`, `online_flow`, `wheel_steering`, `street_props`, `tree_lod`, `coastal_cover`, `road_marks`, `car_detail`, `vlore_kuzum_baba`, `vlore_terrain_detail`, `sea_rocks`, `vehicle_rigs`, `car_models`, `vlore_one_road`, `vlore_roundabout`, `world_chunks`, `texture budget`, `car_paint_lights (Mobile)`, `speed_feedback (Mobile)`, `reflections (Mobile)`, `render_quality (Mobile)`, `renderer_truth (Mobile)`, `profile launch (Mobile)`, `car_paint_lights (Forward+)`, `speed_feedback (Forward+)`, `reflections (Forward+)`, `render_quality (Forward+)`, `renderer_truth (Forward+)`, `profile launch (Forward+)`

</details>

### Fixed defects

- The original and pre-fix signed APKs omitted the sunset panorama used by Vlorë. The audited APK contains the panorama's Android ASTC texture and its import. APK verification rejects the previous package for the missing import and accepts the audited package.
- The legacy wheel cache kept stripped meshes and caliper arrays after their source meshes were freed. The original and pre-fix builds retained 52 additional objects over 13 repeated reloads and added about 9 MiB of Godot static memory. The processed mesh now lives with its source. After the fix, all 14 repetitions returned to 35 nodes, zero orphan nodes, 1,924 objects and 90.3 MiB of Godot static memory. Fourteen Tirana Race reloads also returned to 35 nodes and zero orphan nodes. After the first cached restart, Race settled at 2,052 objects and 109.0 MiB through the final repetition.

## Matched software-renderer sample

The timed sample uses Tirana, Low, daytime, eight fixed viewpoints and 104 measured frames per revision. The 320×180 window used the separate render thread, audio disabled, adaptive quality off and a fixed seed. The original and audited revisions ran sequentially after the full render matrix finished, with the shader caches populated and generated road and terrain caches cleared before each run. These figures apply to this software-renderer workload.

| Metric | Original | Audited |
| --- | ---: | ---: |
| Average FPS | 20.95 | 27.59 |
| 1% low FPS | 12.86 | 16.76 |
| Frame p95 | 68.18 ms | 50.71 ms |
| Mean CPU viewport render time | 1.17 ms | 1.05 ms |
| Mean Vulkan viewport render time on the CPU rasterizer | 43.16 ms | 31.57 ms |
| Peak process RSS | 1,910.8 MiB | 1,899.2 MiB |
| Warm Godot static RAM | 110.3 MiB | 114.6 MiB |
| Renderer video-memory estimate | 162.0 MiB | 163.1 MiB |
| Mean visible draw calls | 191.75 | 179.13 |
| Mean visible rendered primitives | 305,763.63 | 112,594.38 |
| Mean total draws, including shadows | 198.25 | 185.63 |
| Mean total rendered primitives | 309,781.38 | 116,612.13 |
| LOD0 triangles in scene inventory | 1,394,261 | 1,458,109 |
| Synchronous scene build | 2,192.6 ms | 2,982.6 ms |

Average FPS divides the frame count by elapsed sample time. The 1% low divides one second by the mean of the slowest two frame times. The video-memory figure is Godot's allocation estimate for the software renderer, which uses system RAM. The fly-through pauses simulation and records viewport rendering with fixed cameras. Static inventory counts include geometry the renderer culls or swaps for a lower LOD.

### Visual review

Both revisions rendered 37 matched cases. These cover 24 city and preset combinations in daytime, six arena and preset combinations, and seven other weather conditions at Tirana Medium. Each case sampled four frames and supplies draw, primitive, memory and timing figures in the measurement data. The 104-frame sample above supplies the 1% lows.

Visible primitives fell in all 31 race and weather cases. Mean visible draws fell in 24 cases, held steady in six, and rose in seven. The six arenas held steady on both counters. Short timing samples were mixed. Treat them as spot checks around the sampled views.

I reviewed 17 matching screenshots across all eight daytime cities, both arenas and seven additional weather conditions. The Gjirokastër pair was recaptured with a fixed camera after the first pair caught different viewpoints. Road continuity, markings, major silhouettes, arena surfaces and weather presentation were consistent at the sampled views. Small shading differences were visible in the distance.

### Loading and bottlenecks

- The separate 30-case headless census records synchronous scene build durations, stage breakdowns, cache hits, resident scene inventories and Godot static memory. Each run visits Low first, so the optimized Medium and High builds can reuse road and terrain cache files. These one-pass timings are sensitive to run order and host load.
- Cold loading remains slower in the measured Tirana cases. The paired rendered build rose from 2.19 s to 2.98 s. The terrain stage rose from 0.70 s to 1.37 s, and the road stage from 0.15 s to 0.48 s. In the separate headless reload run, the median of 13 subsequent loads went from 0.91 s to 0.45 s with the new disk caches. Vlorë has the largest scene in the headless census.
- Seven race cases submitted more draw calls despite fewer visible primitives. The largest increase was at Vlorë High, with 13.5 additional visible draws and about 238,500 fewer visible primitives per sampled frame.
- Cold software Vulkan draws took much longer than subsequent frames. An earlier Tirana Low baseline process spent 150.5 seconds in its first sweep. The shader-cache-warmed baseline repeat took 6.0 seconds in the same sweep. Short software samples involving cold shader and scene resources are sensitive to this startup cost.
- The audited APK contains 128.8 MB of imported resources and 76.0 MB of native libraries. These are its largest measured package components.

## Package and code size

| Metric | Original | Audited |
| --- | ---: | ---: |
| Signed arm64 APK, same version code and export procedure | 226,310,737 bytes | 228,096,131 bytes |
| Tracked physical source lines | 70,076 | 71,903 |

APK size increased by 1,785,394 bytes. The restored sunset import and texture account for 1,723,391 compressed bytes. Both APKs passed signature, activity, orientation and Vulkan manifest checks. The source count covers tracked GDScript, shader code, Python, JavaScript, Java, Gradle and HTML, including tests, comments and blank lines. It excludes scene data, assets and benchmark records.
