# Prishtinë: the library, NEWBORN and the cathedral

Prishtinë is a 3.9 km lap of the centre round the pedestrian Bulevardi Nëna Terezë, built from OpenStreetMap streets and Copernicus elevation:

```sh
VORTEX_OSM_API=1 python3 tools/pipeline/build_all.py prishtine
```

`VORTEX_OSM_API=1` skips Overpass for the main OSM API when its mirrors time out. The game builds the landmarks as `PrishtineLandmarks`, original, clean interpretations after photographs.

![The National Library across the campus from Agim Ramadani, the cathedral's bell tower behind](images/prishtine-library-road.webp)

## The lap

The race starts on Luan Haradinaj, 170 m before NEWBORN, with the Grand Hotel's roof sign on the right. The lap:

1. passes NEWBORN, the Heroinat park and the Palace of Youth and Sports,
2. runs up Migjeni and east on UÇK to Agim Ramadani,
3. turns south down Agim Ramadani past the Stone Mosque (Xhamia e Çarshisë), the National Theatre and the Government. The Clock Tower and the Jashar Pasha Mosque stand beyond it.
4. passes the National Library across the university campus,
5. turns west on Eqrem Çabej to the Cathedral of Saint Mother Teresa,
6. returns by Bulevardi Bill Klinton, Robert Doll and Ukshin Hoti to Luan Haradinaj.

Agim Ramadani is a dual carriageway. The waypoints in `cities.py` sit on nodes of its southbound carriageway, so the router keeps to it. One-way rules are adapted for a closed race, as in the other cities.

## The city

The blocks use a `modern` style: flat roofs, 7–19 m when OSM gives no height, and a palette of cream, sand and pale grey render with a few muted colours. Three sightlines (`cities.py`) leave out buildings whose roofs cross the view from the road to the library, the cathedral's tower and NEWBORN.

![From the air: the library in the campus, the cathedral below it](images/prishtine-aerial.webp)

## The landmarks

- **The National Library** (Andrija Mutnjaković, 1982). Nine stone cubes of different heights sit on a 3 × 3 grid, one corner cut back, on a stepped stone plinth. Each cube is cantilevered over a stone pier and a dark recess. A dark lattice of diagonal bars wraps every face, one clipped box per bar, and white domes crown each roof: a large one in the middle and a ring of small ones round it.
- **The Cathedral of Saint Mother Teresa** (2017). A cream nave with lower aisles stands under a red-tiled roof. Tall round-headed windows line it, the portal sits under a rose window, and an apse closes the back. The square bell tower rises 69 m on the front corner, through its belfry to the spire and cross.
- **NEWBORN** (2008). Seven 3.9 m letters stand on a low stone plinth facing Luan Haradinaj, in the yellow of the first edition.
- **Grand Hotel Prishtina.** The banded slab rises on its glazed podium, with the red GRAND HOTEL sign on the roof read from both sides.
- **The Clock Tower** (Sahat Kulla). A stone shaft carries the white clock storey with its four dials, the open belfry and the lead roof.
- **The Stone Mosque and the Jashar Pasha Mosque.** Each has a domed prayer hall on an octagonal drum, a portico of three small domes on columns and a slim stone minaret with its balcony and lead cone. The Stone Mosque is in ashlar, Jashar Pasha's walls are rendered.
- **Skanderbeg** at the head of the boulevard is the same bronze as Tirana's, on its plinth.

![NEWBORN](images/prishtine-newborn.webp)

![The cathedral down Eqrem Çabej](images/prishtine-cathedral.webp)

![The Stone Mosque beside Agim Ramadani](images/prishtine-old-town.webp)

## Checks

- `tests/city_worlds.gd` (`CITY=prishtine`) loads the city and checks the lap length, every landmark (the library's domes, the seven letters, the bell tower, the hotel sign) and that the roadside landmarks stand clear of the road and in sight of it.
- `tests/route_readability.gd` checks the corner guidance.
- `tests/prishtine_visual.tscn` renders the review views: the grid, NEWBORN, the Grand Hotel, the library from the road and close up, the cathedral, the old town, the Clock Tower, Skanderbeg and the centre from the air.

The race page's photograph is Diego Delso's National Library (CC BY-SA 3.0, `tools/build_city_backdrops.py`).
