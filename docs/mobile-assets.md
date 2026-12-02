# Mobile asset audit

APK: CI's signed release build (`.github/workflows/apk.yml`). Package, load and
memory: desktop container (llvmpipe software Vulkan, Godot 4.4.1). No phone
was measured: sizes carry over exactly, memory approximately, load times not.

## Results

| | Before | After |
| --- | ---: | ---: |
| APK (CI artifact) | 174.5 MB (main, ae9780b) | 163.9 MB (77618ee): −10.6 MB, −6.1 % |
| Android data package (`.pck`) | 174.7 MB | 159.4 MB: −15.3 MB, −8.8 % |
| Source road GLBs (8 cities) | 68.4 MB | 47.4 MB |
| Video memory, all 8 cities summed (rendered, warm) | 1851 MB | 1661 MB: −10 % |
| Static memory after one race, headless (Tirana / Korçë) | 137.9 / 138.1 MB | 83.4 / 83.0 MB |
| Resident resources after one race | 315 / 317 | 197 / 198 |

Per city, rendered (medium, best of up to two interleaved runs):

| City | Load ms before | after | RAM MB before | after | VRAM MB before | after |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Tirana | 1019 | 1113 | 137.5 | 136.9 | 235.9 | 208.3 |
| Vlorë | 2542 | 2880 | 189.1 | 188.9 | 284.9 | 273.4 |
| Shkodër | 1740 | 1594 | 147.8 | 147.1 | 223.6 | 195.1 |
| Korçë | 833 | 1042 | 155.4 | 153.4 | 211.1 | 187.1 |
| Berat | 2008 | 2982 | 154.3 | 152.2 | 227.5 | 206.6 |
| Gjirokastër | 3794 | 3019 | 152.1 | 150.2 | 220.2 | 195.4 |
| Tetovë | 3311 | 1796 | 135.5 | 133.3 | 219.8 | 198.2 |
| Prishtinë | 2737 | 2917 | 153.6 | 151.5 | 227.9 | 197.1 |

Load times on the software renderer vary by ±40 % run to run: the change is
inside that noise. Rendered RAM barely moves because the texture data that
headless runs hold in RAM lives in video memory here, where it is saved.

## What changed

- **City resources only for their city.** `landmarks.gd` names every city's
  landmark class, so every race compiled all of them, and a `preload()`
  resolves at compile time: each race loaded every city's landmark textures
  (and Vlorë's tunnel and the pine model) and kept them for the session. The
  178 asset preloads in `scripts/world` now `load()` when that city builds;
  four `const` model preloads became paths loaded on use. The race's warm-up
  list reads the Tirana statue and Vlorë's fountain tree only for those cities.
  Side effect: a missing texture now fails one material, not a whole script.
- **Unused assets out of the export** (`export_presets.cfg`): vortex_gt
  extracted images, cheetah atlas sources, marble_rock normal/roughness and
  icon_192: referenced by nothing but their own `.import`, never loaded in
  a traced soak of every city and the arena. Kept in the repository.
- **Side roads**: no shadow meshes (they never cast shadows), the same import
  settings in every city; duplicate vertices welded (26–34 % fewer, every
  triangle bit-identical, `tools/pipeline/glb_weld.py`, also run by the
  pipeline). Godot's importer already merged most of these, so the weld
  shrinks the repository far more than the APK.
- **Café furniture** (Blloku chairs and tables, about 0.8 m, seen from 5 m and
  more): 1K → 512 px; they never cover 512 pixels on screen.

## Looked at, left as it is

- Textures are almost all 1K already (the pipeline sizes them). The 2K splat
  maps are lossless data masks; road, facade, car livery and square textures
  stay 1K for close-ups.
- Building GLBs: no duplicate or degenerate geometry, LODs and shadow meshes
  generated. Cars and trees: small and close-up.
- No desktop texture formats ship in the Android package.

## Tools

- `tools/pck_report.py`: what a `.pck` holds, by kind and folder, and a diff
  of two (`--compare`). `godot --headless --export-pack "Android" x.pck`
  needs no export templates.
- `tests/runtime_soak.tscn` run with `--main-pack x.pck` exercises the
  exported package itself.
