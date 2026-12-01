# Vlorë: the out-and-back road and the sea

![Sheshi Pavarsia island, the Dhimitër Konomi merge, the rock armour by the courts, and the Flag Square turn](images/vlore-out-and-back.webp)

![From the driver's seat: outbound into Sheshi Pavarsia, the Dhimitër Konomi merge, the Flag Square turn, and back round Sheshi Pavarsia](images/vlore-out-and-back-drive.webp)

## The circuit

Vlorë is raced out and back on the seafront road, like the real
boulevard: **two one-way carriageways of two lanes, 11 m each, side by side as
one 24 m road** (centrelines 6.5 m either side of the mapped road; see
[One road](#one-road) below). It is a **lap** of 9.7 km with one line for
the start and the finish, just before Sheshi i Flamurit (see
[The line](#the-line)):

1. **Out** (right-hand carriageway, the sea side): from the line round the
   island at Sheshi i Flamurit, past the Independence Monument, south past
   the Muradie Mosque, Kuzum Baba, Teatri Petro Marko and Flamurtari
   stadium, **round Sheshi Pavarsia** (either side: see
   [Both ways round Sheshi Pavarsia](#both-ways-round-sheshi-pavarsia)),
   through the park **past the Independence Museum** and down Lungomare
   and Rruga Murat Tërbaçi.
2. **Far loop** (one way): on past the waterfront sports courts and their
   rock-armoured shore, through the Uji i Ftohtë tunnel, the turnaround, and
   back north up **Dhimitër Konomi**.
3. **Merge**: Dhimitër Konomi joins the shore road's return carriageway on a
   40 m-radius bend (no hairpin; the outbound carriageway is ≥ 13 m away all
   through it). At **Rrapi**, where the two part, an island with the lion
   spring keeps them apart (see [Rrapi](#rrapi-the-konomi-split)).
4. **Back** (the land-side carriageway): north the same way, past the
   museum, round Sheshi Pavarsia, past the stadium and Kuzum Baba.
5. **Home through Muradie**: at the Muradie Mosque the run leaves the
   boulevard, climbs Rruga Ismet Cakerri through the quarter and runs north
   up the old cobbled Muradie street between its stone houses, then turns
   toward the square onto the short straight where the line is.

`cities.py` `'return_via'` names the way home: `route_out_and_back` leaves
the return carriageway at its `from` point and follows its `path` (OSM
nodes of the Muradie streets) instead of the boulevard.

## The line

`cities.py` `'start_line'` puts the line on the 40 m straight between the
top of the Muradie street and the turn round the square's island
(`finish_line.place_line_at` rotates the lap to start there). Over the whole
grid and the run in to the finish the Independence Monument stands within
30° of straight ahead, 70–100 m away, with the great flag beside it; 17 m
past the line the lap turns round the island (`flag_square_island`, 13 m,
the planted north tip of the block between the boulevard and the Muradie
street) and passes the monument 36–45 m off. A finished car runs on round
the square.

A gantry stands over the line (`StartGantry`): red posts at the road's
edges, a chequered beam across it with NISJA · MBËRRITJA on both faces, and
a flag on each post. Races are one lap by default (`Data.CITIES` `laps`);
more can be chosen.

The sprint machinery (`track.json` `"sprint"`, `RaceTrack.HIDE`,
`finish_line.place_sprint`) is kept for a city that needs it; Vlorë no
longer does.

## Both ways round Sheshi Pavarsia

The two passes part round the island and meet again beyond it, so a car
on the other carriageway at the nose may carry on round the island on that
side, against its traffic (`RaceTrack.crossings`, one per pass; the U-turn
round the square's island has none).

- **Where it commits**: at the last joined sample before the island. A car
  beyond the joined road's middle there goes round the other side
  (`CarState.via`, the crossing, 1-based); it is back on its own pass at
  the first joined sample after. Up to each nose the road is the full
  joined width (no taper) and both halves are level (`_crossing_level`;
  each pass eases back to its own height over its first 25 m round).
- **Its frame**: the car keeps its own `s` and `d`. Round the island its
  world frame is the other pass's carriageway run backwards, one virtual
  sample per own sample (`RaceTrack.geo(s, via)`, the `V*` arrays), blended
  in from its own frame over the first and last 20 m so it never jumps; its
  walls are that carriageway's, from the outer kerb to the island.
- **Who uses it**: anyone who steers for it. Bots keep to their own side of
  the nose (`Race.ai_drive`). Cars meeting round the island collide in
  world space, as on the joined road.

`tests/vlore_roundabout`: both passes, both directions, each side; no jump,
no wall, off the island, back on its own pass, head-on contact.

## The Independence Museum

No street runs past the museum, so the road leaves Rruga Çamëria south of
Sheshi Pavarsia and swings through the park east of it
(`cities.py` `out_and_back` `'detour'`: a Catmull-Rom spline from the mapped
road to the mapped road, `build_city._detour`), back along the park's foot
to Çamëria at the Lungomare. The museum stands where it is mapped, its
balcony facing the road 37 m off.

Before it, in an arc 13 m from the door, stand twelve busts of the signers
of the Declaration of Independence on stone pedestals, facing the road
(`IndependenceHouse.signer_spots`). They are Mad_Lobster_Workshop's
"1800s Male Busts Type A" (CC BY 4.0), generic busts, not likenesses: three
poses in bronze patina at 1.6 times their size, one MultiMesh per pose
(`tools/build_signer_busts.py`).

## The stadium and the theatre

Flamurtari stadium is built a fifth larger than its mapped footprint and
Teatri Petro Marko a third larger (`Landmarks.SCALE`), their keepouts grown
with them, so both read from the boulevard.

## Water

The sea and the rivers carry fine ripples from CC0 wave heightmaps
("Seamless looping waves heightmaps" by zookeeper, OpenGameArt).
`tools/build_wave_normals.py` blends two frames into one tiling normal map,
`water_waves_nor.png`, and the shaders add it on top of their own swells:

- **The sea** (`sea.gdshader`): two scales drifting apart, out to 700 m.
- **The river** (`river.gdshader`): carried downstream with the current.

## Pickups on both carriageways

Where the two passes are one road, each station's three pickups are spread
over the whole width, from this carriageway's outer lane to the other's
(`Race.pickup_lanes`; the adaptive rows too). A car of the other pass that
drives through one in the world collects it. Bots aim for pickups across the
whole road (their target is clamped to `edge_left`/`edge_right`, not to
their own carriageway).

## Rrapi: the Konomi split

Where Dhimitër Konomi comes down to the shore road, the carriageways used to
stay joined right up to the fork. A car heading for the tunnel could drift
onto the Konomi side. `cities.py` `'splits'` (track.json `"splits"`) parts
them within 50 m of the fork, so each has its own edge (`RaceTrack.splits`).
The joined road's taper closes over the 80 m before it.

Between them stands an island (`RrapiFountain`) from where they part to where
they are 36 m apart. RoadMesh leaves out the race kerbs on its side
(`split_side`), and the island has its own granite kerb round a lawn. On it:

- **The fountain: Luani**, the city's own lion. The supplied lion
  sculpture stands gilded on a worn slab on a rock, in a low round basin of
  mossy concrete, all half as large again as life (`RrapiFountain.SPRING`)
  and turned toward the island's widest side. Its jet arcs from the mouth
  to the front rim (`shaders/fountain_water.gdshader`), where a man bent
  over the rim fills a bottle in it, a woman waits with hers and another
  drinks: Renderpeople's rigged scans "Eric Rigged 001", "Carla Rigged 001"
  and "Claudia Rigged 002" (CC BY 4.0, `tools/build_spring_people.py`),
  posed by turning their bones (`RrapiFountain._pose`). Two plane trees
  stand behind it.
  `tools/build_luani.py` brings the model in:
  - **Mesh:** the ZBrush mesh as is, 21 000 triangles.
  - **Textures:** its normal and roughness maps at 1024 px, and a gold
    albedo baked from the source colour's shading.
  - **`luani.json`:** life size (1.45 m nose to rump), and where its mouth
    is.
![Luani at Rrapi](images/vlore-luani.webp)

- **The plane tree.** Rrapi itself, the city's CC0 broadleaf grown to
  plane-tree size, with leaf clumps cut from the photographic tree.

## How it is built (`tools/pipeline/build_city.py`, `cities.py` `out_and_back`)

- `shared` waypoints: the mapped road both legs use, Flag Square island →
  the merge point on Rruga Murat Tërbaçi (an OSM carriageway node, not the
  promenade footway beside it). Each leg is offset `offset` m to its side;
  near each roundabout in `roundabouts` the offset swells (cosine, over 2.4 ×
  the ring radius) so the legs go round the island.
- `loop` waypoints: an **open** path from the merge round the far end to the
  last stretch of Dhimitër Konomi. `_merge_join` cuts it short of the
  junction if it would come within a road width + 2.5 m of the outbound
  carriageway, then fits run-in, circular arc (either hand, widest radius
  ≤ 40 m that clears) and run-out into the return carriageway.
- `check_carriageways_apart` fails the build if, after bend smoothing, any two
  parts of the lap more than 50 m apart along it come within two half widths
  + 0.5 m: the passes never share tarmac.
- Roundabout islands (`'island': radius` on a landmark) are baked into
  `props.json` capped to the road as built (kerb 0.8 m off the road edge):
  Sheshi Pavarsia 17.2 m, Sheshi i Flamurit 13 m.
- `track.json` carries `lanes: 2` and `one_way: true`; the road shader then
  draws one dashed lane line and no yellow centre line (`RoadMesh.set_layout`).
- The finish (`finish_line.py`) and the seafront dressing (`seafront.py`) use
  the lap's **first** pass by their anchor, so the line stays on the
  outbound carriageway and the café terraces and land-side palms stand beyond
  the return carriageway.
- The simulation keeps working at half width 4.5 m: grid columns, pit/station
  lanes, respawn clamp and shock-dome lanes scale with it (`race.gd`;
  unchanged for the other cities).

Rebuild (Overpass mirrors refuse or time out from some networks;
`VORTEX_OSM_API=1` makes street furniture use the main OSM API):

```sh
python3 tools/pipeline/fetch_osm.py vlore     # falls back to the OSM API
VORTEX_OSM_API=1 python3 tools/pipeline/build_city.py vlore
```

## One road

Where the other pass of the lap runs alongside the opposite way, the two
carriageways are one road with nothing between them: no kerbs, barriers or
shoulders down the middle, asphalt across the old 3 m gap (it was a ditch:
the terrain there lies 0.5–1.5 m below the road), and a solid centre line.
On Lungomare a rounded median runs down the middle instead of the line.

- **Where** (`RaceTrack._join_build`, any track with `one_way`): a sample
  whose nearest sample of another pass (more than 60 m along the lap) is
  within 15 m and heads the opposite way within 25°. That is 6.1 km of the
  9.5 km lap, in five runs; they end where the passes split round Sheshi
  Pavarsia, at the turning island and at the Dhimitër Konomi merge.
  `JOIN` is the signed offset to the road's middle (6.5 m, on the driver's
  left; on the right in reverse), `PAIR` the alongside sample.
- **Level across**: the pipeline sampled each carriageway's elevation on
  its own, up to 0.75 m apart across the same street. Joined samples meet
  half way (eased over 50 m from each split), so the road is level within
  1 cm and a car on the far side sits on the tarmac.
- **Edges**: `EDGE_L` / `EDGE_R` are what the walls in `Race.physics` use.
  Joined, the reach on that side is the far edge of the other carriageway
  (18.5 m); it closes back to the carriageway's own edge over the 80 m
  before each split, so a car on the far side is eased back before the
  island nose. Bots keep to their own lanes.
- **Oncoming cars**: cars on opposite passes that meet on the shared road
  collide (`Race._contact_across`): momentum is exchanged in world space,
  and above 14 m/s closing speed both take damage.
- **Mesh** (`RoadMesh`): cross sections have seven vertices; on the joined
  side the surface runs to the middle and tucks 15 cm past it, 3 cm down,
  under the other pass's half. UV2 tells `road.gdshader` which side is
  joined: no edge line, gutter or gullies there, zebras run to the middle,
  each half paints its half of the centre line. The 110 baked lamps that
  stood in the old divider are dropped (`Props.in_joined_road`); corner
  chevrons on a joined side stand past the far edge, or are left out where
  the road is about to split.

### The Lungomare median

`track.json` `"median"`: entry and exit of the seafront stretch on the
outbound pass (`cities.py` `'median'`, written by `build_city.median_ends`);
the game flags the matching samples of the return pass too (590 m each way, from where the road past the museum rejoins it).

- **Profile** (`RaceTrack.median_lift`): 2 m across, a 0.9 m flat crown
  10 cm up, smoothstep shoulders down to the road; it eases in and out over
  6 m at its ends. The mesh (`RoadMesh.add_paved_median`, cobble top and
  concrete shoulders) uses the same profile the cars ride over.
- **Felt**: on its slopes the car loses up to ~2.5 m/s² of speed and is
  pushed off downhill (`MEDIAN_DRAG`, `MEDIAN_PUSH`); each side of the car
  rises with its wheels' height of the hump through a stiff suspension
  (`CarVisual.median_heave` / `median_roll`: 5 cm and 3.6° with one side on
  the crown); mounting it gives the player a haptic tap, a soft knock and a
  small camera nudge.

![The boulevard as one road](images/vlore-one-road-boulevard.webp)
![Lungomare's median from above](images/vlore-one-road-median.webp)
![A car with its left wheels on the median](images/vlore-one-road-median-car.webp)

Captures: `tests/vlore_one_road_visual.tscn` (lavapipe, Mobile renderer).
Regression: `tests/vlore_one_road` (levels, edges, median profile and drag,
head-on contact across the passes, no barrier/lamp/chevron in the road,
car heave and roll, reverse joins on the right, two-way cities untouched).

## Roundabouts, sight lines, the tunnel and the asphalt

- **Roundabouts are circles** (`track.json` `"islands"`, written by
  `build_city` from the islands baked into props): every sample within 75 m
  of an island's kerb opens its island side (`RaceTrack.ISLE`): no kerb,
  barrier, shoulder or chevron board there, and its wall reaches the kerb
  (or half way to the other pass in the gores). `RoadMesh.add_island_aprons`
  fills asphalt from the kerb out under the road, with the road's material.
  Lamps that stood there are dropped (`Props.in_open_road`).
- **Sight lines** (`cities.py` `'sightlines'`, `build_city.blocks_sightline`):
  buildings whose roofs cross a driver's line of sight are left out. Kuzum
  Baba's temple and tomb are in view ahead on the return up the boulevard and
  after the Flag Square turn; Teatri Petro Marko's facade from both legs
  between the Muradie Mosque and the stadium. 12 buildings cleared.
- **Uji i Ftohtë** is a bedded limestone road cut baked by
  `tools/build_vlore_tunnel.gd`. The cut follows the existing spline and
  meets the active terrain triangles. A stepped seaward face, recessed joints,
  and staggered beds continue through graded inland slopes. The original
  97.9 m bore, lining, collar openings and emissive strips keep their
  geometry. Inland concrete wings retain the crumbling slopes alongside both
  collars. The portal material layers formwork seams, seepage, carbonate
  deposits and road-spray dirt over the existing concrete texture.
  Rock and concrete carry baked vertex occlusion. The collars cast shadows
  on medium and high before thermal pressure stage 2. The small wings cast
  on high with no thermal pressure. The cliff and decorative batches keep
  their baked shading at every preset.
- The bake projects talus and low maquis onto the cut. The markers carry
  the contact height and surface normal, including for gravel around the
  larger blocks. The tunnel and the courts use the same rock library.
  Rebuild the cut after changing the route or local terrain.
  `godot --headless --path godot --script ../tools/build_vlore_tunnel.gd`
  produces its visual mesh, vegetation prototypes, and placement markers.
- **Asphalt** is continuous: the photo's cracks (its darkest ~4%) fill to
  its median tone, so the two crossed samples no longer draw a slab grid, and
  the procedural repaired patches are gone.

![Sheshi Pavarsia](images/vlore-r2-skela_roundabout.webp)
![Kuzum Baba ahead on the return](images/vlore-r2-kuzum_500.webp)
![Teatri Petro Marko](images/vlore-r2-petro_60.webp)
![Uji i Ftohtë](images/vlore-r2-tunnel.webp)
![Inside Uji i Ftohtë](images/vlore-r2-tunnel-inside.webp)

Captures: `tests/vlore_round2_visual.tscn`.

## The sea by the sports courts

After the photographs of that shore at night:

- **Rock armour** clusters along the actual waterline within 140 m of the
  race road. Each cluster has a few larger blocks, a skirt of broken stone,
  and a finer gravel fringe. Waterline and road clearances constrain the
  scatter. At Uji i Ftohtë, the same models form breakwater clusters and
  slope-aligned talus beside both portals.
- **Water** (`shaders/sea.gdshader`): green-teal near the shore and on wave
  faces turned to the viewer; a warped Voronoi **lace** of foam that forms
  behind each set of waves, thins seaward and drifts in rafts; a broken
  white wash where the surge meets the shore.
- **Spray**: a pool of three particle bursts thrown up off the outer stones
  18–120 m from the camera, every 0.45–1.1 s. Off on Low and under
  performance pressure (`fx_extras`).

![Limestone scan clusters on the Vlorë bank](images/vlore-rock-scans.webp)

### Rock library and rendering

Eight Poly Haven CC0 scans share the existing 1K Rock Face 03 albedo,
OpenGL normal and packed AO/roughness/metallic maps. The scan shapes place
neutral limestone at both sites, with varying scale, colour, orientation and
spray exposure. Water and rain lower roughness and darken the stone. Vertex
ambient occlusion comes from the scan's recesses and normalized base.
Placement samples the rendered terrain triangles and sinks each rock
according to the slope and its actual height.

The 141,188-byte GLB holds the three authored LODs for all eight models.
Most have 380, 132 and 40 triangles. The compound coastal scan retains
379, 173 and 95 to preserve its separate formations. Each 56 m chunk keeps
one MultiMesh per active shape, plus a single batch for low-poly gravel. The LOD switches meshes about 52 m and
136 m from the chunk footprint, with hysteresis, and culls the batch at
390 m. Distance removes gravel and then small fragments. Low quality and
thermal pressure use coarser settings. All batches share the limestone
material and use baked shading. The three shared 1K Android ASTC files
total about 4 MiB including mipmaps. An isolated occupied chunk in the desktop
Mobile renderer submitted 51,040, 16,783 and 3,810 triangles at the three LODs,
and zero past its visibility range. Phone frame time remains unmeasured.

Rebuild the library with Node.js 22+ and the Python pipeline tools. Only
the checksum-pinned source geometry is downloaded. Scan names, authors
and URLs are recorded in the source manifest. [Source manifest](../tools/pipeline/rock_scans/sources.json) · [CC0 license](https://polyhaven.com/license)

```sh
npm ci --prefix tools/pipeline/rock_scans
python3 tools/pipeline/rock_scans/bake.py
```

## Tests

- `tests/city_worlds` (Vlorë): one-way two-lane layout, 11 m carriageways,
  landmarks passed out and back in order, courts once on the far loop,
  tunnel → turnaround order, a lap with no hidden part and one line, the
  gantry, the signers' busts clear of the road, the people at the spring,
  carriageways never overlapping, islands clear of the road.
- `tests/vlore_roundabout`: Sheshi Pavarsia both ways round.
- `tests/vlore_one_road`: the joined road and the Lungomare median.
- `tests/vlore_kuzum_baba`: the line on the first (outbound) pass.
- `tests/sea_rocks`: stones along the waterline, off the road, near the
  courts; all three LODs; baked shading; slope burial; gravel thinning; spray only when `fx_extras`.
- `tools/pipeline/test_out_and_back.py`: merge join (shallow merge kept
  whole, converging road cut back, impossible merge refused), carriageway
  gate, first-pass seafront.

## Local hillside terrain

Vlorë uses 35 independently culled 120 m tiles at 1.875 m spacing on the
western flank of Kuzum Baba, above lower Lungomare and along the Dhimitër
Konomi climb behind Uji i Ftohtë. These cover 0.504 km², about 0.62% of the
existing near grid. The bake uses downhill drainage to shape gullies and
warped geological bedding to form ledges and fractured limestone. The
shipped elevation grid sets the broad contours. The finer relief is procedural.

Banks fade into the surrounding grid over 21 m. The full, 7.5 m and 15 m tile
meshes share perimeter vertices, including the edges where tiles meet the
surrounding terrain. Godot selects the index buffer by projected size and
frustum-culls each tile. The quality preset and thermal pressure bring coarser
geometry closer. The terrain shader uses the baked rock and drainage weights to place
limestone and weathered soil.

The bake masks the race and side roads, foundations, shoreline, and modeled
tunnel cliff. Road meshes and route signs use the original height sampler.
Trees and natural ground cover sample the detailed triangles where available,
and promenade lawns follow the promenade mesh. The simulation uses the
original track data.

Rebuild the terrain detail from the shipped city files without rerouting or
rebaking the city. A full Vlorë pipeline build runs the same step after the
road and building meshes are available.

```sh
python3 tools/pipeline/vlore_terrain_detail.py
godot --headless --path godot res://tests/vlore_terrain_detail.tscn
```

The compressed height and material data occupy about 286 KiB. The Godot
regression checks the stitched boundaries, LOD rims, expected relief and prop
heights. It also checks both race directions for zero displacement at the
road center and outside the shoulders.


## Mediterranean ground materials

![Chase-camera approach, eroded slope and aerial view of Vlorë](images/vlore-ground-materials.webp)

The Vlorë terrain shader combines exposure, elevation, shore distance and the
baked erosion masks to select limestone, dry grass, terra rossa, gravel and
rounded shore pebbles. Washed stone gathers around the waterline, gravel
collects in gullies and along road shoulders, and fine soil fills the gaps.
Nearby displacement samples influence which material shows through at each
blend. Steep limestone faces use triplanar projection. The tunnel cut uses the
same macro limestone and soil palette.

Two rotated macro fields keep the colour patches consistent across the near
tiles and the horizon. Near the camera the material adds fine world-space
normals and roughness variation from the PBR maps. Micro normals fade between
22 m and 79 m. Surface photos and sampled height blend into the macro palette
between 72 m and 242 m. Low quality and thermal pressure bring this handoff
closer and skip the micro normals. The coastal path skips the surface
photographs beyond the cutoff. Height samples affect blend weights only.

Four CC0 surface scans use two 1K atlases. Godot imports each atlas as four
512px repeating slices with independent mipmaps. The packed atlas stores
OpenGL normal XY in RG, roughness in B, and displacement in A. The maps share
two samplers. In an Android test export, both mipmapped ASTC arrays together occupied 2.67 MiB before archive compression. The terrain reuses the existing 1K
Rock Face 03 limestone maps and Coast Sand 04 beach maps. The city splat,
water mask and race geometry retain their original coordinates. [Pinned source manifest](../tools/pipeline/coastal_materials.json) · [Poly Haven license](https://polyhaven.com/license)

Rebuild the atlases with the pipeline's Python dependencies.

```sh
python3 tools/pipeline/bake_coastal_materials.py
godot --headless --path godot --editor --import
```
