# Gjirokastër: the stone city, the bazaar and the castle

Gjirokastër is a 3.8 km lap that climbs 118 m from the Drino valley to the Old Bazaar under the castle and comes back down, built from OpenStreetMap streets and Copernicus elevation (`python3 tools/pipeline/build_all.py gjirokaster`). Two pipeline stages bake what OSM maps only as footprints and outlines: the old town's houses (`old_quarters.py`, style `stone`) and the castle (`gjirokaster_castle.py`). The game builds them as `OldQuarter`, `GjirokasterCastle` and `GjirokasterHeritage`.

![The bazaar crossroads: the Bazaar Mosque, the castle walls above](images/gjirokaster-mosque.webp)

## The lap

The race starts on Rruga 18 Shtatori, the new town's boulevard, 160 m before the roundabout at the foot of the climb. The grid looks south-west at the castle on its ridge. The lap:

1. rounds the roundabout and climbs Rruga Doktor Vasil Laboviti at up to 13 % into the old town,
2. turns east along Rruga Ismail Kadare past the Bazaar Mosque to Qafa e Pazarit, the crossroads where the bazaar's streets meet,
3. runs along Rruga Gjin Bue Shpata and Rruga Muzafer Asqeri at the foot of the castle's north walls, under the clock tower,
4. drops down the cobbles of Rruga Pazari i Vjetër to Rruga Gjin Zenebishti and its switchback,
5. comes down Gjin Zenebishti to the SH4 roundabout and returns north-west along the SH4 dual carriageway to 18 Shtatori.

The old town, from the top of the climb to the end of Pazari i Vjetër, is laid with grey limestone setts (track.json `setts`; `road.gdshader` draws them in `stone_tint`). Gjirokastër opens at fourteen cup stars. Its default light is a clear day.

![The climb up Doktor Vasil Laboviti between the tower houses](images/gjirokaster-climb.webp)

## The road on the hillside

The other cities' profiles are smoothed to 8.5 % and their terrain is only ever cut down to the road. Gjirokastër needed two changes, both behind city flags:

- **`max_grade: 0.135`.** The climb and the descent keep their real grades instead of being flattened into a ramp that floated up to 21 m over the street.
- **`fill_terrain`.** `conform_terrain` also banks the ground up to the road. Each terrain corner follows the nearest road point rather than the lowest road within 60 m. On a 13 % street that lowest road is the same street 8 m further down, and at a switchback it is the leg below. A corner that carries another leg's carriageway still goes down to that leg.

A last pass lowers the few corners on the inside of a climbing bend that would still lift the ground through the carriageway's edge. The road now lies 0.4–0.9 m over the ground for the whole lap, and `tools/check_terrain.py gjirokaster` passes.

## The stone city's houses

Every mapped building in the old town polygon is built as a Gjirokastër tower house: 555 in all. `old_quarters.py` bakes their footprints, the downhill side and two or three floors over the stone ground floor. The real streets are half the width of the race road. A house that stood on the road is trimmed back to the road's edge, unless that would cost it half its floor or it stands across the road. So the climb and the bazaar keep their walls of houses.

`OldQuarter` in `style: "stone"` builds each one:

- **Stone.** Grey limestone (CC0 Stone Wall, cooler) runs through every floor but the top. Small shuttered windows sit in the stone, slits on the ground floor and a dressed band where the stone ends.
- **The top floor.** Four houses in five have a whitewashed top floor. On the valley side it carries a row of tall windows and, on some houses, juts out over timber brackets.
- **The roof.** A steeper hipped roof of grey stone slabs (CC0 Roof Slates 02) sits on short boarded eaves, with stone ridges and one or two tall stone chimneys capped with a slab.

Pines and cypresses stand on the castle slopes. Garden trees stand between the houses, never on a house or the road.

![The tower houses up close: stone below, whitewash and windows above, slab roofs](images/gjirokaster-houses.webp)

## The castle and the clock tower

`gjirokaster_castle.py` bakes Kalaja e Gjirokastrës from its mapped curtain wall (way 468404999). Where Rruga Muzafer Asqeri runs right under the north-east walls, the wall is held 5 m clear of the road's edge. `GjirokasterCastle` builds it on Rozafa's wall and tower kit:

- **The curtain wall.** The 1.15 km wall has its walk 12.5 m over the ground, higher than Rozafa's or Berat's, on a battered talus with a crenellated parapet and arrow slits.
- **Towers.** Twenty-two flanking towers stand where the wall turns, at most 60 m apart.
- **The clock tower.** Kulla e Sahatit stands on the mapped footprint on the north-east bastion over the bazaar. It has a tall square stone shaft with string courses, a clock face on each side, an open arched belfry and a pyramid of stone slabs.
- **The halls.** The great vaulted gallery and the museums are built in stone with rows of round-headed arches and low slab roofs.
- **The flag.** It flies on the wall's northern point.

![The clock tower over Rruga Muzafer Asqeri](images/gjirokaster-clock.webp)

## The bazaar and its landmarks

`GjirokasterHeritage` builds the landmarks below the castle as original interpretations after photographs:

- **Xhamia e Pazarit (1757).** The mosque sits on its vaulted base of shops over the bazaar crossroads. It has a square prayer hall of grey ashlar, a lead dome on an octagonal drum, a portico of three arches under three small domes and a slim stone minaret with its balcony. The hall stands 2.6 m back from the anchor so the portico stays off Rruga Ismail Kadare.
- **Çerçiz Topulli.** He stands in bronze in his square, rifle raised, on a stepped plinth.
- **Shtëpia e Zekateve (1812).** The house stands on the Palorto slope. It has twin stone towers either side of a two-tier arcade, a whitewashed top floor with its windows and stone-slab roofs.

![The castle and the stone city from the air](images/gjirokaster-aerial.webp)

## Checks and captures

`godot/tests/city_worlds.gd` loads Gjirokastër through the production race scene. It checks:

- the lap length, the climb and that the road lies on the ground,
- the setts,
- the tower houses, their slab roofs, and that no house stands on the road,
- the castle's towers, halls, clock tower and flag, that the walls stand clear of the road and that the lap runs under them,
- the mosque off the road over the crossroads, Çerçiz Topulli and Zekate House.

Render the review views (Vulkan; lavapipe works):

```sh
SHOTS=$PWD godot --path godot --rendering-method mobile --resolution 1280x720 res://tests/gjirokaster_visual.tscn
```

`VIEWS=clock,mosque` limits the run, and `ENV=night` lights the windows.

Data © OpenStreetMap contributors (ODbL); elevation © Copernicus DEM. Texture credits are in `godot/assets/CREDITS.txt`.
