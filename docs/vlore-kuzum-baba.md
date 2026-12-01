# Vlorë: Kuzum Baba and the start/finish line

![Kuzum Baba temple and tomb, the new start/finish and the grid](images/vlore-kuzum-baba.webp)

## Kuzum Baba

The Bektashi hill above the boulevard (Kodra e Kuzum Babait, 88 m), built
as procedural interpretations after photographs at the OSM positions
(`scripts/world/kuzum_baba.gd`, one draw call each):

- **Temple** (`kuzum_baba_tekke`, OSM way 1222923149, 22 × 27.5 m, turned
  7.8°): a yellow two-storey hall with arched windows in white surrounds and
  a green cornice, between two 13 m green towers with dark pyramid roofs; a
  green-roofed pergola and an Albanian flag at the entrance; in front, a
  crazy-paved retaining wall under a white balustrade, following the slope;
  cypresses on the summit. Its facade faces west, down the hill.
- **Tomb** (`kuzum_baba_turbe`, OSM node 6436869917): grey coursed stone with
  crenellations and an arched opening on each face, under a drum, a green
  dome, a lantern and a finial, on a stone terrace stepped into the brow.

The mapped temple block is taken out of `buildings.glb` (it would sit inside
the model) and the trees inside both keepouts are cleared, as a full rebuild
does through `landmark_buildings` and `clear_half` in `cities.py`.

Where the race sees it: the tomb on the brow is abreast of the road 60 m
after the line and again on the way back; the temple, behind the brow from
the boulevard below, shows its towers above the rooftops.

## Start/finish

The line was first inside the square's turn (tightest radius ≈ 28 m within
40 m of it), then on Bulevardi Ismail Qemali 102 m before the park, then a
sprint from the boulevard to the Muradie street. Vlorë is now a **lap** with
one line for the start and the finish
([the road and the sea](vlore-out-and-back.md#the-line)):

- **The line.** On the short straight where the way home comes off the
  Muradie street toward Sheshi i Flamurit, under a chequered gantry. Over
  the grid and the run in to the finish the Independence Monument stands
  ahead, within 30° of the road.
- **The lap.** It opens with the turn round the square's island, passes
  the park out and back, and comes home through the Muradie quarter
  ([Home through Muradie](vlore-out-and-back.md)).

`tools/pipeline/finish_line.py` (`place_line_at`) rotates the closed lap to
start there (`cities.py` `'start_line'`):

```sh
python3 tools/pipeline/landmark_anchors.py vlore  # add new landmarks + keepouts
python3 tools/pipeline/glb_cut.py vlore 1222923149
```

Both only touch the processed data they name (props.json rows, the
temple's index triangles in buildings.glb) and are idempotent;
`build_city.py` places the line on a full rebuild.
Everything else in the city (tunnel, turnaround, crossings, furniture) is
located by world position, so it is unaffected.

Tests: `tests/vlore_kuzum_baba` checks:

- one line, just before the square's island, with the monument ahead over
  the grid (forward) and the grid's bend gentle enough to start on,
- that the park is passed out and back, in both directions,
- that the landmarks are built and face west, with no building
  inside the temple and no trees in the keepouts.

`tools/pipeline/test_finish_line.py` and `tests/city_worlds` cover the
line and the lap's order.
