"""Geographic definitions of the six cities: origin, terrain window, track waypoints (lat, lon) on real
streets, and landmark anchors. Waypoints are routed over the OSM street graph by build_city.py, so
they only need to sit near the intended streets."""

CITIES = {
    'tirane': {
        'name': 'Tiranë',
        'origin': (41.3275, 19.8187),          # Skanderbeg Square
        'near_km': 4.5, 'far_km': 24.0,
        'half_width': 10.0,
        'exclude_pedestrian': True,
        # Three roadside trees obscure the Pyramid on the race approach.  The
        # coordinates are local metres relative to the Tirana origin.
        'tree_view_exclusions': [(293.2, 460.9, 1.0), (284.1, 442.0, 1.0), (287.1, 448.7, 1.0)],
        'waypoints': [
            (41.3282614, 19.8220752),  # Xhorxh W. Bush, east of Skanderbeg Square
            (41.3261165, 19.8249079),  # Namazgja Mosque approach
            (41.3245919, 19.8244470),  # Unaza by Downtown One
            (41.3239702, 19.8222220),  # Unaza along the Pyramid
            (41.3235618, 19.8196571),  # turn south onto Dëshmorët e Kombit
            (41.3211905, 19.8204364),  # Prime Minister's Office
            (41.3198310, 19.8233801),  # Papa Gjon Pali II by Air Albania
            (41.3173730, 19.8214600),  # Polytechnic / Nënë Tereza Square
            (41.3208399, 19.8182188),  # Ismail Qemali, Blloku
            (41.3236665, 19.8174473),  # Ibrahim Rugova, northbound
            (41.3268261, 19.8165549),  # Orthodox Cathedral
            (41.3282080, 19.8161849),  # Eyes of Tirana
        ],
        'landmarks': [
            {'id': 'skanderbeg', 'll': (41.32775, 19.81850), 'yaw': 180},
            # OSM building outlines for the museum and government offices;
            # dedicated geometry replaces their generic extrusions.
            {'id': 'national_museum', 'll': (41.329418, 19.817101), 'yaw': 12,
             'clear_half': (51, 41)},
            {'id': 'prime_minister', 'll': (41.321756, 19.821067), 'yaw': -78,
             'clear_half': (42, 43)},
            {'id': 'pyramid', 'll': (41.323058, 19.821443), 'yaw': 0,
             'offset_x': 29, 'offset_z': -9, 'clear_half': (29, 29)},
            {'id': 'downtown_one', 'll': (41.324082, 19.823911), 'yaw': 0, 'offset_x': 5, 'offset_z': 12},
            # 85 m Plaza/TID tower; move the race-game representation ten
            # metres north to keep its full footprint clear of the circuit.
            {'id': 'plaza_tower', 'll': (41.327574, 19.821557), 'yaw': 0,
             'offset_z': -10, 'clear_half': (17, 18)},
            {'id': 'namazgja', 'll': (41.3258077, 19.8241644), 'yaw': 0,
             'clear_half': (26, 26)},
            # Roadside offsets are deliberate racing-game adaptations.
            # Keep full footprints outside the road and camera corridor.
            {'id': 'eyes_tirana', 'll': (41.328561, 19.815744), 'yaw': 0,
             'offset_x': -19.1, 'offset_z': 6.4, 'clear_half': (21, 19)},
            {'id': 'bank_albania', 'll': (41.327758, 19.816685), 'yaw': 0,
             'offset_x': 8, 'offset_z': 2.8, 'clear_half': (19, 16)},
            {'id': 'international_hotel', 'll': (41.329863, 19.818686), 'yaw': 0,
             'offset_x': -70, 'offset_z': -10, 'clear_half': (28, 16)},
            {'id': 'polytechnic', 'll': (41.3166196, 19.8217354), 'yaw': 0,
             'offset_x': -20.7, 'offset_z': -45.1, 'clear_half': (44, 12)},
            # Approximate, unbranded rendering of the national stadium at its
            # OSM position; the dedicated 112 m tower is part of the model.
            {'id': 'air_albania', 'll': (41.3184, 19.8239), 'yaw': 12.5,
             'clear_half': (91, 112)},
            {'id': 'cathedral', 'll': (41.326518, 19.81753), 'yaw': 0,
             'offset_x': -25, 'offset_z': -7, 'clear_half': (25, 17)},
            # The full 85 x 55 m model crossed the circuit. Shift it slightly
            # toward its block so its entire footprint clears the road/camera.
            {'id': 'toptani', 'll': (41.327064, 19.822743), 'yaw': 0,
             'offset_x': -10, 'offset_z': 16, 'clear_half': (42.7, 27.8)},
            {'id': 'clocktower', 'll': (41.32800, 19.82000), 'yaw': 0},
            {'id': 'mosque', 'll': (41.32790, 19.81950), 'yaw': 0},
            {'id': 'blloku_sign', 'll': (41.32070, 19.81600), 'yaw': 90},
        ],
        # Replace these specific OSM footprints with the original landmarks,
        # instead of drawing a generic extruded building through each model.
        'landmark_buildings': [174510408, 1255594721, 885643060, 236566880, 236566876, 177186612, 7753718, 410277121, 410277109, 410277110, 10311002, 795642504, 469424840, 461375120, 6785985, 21804933],
        'style': 'tirana',
    },
    'vlore': {
        'name': 'Vlorë',
        # Midpoint of the expanded circuit, between Flag Square and Uji i Ftohtë.
        'origin': (40.444, 19.491),
        'near_km': 4.5, 'far_km': 24.0,
        'osm_radius': 3900, 'splat_span': 8000.0,
        # Keep landmark blocks at full scale and compress the longer roads
        # between them. Coordinates list south end, north end, and scale.
        'latitude_compression': (
            (40.4586, 40.4640, 0.43),  # Vlorë–Skelë between theatre and stadium
            (40.4304, 40.4475, 0.36),  # after the Lungomare entrance and gardens
            (40.4220, 40.4267, 0.62),  # approach to the coastal tunnel
        ),
        'building_radius': 3900, 'prop_radius': 3800,
        # Each direction on its own two-lane carriageway (out_and_back),
        # 11 m wide.
        'half_width': 5.5,
        'lanes': 2,
        'exclude_pedestrian': True,
        # The mapped coastal tunnel carries the outbound leg under the headland.
        'race_ways': (228375726, 177181139),
        # A short closed-course connector from Celo Picari to Irfan Shehu.
        'race_connectors': ((2584087207, 1876295954),),
        # Out and back on the same roads: south from Sheshi i Flamurit down
        # Bulevardi Ismail Qemali, round Sheshi Pavarsia and along Lungomare to
        # where the inland road from Dhimitër Konomi meets it; through the
        # tunnel, up Dhimitër Konomi and back to that merge; then the same
        # roads home on the other carriageway, round the island at the square
        # into the outbound leg. Each roundabout ring is (centre, radius m).
        'out_and_back': {
            'offset': 6.5,
            'roundabouts': [((40.470724, 19.491154), 18.0),            # Sheshi i Flamurit turn
                            ((40.454514, 19.486624), 26.0)],  # Sheshi Pavarsia (OSM ring)
            'shared': [
                (40.470724, 19.491154),                   # the turning island at the square
                (40.4688450, 19.4912131),  # Muradie Mosque
                (40.4628, 19.4894),        # Bulevardi Ismail Qemali
                (40.4574, 19.4876),        # Flamurtari stadium
                (40.454514, 19.486624),    # Sheshi Pavarsia
                (40.4530, 19.4865),        # Independence Museum approach
                (40.4500, 19.4904),        # Rruga Çamëria, Lungomare
                (40.4462743, 19.4943573),  # seaside boulevard
                (40.4321612, 19.4944346),  # Murat Tërbaçi on the waterfront
                (40.4308271, 19.493864),   # Murat Tërbaçi, where the return merges
            ],
            # Past the Independence Museum: no street runs there, so the road
            # leaves Rruga Çamëria south of Sheshi Pavarsia, swings through
            # the park east of the museum's front and comes back along the
            # park's foot to Çamëria at the Lungomare (a spline through these
            # points from the mapped road to the mapped road).
            'detour': [(40.453664, 19.486399), (40.452886, 19.486055), (40.452271, 19.485771),
                       (40.451729, 19.486032), (40.451457, 19.486742), (40.451349, 19.487808),
                       (40.450969, 19.489182)],
            # Home through Muradie: off the boulevard past the Muradie Mosque,
            # up Rruga Ismet Cakerri through the quarter, the old cobbled
            # street north to Sheshi i Flamurit and along the square's south
            # side to the island, where the turn into the outbound leg begins.
            'return_via': {
                'from': (40.469132, 19.491237),
                'path': [(40.469196, 19.491320), (40.469322, 19.491438), (40.469467, 19.491545),
                         (40.469738, 19.491699), (40.469793, 19.491782), (40.469919, 19.491900),
                         (40.470046, 19.491900), (40.470272, 19.491912), (40.470480, 19.491900),
                         (40.470570, 19.491734), (40.470607, 19.491521)],
            },
            'loop': [
                (40.4308271, 19.493864),   # the merge
                (40.4212347, 19.4876934),  # Uji i Ftohtë, north portal
                (40.4205612, 19.4869312),  # south portal
                (40.4169588, 19.4870453),  # the climb inland, Dhimitër Konomi
                (40.4238856, 19.4935304),  # back north on Dhimitër Konomi
                (40.4289664, 19.4932962),  # its last stretch, into the shore road
            ],
        },
        'waypoints': [
            (40.470724, 19.491154), (40.4688450, 19.4912131), (40.4628, 19.4894), (40.4574, 19.4876),
            (40.454514, 19.486624), (40.4530, 19.4865), (40.4500, 19.4904), (40.4462743, 19.4943573),
            (40.4321612, 19.4944346), (40.4308271, 19.493864), (40.4212347, 19.4876934),
            (40.4205612, 19.4869312), (40.4169588, 19.4870453), (40.4238856, 19.4935304),
            (40.4289664, 19.4932962),
        ],
        'tunnel': ((40.4212347, 19.4876934), (40.4205612, 19.4869312)),
        'turnaround': ((40.4191404, 19.4866541), (40.4197696, 19.4902821)),
        # Kuzum Baba from the road: the temple and the tomb stay in sight on
        # the return up the boulevard (dead ahead, then off the right) and
        # after the Flag Square turn down to the line. Buildings whose roofs
        # cross a driver's line of sight to either are left out.
        'sightlines': [
            {'eyes': [(40.461235, 19.488986), (40.463506, 19.489733), (40.464195, 19.489934),
                      (40.465461, 19.490325), (40.466239, 19.49081), (40.466664, 19.490929)],
             'targets': [((40.467274, 19.494629), 12.0), ((40.467831, 19.492989), 7.0)]},
            {'eyes': [(40.470444, 19.491083), (40.468599, 19.491166), (40.467875, 19.491213)],
             'targets': [((40.467274, 19.494629), 12.0), ((40.467831, 19.492989), 7.0)]},
            # Teatri Petro Marko between the Muradie Mosque and the stadium:
            # its red facade in view down the boulevard both ways.
            {'eyes': [(40.467262, 19.490934), (40.466357, 19.4907), (40.46558, 19.490223), (40.464947, 19.490021)],
             'targets': [((40.46488, 19.49068), 6.0)]},
            {'eyes': [(40.461647, 19.489129), (40.463847, 19.489824), (40.464826, 19.490129)],
             'targets': [((40.46488, 19.49068), 6.0)]},
        ],
        # Both carriageways are one road; along Lungomare a rounded 10 cm
        # median runs down its middle (the seafront stretch below).
        'median': {'from': (40.450969, 19.489182), 'to': (40.4462, 19.4943)},
        # The boulevard from Sheshi i Flamurit past the Muradie Mosque to
        # Teatri Petro Marko as a city street: granite kerbs, paved
        # sidewalks, palms and benches (vlore_boulevard.py).
        'boulevard': {'from': (40.47045, 19.49112), 'to': (40.46455, 19.49030)},
        'scenery_clearances': [
            ((40.47210, 19.49228), (42, 66)),  # the modeled Muradie street fronts
            ((40.47020, 19.49190), (26, 40)),  # and on Ismet Cakerri, on the way home
            ((40.42090, 19.48733), (63, 67)),  # rock and tunnel portals
        ],
        'landmarks': [
            # Independence Monument at its OSM node, "1912" and the group
            # facing the circuit; the park's scattered trees keep clear, and
            # no corner board stands between it and the grid (open_view).
            {'id': 'independence', 'll': (40.47067, 19.49066), 'yaw': -44.3,
             'clear_half': (14, 14), 'open_view': 75.0},
            # The great flag stands beside it on the square (placed, not mapped).
            {'id': 'flagpole_big', 'll': (40.470543, 19.49083), 'yaw': -44.3,
             'clear_half': (8, 8)},
            {'id': 'muradie_mosque', 'll': (40.46907, 19.49087), 'yaw': -72,
             'clear_half': (21, 27)},
            {'id': 'vlora_house', 'll': (40.469837, 19.490869), 'yaw': -90,
             'clear_half': (15, 15)},
            # Centre spot of the mapped pitch; the main stand's facade faces
            # west across its plaza to the boulevard (OSM axis 96.8 deg).
            # Built a third larger than life (landmarks.gd SCALE) to read
            # from the road; its keepout grows with it.
            {'id': 'petro_marko', 'll': (40.46488, 19.49068), 'yaw': 72,
             'offset_x': -9, 'clear_half': (36, 33)},
            {'id': 'skela_roundabout', 'll': (40.454502, 19.486624), 'yaw': 0, 'island': 20.5},
            # The island at Sheshi i Flamurit the race turns round just past
            # the line: the planted north tip of the block between the
            # boulevard and the Muradie street, east of the monument.
            {'id': 'flag_square_island', 'll': (40.470548, 19.491296), 'yaw': 0, 'island': 13.0,
             'clear_half': (14, 14)},
            # The lion fountain on the island at the Konomi split, its mouth
            # toward the traffic coming down the shore road; the plane tree
            # (rrapi) behind it in the gore.
            {'id': 'rrapi_lion', 'll': (40.431001, 19.494064), 'yaw': -41.4, 'clear_half': (8, 8)},
            {'id': 'rrapi_tree', 'll': (40.430371, 19.493851), 'yaw': 0, 'clear_half': (9, 9)},
            # Set back from the 11 m carriageways round Sheshi Pavarsia.
            {'id': 'skela_corner', 'll': (40.45471, 19.48712), 'yaw': 76,
             'offset_x': 4.5, 'clear_half': (18, 27)},
            {'id': 'lungomare_gateway', 'll': (40.45228, 19.48812), 'yaw': 123,
             'clear_half': (29, 27)},
            # Paragliders circling high over Lungomare and the shore road;
            # local +X runs down the coast, +Z out over the bay.
            {'id': 'lungomare_paragliders', 'll': (40.4477952, 19.4902893), 'yaw': -67},
            {'id': 'waterfront_courts', 'll': (40.42871, 19.49157), 'yaw': -33,
             'offset_x': 20, 'offset_y': 1.15, 'offset_z': 21, 'clear_half': (60, 77)},
            {'id': 'vlore_municipality', 'll': (40.47458, 19.49335), 'yaw': -32,
             'offset_z': 8, 'clear_half': (31, 27)},
            # A fifth larger than the mapped stadium (landmarks.gd SCALE).
            {'id': 'flamurtari', 'll': (40.456086, 19.488786), 'yaw': -6.8, 'clear_half': (112, 100)},
            # The Independence Museum where it stands, in the park below
            # Sheshi Pavarsia; the road swings through the park past its
            # balcony ('detour' above), and busts of the signers of the
            # Declaration of Independence stand in an arc before it.
            {'id': 'independence_museum', 'll': (40.45218, 19.48528), 'yaw': -87.0,
             'clear_half': (26, 26), 'open_view': 60.0},
            # Kuzum Baba hill (Kodra e Kuzum Babait, 88 m): the Bektashi
            # temple on the summit, its tower facade facing west down the hill
            # (OSM way 1222923149, 22 x 27.5 m, turned 7.8 deg), and the
            # green-domed tomb on the western brow (OSM node 6436869917).
            {'id': 'kuzum_baba_tekke', 'll': (40.467274, 19.494629), 'yaw': 97.8,
             'clear_half': (24, 24)},
            {'id': 'kuzum_baba_turbe', 'll': (40.467831, 19.4929881), 'yaw': 90,
             'clear_half': (8, 8)},
        ],
        # Replace mapped landmark outlines and open the stadium's frontage
        # by omitting the two buildings that flank its plaza.
        'landmark_buildings': [1237374187, 1237374188, 1237374189, 1237374190, 1003616059,
                               1083265737, 1083173083, 533052049, 731109970, 491621848, 776920597,
                               1222923149],
        # Lungomare: from Sheshi Pavarsia past the museum to the end of the
        # promenade. Sea on one side (palms), cafés and 10-15 storey blocks on the other.
        'seafront': {'from': (40.450969, 19.489182), 'to': (40.4462, 19.4943),
                     'levels': (10, 15), 'frontage': 140},
        # Start and finish on one line just before Sheshi i Flamurit, on the
        # short straight where the way home comes off the Muradie street
        # toward the square: the monument stands ahead, within 30 degrees,
        # over the whole grid and the run-in to the finish; the race opens
        # with the turn round the square's island and a finished car runs on
        # round it, past the monument (finish_line.place_line_at).
        'start_line': {'ll': (40.470644, 19.491528)},
        # The Muradie street on the way home: setts between low plaster
        # houses (track.json stone_street; MuradieStreet), up to the line.
        'stone_street': ((40.469919, 19.491900), (40.470480, 19.491900)),
        # Where Dhimitër Konomi comes down to the shore road (Rrapi): the
        # carriageways part with an island between, so the run to the tunnel
        # cannot drift up Konomi. ((lat, lon), radius m) in track.json "splits".
        'splits': [((40.432619, 19.494553), 50.0)],
        'sea': True,
        'style': 'seaside',
    },
    'berat': {
        'name': 'Berat',
        'origin': (40.6965, 19.9560),          # mid-loop, on the Osum between Gorica and the Bilçë bridge
        'near_km': 4.5, 'far_km': 24.0,
        'osm_radius': 2800,
        'building_radius': 2600, 'prop_radius': 2600,
        'half_width': 9.0,
        'exclude_pedestrian': True,
        # A lap with the Osum alongside the whole way. From Gorica, west
        # along Rruga Shpiragu under the Gorica houses with Mangalem and the
        # castle across the river, over the SH74 bridge, back east on Rruga
        # Antipatrea under Mangalem, south-east down Rruga Shëtitorja Osumi to
        # Ura e Bilçës, then north-west on the riverside road of the left bank
        # back to Gorica.
        'waypoints': [
            (40.70350, 19.94720),   # Ishull, Gorica: Mangalem across the river
            (40.70250, 19.94300),   # Rruga Shpiragu under Gorica
            (40.70225, 19.93950),   # Rruga Shpiragu, west
            (40.70300, 19.93762),   # the SH74 bridge
            (40.70343, 19.94000),   # Rruga Staver Naço
            (40.70410, 19.94650),   # Rruga Antipatrea under Mangalem
            (40.70330, 19.95280),   # Rruga Shëtitorja Osumi
            (40.69634, 19.95975),   # Shëtitorja Osumi, south-east
            (40.69209, 19.96936),
            (40.68780, 19.97610),   # Ura e Bilçës
            (40.68629, 19.97050),   # the riverside road on the left bank
            (40.69020, 19.96497),
            (40.69231, 19.95825),
            (40.69729, 19.95446),   # north-west along the Osum to Gorica
            (40.69911, 19.95340),
        ],
        # Start/finish on Ishull in Gorica, 120 m before the Gorica bridge:
        # the grid looks up the Osum at Mangalem's windows and the castle.
        'finish_before': {'ll': (40.70283, 19.94478), 'metres': 120.0},
        'river': {'way_name': 'Osum', 'width': 46.0},
        # The quarters of a thousand windows: every mapped house in them is
        # built as a Berat house (old_quarters.py), not a generic block.
        'old_quarters': {
            'mangalem': [(40.7041, 19.9446), (40.7046, 19.9532), (40.7062, 19.9541), (40.7076, 19.9526),
                         (40.7087, 19.9497), (40.7078, 19.9465), (40.7058, 19.9443)],
            'gorica': [(40.7034, 19.9442), (40.7036, 19.9507), (40.7016, 19.9512), (40.6995, 19.9478),
                       (40.6994, 19.9440), (40.7010, 19.9430)],
            'kala': 'way:426996540',
        },
        # Pines and scrub on the castle hill round Mangalem and on the slope
        # above Gorica.
        'woods': [
            {'poly': [(40.7040, 19.9405), (40.7046, 19.9470), (40.7062, 19.9480), (40.7090, 19.9490), (40.7100, 19.9520),
                      (40.7125, 19.9505), (40.7128, 19.9420), (40.7085, 19.9392), (40.7055, 19.9398)]},
            # The cliff under the castle's southern spur, above the river road.
            {'poly': [(40.7044, 19.9444), (40.7046, 19.9468), (40.7058, 19.9474), (40.7072, 19.9478), (40.7080, 19.9466),
                      (40.7066, 19.9450), (40.7050, 19.9442)], 'every': 320.0, 'in_quarters': True},
            {'poly': [(40.7010, 19.9402), (40.6995, 19.9438), (40.6986, 19.9488), (40.6978, 19.9522), (40.6958, 19.9506),
                      (40.6960, 19.9430), (40.6982, 19.9394)]},
        ],
        'landmarks': [
            # Kalaja e Beratit, built from its mapped walls (berat_castle.py);
            # the river builds Ura e Goricës from its mapped footbridge.
            {'id': 'castle_berat', 'll': (40.70804, 19.94609), 'yaw': 0},
        ],
        'style': 'old',
        'palette': 'old',
    },
    'gjirokaster': {
        'name': 'Gjirokastër',
        'origin': (40.0760, 20.1395),          # old bazaar below the castle
        'near_km': 4.5, 'far_km': 24.0,
        'osm_radius': 3000,
        'building_radius': 2600, 'prop_radius': 2600,
        'half_width': 7.5,
        # The climb and the descent keep their real 13 % grades, and the
        # ground is banked up to the road where the profile holds it above.
        'max_grade': 0.135,
        'fill_terrain': True,
        # A lap from the valley floor up to the Old Bazaar under the castle and
        # back down: south-west down Rruga 18 Shtatori, the climb up Rruga
        # Doktor Vasil Laboviti, east through the bazaar past the Bazaar
        # Mosque, down Rruga Gjin Zenebishti under the castle's north walls to
        # the SH4 roundabout, then north-west along the SH4 back to 18 Shtatori.
        'waypoints': [
            (40.082331, 20.141856),   # Rruga 18 Shtatori, south-west
            (40.079120, 20.137898),   # round the roundabout and up Rruga Doktor Vasil Laboviti
            (40.077076, 20.137321),
            (40.075267, 20.137403),   # up into the old town
            (40.074010, 20.137733),   # Rruga Ismail Kadare by the Bazaar Mosque
            (40.074056, 20.138793),   # Qafa e Pazarit, the bazaar crossroads; Rruga Gjin Bue Shpata
            (40.074047, 20.139853),   # along the foot of the castle
            (40.074616, 20.141267),   # Rruga Muzafer Asqeri
            (40.075367, 20.143034),   # Rruga Pazari i Vjetër, down the cobbles
            (40.076950, 20.145272),
            (40.076525, 20.147510),   # Rruga Gjin Zenebishti
            (40.077221, 20.149972),   # to the SH4 roundabout
            (40.079328, 20.149266),   # the SH4, north-west
            (40.082729, 20.145932),
        ],
        # Start/finish on Rruga 18 Shtatori 160 m before the roundabout at the
        # foot of the climb: the grid looks south-west at the castle on its ridge.
        'finish_before': {'ll': (40.080160, 20.138192), 'metres': 160.0},
        # The old town's setts: from the top of Doktor Vasil Laboviti through
        # the bazaar and down Rruga Pazari i Vjetër to the asphalt of Gjin
        # Zenebishti (track.json "setts": entry and exit on the lap).
        'setts': [(40.077673, 20.137309), (40.077519, 20.146050)],
        # The stone city: every mapped house on the slopes round the castle is
        # built as a Gjirokastër tower house (old_quarters.py, style "stone").
        'old_quarters': {
            'old_town': [(40.077357, 20.129487), (40.077809, 20.134199), (40.077447, 20.136555), (40.077718, 20.138086),
                         (40.077266, 20.140442), (40.077718, 20.143034), (40.078351, 20.144801), (40.078623, 20.147157),
                         (40.077357, 20.148688), (40.074643, 20.147982), (40.072563, 20.145154), (40.069217, 20.143034),
                         (40.067137, 20.139500), (40.067137, 20.134199), (40.070393, 20.129487)],
        },
        'quarter_style': 'stone',
        # Pines and cypresses on the castle hill's slopes below the walls, and
        # the gardens' trees between the old town's houses.
        'woods': [
            {'poly': [(40.0742, 20.1386), (40.0735, 20.1376), (40.0722, 20.1368), (40.0708, 20.1362), (40.0700, 20.1372),
                      (40.0712, 20.1392), (40.0728, 20.1412), (40.0738, 20.1428), (40.0748, 20.1426), (40.0746, 20.1405)],
             'in_quarters': True, 'every': 260.0},
            {'poly': [(40.077357, 20.129487), (40.077809, 20.134199), (40.077447, 20.136555), (40.077718, 20.138086),
                      (40.077266, 20.140442), (40.077718, 20.143034), (40.078351, 20.144801), (40.078623, 20.147157),
                      (40.077357, 20.148688), (40.074643, 20.147982), (40.072563, 20.145154), (40.069217, 20.143034),
                      (40.067137, 20.139500), (40.067137, 20.134199), (40.070393, 20.129487)],
             'in_quarters': True, 'every': 520.0},
        ],
        # Built by GjirokasterCastle and GjirokasterHeritage, not as generic
        # blocks or houses: the Bazaar Mosque, the clock tower, the castle's
        # halls and museums, Zekate House.
        'landmark_buildings': [179802810, 468405002, 1115516086, 468405007, 468405008, 468405010, 468405013, 240627391],
        'landmarks': [
            # Kalaja e Gjirokastrës, from its mapped walls (gjirokaster_castle.py).
            {'id': 'castle_gjirokaster', 'll': (40.07350, 20.13950), 'yaw': 0},
            # Xhamia e Pazarit (1757) over the bazaar crossroads, turned to its
            # mapped walls; its portico looks north-west onto Rruga Ismail Kadare.
            {'id': 'bazaar_mosque', 'll': (40.073897, 20.138000), 'yaw': 29.0, 'clear_half': (12, 12)},
            # Çerçiz Topulli on his plinth in the square named for him.
            {'id': 'cerciz_topulli', 'll': (40.074743, 20.140101), 'yaw': 0, 'clear_half': (4, 4)},
            # Zekate House on the Palorto slope, its twin towers looking
            # north-east over the town toward the climb.
            {'id': 'zekate_house', 'll': (40.074868, 20.132357), 'yaw': -44.0, 'clear_half': (14, 14)},
        ],
        'style': 'stone',
        'palette': 'stone',
    },
    'shkoder': {
        'name': 'Shkodër',
        'origin': (42.0640, 19.5110),          # Sheshi Perash, the middle of the centre loop
        'near_km': 4.5, 'far_km': 24.0,
        # The lap reaches Rozafa and the Buna/lake shore, 2.5 km south-west.
        'osm_radius': 3400,
        'building_radius': 1500,
        'half_width': 10.0,
        'exclude_pedestrian': True,
        # A 7.7 km loop from the centre round Rozafa's hill and back: Sheshi
        # Demokracia and Rruga Studenti, Bulevardi Zogu I and Rruga Mbreti
        # Gent south-west, Rruga Pazarit down to the roundabout at the castle's
        # west foot by the Buna bridge, Rruga Agron and Rruga Bexhene under its
        # south side along the Drin, over the saddle and up Rruga 9 Nuset and
        # Rruga e Terzive, Bulevardi Mehmet Pashë Plaku east to Sheshi Perash,
        # Rruga Edith Durham and Bulevardi Skënderbeu north, Rruga Teuta past
        # the Ebu Bekr mosque back to the square.
        'waypoints': [
            (42.0679, 19.5121),       # Sheshi Demokracia, by Teatri Migjeni
            (42.0669, 19.5108),       # Rruga Studenti
            (42.0584, 19.5029),       # Zogu I meets Mehmet Pashë Plaku
            (42.055731, 19.500353),   # Rruga Mbreti Gent
            (42.051467, 19.495057),   # Rruga Pazarit
            (42.04495, 19.48985),     # the roundabout by Ura e re e Bunës
            (42.043723, 19.491029),   # Rruga Agron into Rruga Bexhene
            (42.044376, 19.494633),   # Rruga Bexhene, under the castle, by the Drin
            (42.052399, 19.504233),   # Rruga e Terzive
            (42.0585, 19.5055),       # Bulevardi Mehmet Pashë Plaku
            (42.0601, 19.5097),
            (42.0612, 19.5128),       # Sheshi Perash
            (42.0631, 19.5157),       # Rruga Edith Durham
            (42.0644, 19.5172),       # Durham meets Skënderbeu
            (42.0660, 19.5150),       # Bulevardi Skënderbeu
            (42.0675, 19.5130),       # Rruga Teuta
        ],
        # Two Bexhene segments do not meet in OSM at the castle saddle, so the
        # router zig-zags there; the race road takes one curve over it.
        'shortcuts': [
            {'from': (42.04634, 19.49692), 'via': [(42.04722, 19.49790)], 'to': (42.04806, 19.49905)},
        ],
        # Round the acute Zogu I / Mehmet Pashë Plaku corner so the 20 m road
        # does not fold over itself.
        'repair_bends': True,
        'finish_before': {'ll': (42.06825, 19.51200), 'metres': 100.0},
        'landmarks': [
            {'id': 'rozafa', 'll': (42.04652, 19.49355), 'yaw': 0},
            {'id': 'mosque', 'll': (42.06776, 19.51396), 'yaw': 0},
            {'id': 'flagpole', 'll': (42.06860, 19.51160), 'yaw': 0},
        ],
        'lake': True,
        'style': 'old',
        'palette': 'tirana',
    },
    'korce': {
        'name': 'Korçë',
        'origin': (40.6200, 20.7800),          # between the cathedral square and Rruga 1 Maji
        'near_km': 4.5, 'far_km': 24.0,
        'half_width': 9.0,
        'exclude_pedestrian': True,
        # A 3.1 km loop through the centre: down Bulevardi Republika past
        # Mësonjëtorja and the Resurrection Cathedral on its square, round the
        # roundabout onto Bulevardi Fan Noli, north-west past the Old Bazaar,
        # Rruga Edit Durham and Sheshi i Teatrit by the Çajupi theatre, up
        # Rruga Midhi Kostani, a short stretch of Rruga Teli Samsuri, then
        # Rruga 1 Maji and Rruga Raqi Qirinxhi back across the grid of villas
        # to Republika.
        'waypoints': [
            (40.61850, 20.78258),   # Bulevardi Republika, southbound
            (40.61606, 20.78018),   # the cathedral square, Luftëtari Kombëtar
            (40.61520, 20.77830),   # Bulevardi Fan Noli, north-west of the roundabout
            (40.61700, 20.77590),   # Fan Noli by the Old Bazaar
            (40.61812, 20.77650),   # Rruga Edit Durham
            (40.61880, 20.77720),   # Sheshi i Teatrit
            (40.62050, 20.77630),   # Rruga Midhi Kostani
            (40.62360, 20.77350),   # Midhi Kostani, north
            (40.62497, 20.77358),   # Rruga Teli Samsuri
            (40.62380, 20.77560),   # Rruga 1 Maji
            (40.62050, 20.78040),   # Rruga Raqi Qirinxhi
        ],
        # Start/finish on Republika, 100 m before the square and the cathedral:
        # the grid looks down the boulevard at the domes and bell towers.
        'finish_before': {'ll': (40.616193, 20.780096), 'metres': 100.0},
        # Both landmarks in view from the boulevard both ways and across the
        # square: buildings whose roofs cross a driver's line of sight to the
        # cathedral's domes and towers or to Mësonjëtorja are left out.
        'sightlines': [
            {'eyes': [(40.61902, 20.78282), (40.61794, 20.78237), (40.61700, 20.78130), (40.61640, 20.78060)],
             'targets': [((40.615718, 20.780848), 18.0), ((40.616464, 20.780262), 5.0)]},
            {'eyes': [(40.61464, 20.77931), (40.61530, 20.77960), (40.61580, 20.77990)],
             'targets': [((40.615718, 20.780848), 18.0), ((40.616464, 20.780262), 5.0)]},
        ],
        'landmarks': [
            # Katedralja Ngjallja e Krishtit (OSM way 1165161082), its curved
            # portico, steps and twin bell towers facing the square and the
            # boulevard (west-north-west).
            {'id': 'korce_cathedral', 'll': (40.615718, 20.780848), 'yaw': 59.0,
             'clear_half': (26, 26)},
            # Mësonjëtorja, the first Albanian school (1887), now the National
            # Museum of Education (OSM way 461159519). Brought 42 m through
            # the garden toward Republika, its oriel front turned to the boulevard,
            # so the house reads from the race (a racing-game adaptation).
            {'id': 'mesonjetorja', 'll': (40.616704, 20.779866), 'yaw': -128.0,
             'offset_x': 33.2, 'offset_z': 26.0, 'clear_half': (16, 16), 'open_view': 26.0},
            # Luftëtari Kombëtar (Odhise Paskali, 1932) on the cathedral square.
            {'id': 'national_warrior', 'll': (40.616193, 20.780096), 'yaw': 59.0,
             'offset_x': -3.0, 'offset_z': -2.0, 'clear_half': (5, 5)},
            # Xhamia e Iliaz Mirahorit (1494) by the Old Bazaar.
            {'id': 'mosque', 'll': (40.615862, 20.775402), 'yaw': 0},
        ],
        'landmark_buildings': [1165161082, 461159519, 197795957],
        'style': 'old',
        'palette': 'old',
    },
    'tetove': {
        'name': 'Tetovë',
        'origin': (42.0100, 20.9710),          # centre, by the Painted Mosque
        'near_km': 4.5, 'far_km': 24.0,
        'osm_radius': 3000,
        'building_radius': 2600, 'prop_radius': 2600,
        'half_width': 8.0,
        'exclude_pedestrian': True,
        # A lap of the old town from the central roundabout: south-west down
        # Ilindenska over the Pena beside the Painted Mosque and the Bey's
        # hammam, west on Gostivarska, north up Ljubotenska past the walls of
        # Arabati Baba Tekke, down M. Baftijari into the Charshija, over
        # Charshija Bridge and back east through the town to the square.
        'waypoints': [
            (42.008146, 20.969459),   # Ilindenska, south-west (its own carriageway)
            (42.006835, 20.968173),
            (42.005659, 20.967069),   # over the Pena by the Painted Mosque
            (42.004284, 20.965553),
            (42.002946, 20.961295),   # Gostivarska, west
            (42.002584, 20.958141),   # Ljubotenska, north past Arabati Baba Tekke
            (42.004936, 20.958869),
            (42.007830, 20.960082),   # M. Baftijari down to the Charshija
            (42.009096, 20.960931),
            (42.009910, 20.961780),   # Gjorce Charshija
            (42.009973, 20.962629),   # Charshija Bridge
            (42.010362, 20.964206),   # Radovan Conikj, east
            (42.010723, 20.966390),   # Kuzman Josifovski Pitu
            (42.011311, 20.969180),   # Todor Cipovski Merdzhan, round the central roundabout
        ],
        # Start/finish on Ilindenska 220 m before the Pena bridge: the grid
        # looks down the boulevard at the Painted Mosque's minaret.
        'finish_before': {'ll': (42.006093, 20.967555), 'metres': 220.0},
        # The Pena in its walled bed through the town (river.py).
        'river': {'way_name': 'Shkumbin', 'width': 20.0},
        # The old Charshija round Charshija Bridge and the houses of the
        # tekke: Ottoman houses on their footprints (old_quarters.py).
        'old_quarters': {
            'charshija': [(42.011718, 20.959596), (42.011899, 20.964206), (42.009005, 20.964752), (42.007603, 20.963721), (42.007423, 20.960021)],
            'tekke': 'way:445676243',
        },
        # Built by TetoveHeritage, not as generic blocks: the Painted Mosque,
        # the Bey's hammam.
        'landmark_buildings': [241085465, 445672540],
        'landmarks': [
            # Xhamia e Larme (Šarena Džamija, 1438/1833) on the Pena's bank,
            # its painted portico toward the bridge.
            {'id': 'painted_mosque', 'll': (42.005758, 20.966742), 'yaw': -56.0, 'clear_half': (16, 16)},
            # Hamami i Beut (15th c.) beside it, its row of domes along the river.
            # The mapped Pena runs along its wall and the race road meets its
            # end: moved 15 m up the bank, clear of the game's wider river and
            # road (corners >= 11.5 m from the river line, 12 m from the race line).
            {'id': 'bey_hamam', 'll': (42.006247, 20.967373), 'yaw': -52.0, 'offset_x': 2.9, 'offset_z': -15.0,
             'clear_half': (15, 15)},
            # Arabati Baba Tekke: the compound's wall, gate and türbe
            # (tetove_heritage.py); its houses are an old quarter.
            {'id': 'arabati_tekke', 'll': (42.003675, 20.957344), 'yaw': 0},
            # Tetovo Kale on Baltepe above the town.
            {'id': 'tetove_kale', 'll': (42.019570, 20.960252), 'yaw': 0},
        ],
        'style': 'old',
    },
    'prishtine': {
        'name': 'Prishtinë',
        'origin': (42.6600, 21.1620),          # centre, between the boulevard and the library
        'near_km': 4.5, 'far_km': 24.0,
        'osm_radius': 2600,
        'building_radius': 2400, 'prop_radius': 2400,
        'half_width': 9.0,
        'exclude_pedestrian': True,
        # A 4.2 km lap of the centre round the pedestrian Bulevardi Nëna
        # Terezë: south down Agim Ramadani past the Çarshi Mosque, the
        # National Theatre, the Government and the National Library across
        # the campus; west on Eqrem Çabej to the Cathedral of Saint Mother
        # Teresa; Bulevardi Bill Klinton, north up Robert Doll and Ukshin
        # Hoti; Luan Haradinaj past the Grand Hotel, NEWBORN and the Palace
        # of Youth and Sports; Migjeni and UÇK back to Agim Ramadani, with
        # the Clock Tower and the old town's mosques beyond it.
        'waypoints': [
            (42.666541, 21.164932),   # Agim Ramadani, southbound carriageway, by the Çarshi Mosque
            (42.664598, 21.165030),   # past the Government and the National Theatre
            (42.661990, 21.164921),
            (42.659192, 21.164507),   # the National Library across the campus
            (42.656639, 21.164237),
            (42.655283, 21.161884),   # Eqrem Çabej, westbound
            (42.655699, 21.159032),   # Bulevardi Bill Klinton at the cathedral
            (42.655605, 21.157369),
            (42.656600, 21.154958),   # Robert Doll, north
            (42.658253, 21.154755),   # Ukshin Hoti, north-east
            (42.659095, 21.156788),
            (42.660496, 21.158493),   # Luan Haradinaj past NEWBORN
            (42.662604, 21.160031),
            (42.664139, 21.160711),   # Migjeni
            (42.665670, 21.161796),   # UÇK, east
            (42.666329, 21.164078),
        ],
        # Start/finish on Luan Haradinaj, 170 m before NEWBORN: the Grand
        # Hotel on the right, the letters and the Palace of Youth ahead.
        'finish_before': {'ll': (42.660799, 21.158803), 'metres': 170.0},
        # The library's domes from Agim Ramadani and Eqrem Çabej, the
        # cathedral's bell tower down Eqrem Çabej.
        'sightlines': [
            {'eyes': [(42.661990, 21.164921), (42.659192, 21.164507), (42.657218, 21.164289), (42.655295, 21.164105)],
             'targets': [((42.657509, 21.162326), 10.0)]},
            {'eyes': [(42.655025, 21.163678), (42.655283, 21.161884), (42.655620, 21.159608)],
             'targets': [((42.657509, 21.162326), 10.0), ((42.656283, 21.159316), 30.0)]},
            {'eyes': [(42.661303, 21.159316), (42.660496, 21.158493), (42.659908, 21.157852)],
             'targets': [((42.660726, 21.158506), 2.5), ((42.660292, 21.158073), 1.0)]},
        ],
        # Built by PrishtineLandmarks, not as generic blocks.
        'landmark_buildings': [124951398, 105555618, 206455042, 1366369553, 380558378, 428466385, 124899257],
        'landmarks': [
            # Biblioteka Kombëtare (Andrija Mutnjaković, 1982): cubes under 99
            # white domes, wrapped in a metal lattice.
            {'id': 'national_library', 'll': (42.657509, 21.162326), 'yaw': -35.0, 'clear_half': (44, 44)},
            # Katedralja Shën Nënë Tereza (2017): the nave along the
            # boulevard, its bell tower over the corner with Bill Klinton.
            {'id': 'prishtine_cathedral', 'll': (42.656283, 21.159316), 'yaw': 158.0, 'clear_half': (40, 40)},
            # NEWBORN (2008), the letters repainted every year. Its mapped spot
            # (42.660752, 21.158414) is 22 m back across the plaza; the game
            # brings it 8 m nearer, just beyond the barrier, square to the road.
            {'id': 'newborn', 'll': (42.660726, 21.158506), 'yaw': -127.0, 'clear_half': (11, 14)},
            # Grand Hotel Prishtina: the 13-storey slab with its rooftop sign.
            {'id': 'grand_hotel', 'll': (42.659903, 21.160111), 'yaw': 19.0, 'clear_half': (34, 34)},
            # Sahat Kulla (19th c.), 26 m, in the old town.
            {'id': 'sahat_kulla', 'll': (42.666738, 21.167273), 'yaw': -45.0, 'clear_half': (4, 4)},
            # Xhamia e Çarshisë (the Stone Mosque, 1389) beside Agim Ramadani.
            {'id': 'carshi_mosque', 'll': (42.665528, 21.165453), 'yaw': 195.0, 'clear_half': (12, 12)},
            # Xhamia e Jashar Pashës (1834) by the Museum of Kosovo.
            {'id': 'jashar_pasha_mosque', 'll': (42.666032, 21.166408), 'yaw': 202.0, 'clear_half': (12, 9)},
            # Burri i Ulur, the bronze of a man sitting cross-legged, after
            # Faik Rexhepi in the 1990 protests. It sits on the boulevard
            # (OSM node 14420807970, 185 m from the lap); the game moves it to
            # Luan Haradinaj's pavement 20 m before NEWBORN, facing the road.
            {'id': 'sitting_man', 'll': (42.660292, 21.158073), 'yaw': -128.9, 'clear_half': (3, 3)},
            # Skanderbeg on his horse at the head of the boulevard.
            {'id': 'prishtine_skanderbeg', 'll': (42.663450, 21.163750), 'yaw': 180.0, 'clear_half': (5, 5)},
        ],
        # Socialist-era and newer blocks under flat roofs.
        'style': 'modern',
    },
}

ROUTABLE = {
    'motorway', 'trunk', 'primary', 'secondary', 'tertiary', 'unclassified', 'residential',
    'motorway_link', 'trunk_link', 'primary_link', 'secondary_link', 'tertiary_link',
    'living_street', 'service', 'pedestrian', 'road',
}
# cost multiplier when routing: prefer big streets
ROUTE_COST = {
    'motorway': 1.0, 'trunk': 1.0, 'primary': 1.0, 'secondary': 1.05, 'tertiary': 1.15,
    'unclassified': 1.4, 'residential': 2.2, 'living_street': 2.6, 'service': 4.0, 'pedestrian': 2.0, 'road': 2.0,
    'motorway_link': 1.2, 'trunk_link': 1.2, 'primary_link': 1.2, 'secondary_link': 1.3, 'tertiary_link': 1.4,
}
ROAD_WIDTH = {
    'motorway': 14, 'trunk': 12, 'primary': 11, 'secondary': 9, 'tertiary': 8, 'unclassified': 6, 'residential': 6,
    'living_street': 5, 'service': 4, 'pedestrian': 6, 'road': 6, 'motorway_link': 7, 'trunk_link': 7,
    'primary_link': 7, 'secondary_link': 6, 'tertiary_link': 6, 'footway': 2, 'path': 1.5, 'cycleway': 2.5, 'track': 3,
}
