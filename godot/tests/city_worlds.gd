extends Node
## Load each real city through the production race scene, including terrain and GLBs.

func _ready() -> void:
	Quality.set_preset("low")
	Game.race_opts.reverse = false
	var count := 0
	# CITY=tetove limits the run to one city.
	var only := OS.get_environment("CITY")
	for city in Data.CITIES:
		if not FileAccess.file_exists("res://assets/cities/%s/track.json" % city.id):
			continue
		if only != "" and city.id != only:
			continue
		Game.race_opts.city = city.id
		var scene: RaceScene = load("res://scenes/race.tscn").instantiate()
		add_child(scene)
		scene.set_process(false)
		assert(scene.cars.size() == 6 and scene.track.L > 1000)
		assert(scene.terrain != null and scene.buildings != null and scene.road != null)
		assert(scene.road.get_node_or_null("RoadsideBarriers") != null, "road edges should be visible")
		var pines := scene.get_node_or_null("PineForest") as Node3D
		assert(pines != null and pines.get_script() != null, "race scene should contain the scripted pine forest")
		var planted: Array = pines.get("planted_transforms")
		if city.id == "tirane":
			assert(planted.size() > 0 and planted.size() <= 16, "low quality should plant a bounded number of mapped pines")
			print("PINE FOREST: ", planted.size(), " mapped trees, low quality")
			for transform: Transform3D in planted:
				var p := transform.origin
				assert(scene.track.dist_to(p.x, p.z) >= scene.track.half_w + 14.5, "pines must remain outside the road and barriers")
				assert(absf(p.y - scene.terrain.height_at(p.x, p.z)) < 0.1, "pines must stand on terrain")
			var landmark_root: Node = null
			for child in scene.props.get_children():
				if child is Landmarks:
					landmark_root = child
					break
			assert(landmark_root != null)
			assert(landmark_root.get_node_or_null("skanderbeg/SkanderbegBronze") != null, "the square needs its detailed equestrian monument")
			var stadium := landmark_root.get_node_or_null("air_albania/AirAlbaniaStadium/AirAlbaniaArchitecture") as MeshInstance3D
			assert(stadium != null and stadium.mesh != null, "the Air Albania stadium must load in Tirana")
			assert(stadium.mesh.get_aabb().size.y >= 111.0, "the stadium's corner tower should be visible at realistic height")
			var plaza := landmark_root.get_node_or_null("plaza_tower/PlazaTower/PlazaTowerArchitecture") as MeshInstance3D
			assert(plaza != null and plaza.mesh != null, "Plaza hotel must load in Tirana")
			assert(plaza.mesh.get_aabb().size.y >= 84.0, "Plaza tower should have its approximately 85m height")
			assert(landmark_root.get_node_or_null("namazgja/ReligiousLandmark") != null, "Namazgja mosque must load in Tirana")
			assert(landmark_root.get_node_or_null("cathedral/ReligiousLandmark") != null, "Orthodox cathedral must load in Tirana")
			assert(landmark_root.get_node_or_null("prime_minister/CivicLandmark") != null, "Prime minister's office must load in Tirana")
			var mosaic := landmark_root.get_node_or_null("national_museum/CivicLandmark/MuseumMosaic") as MeshInstance3D
			assert(mosaic != null and mosaic.material_override != null, "Museum and mosaic must load in Tirana")
			assert((mosaic.mesh as QuadMesh).size.is_equal_approx(Vector2(37, 11)) and mosaic.position.z > 34.0, "Museum mosaic should keep its real proportions on the projecting frontage")
			var windows := landmark_root.get_node_or_null("national_museum/CivicLandmark/MuseumRecessedWindows") as MultiMeshInstance3D
			var piers := landmark_root.get_node_or_null("national_museum/CivicLandmark/MuseumPorticoPiers") as MultiMeshInstance3D
			var marble := landmark_root.get_node_or_null("national_museum/CivicLandmark/MuseumSideMasonry") as MultiMeshInstance3D
			assert(windows != null and windows.multimesh.instance_count == 22, "Museum's two side elevations should have recessed windows")
			assert(piers != null and piers.multimesh.instance_count == 7, "Museum should have a recessed columned entrance")
			assert(marble != null and marble.multimesh.mesh != null, "Museum side masonry must load")
			var stone := marble.multimesh.mesh.surface_get_material(0) as StandardMaterial3D
			assert(stone != null and stone.albedo_texture != null and stone.normal_enabled and stone.roughness_texture != null, "Museum marble needs color, normal and roughness maps")
			assert(scene.props.get_node_or_null("BllokuCafes") != null, "The Blloku route needs its café terraces")
			var trees: TiranaTrees = scene.props.vegetation
			var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/cities/tirane/props.json"))
			assert(trees.entries.size() == int(data.trees.size() * float(Quality.p.tree_mul)))
			var replaced := trees.entries.filter(func(entry: Dictionary): return entry.excluded)
			assert(replaced.size() == planted.size(), "pine replacements take exactly one broadleaf slot each")
			assert(trees.get_child_count() > 6 and trees.get_child_count() < 100,
				"the city keeps local batches and six moving tree pools")
		else:
			assert(planted.is_empty(), "the Tirana pilot must not change other cities")
		if FileAccess.file_exists("res://assets/cities/%s/water_near.bin" % city.id):
			# Open water: under the whole road and every edge of it, seabed
			# beneath it, land above it.
			assert(scene.sea != null and scene.sea.get_parent() == scene, "a city with baked water needs its sea")
			var surface := scene.terrain.water_surface
			assert(is_equal_approx(scene.sea.position.y, surface))
			for i in range(0, scene.track.M, 4):
				var x := scene.track.X[i]
				var z := scene.track.Z[i]
				assert(scene.track.Y[i] > surface + 0.3, "the road must stay above the sea")
				for side in [-1.0, 1.0]:
					var ex: float = x + scene.track.NX[i] * side * (scene.track.half_w + 8.0)
					var ez: float = z + scene.track.NZ[i] * side * (scene.track.half_w + 8.0)
					assert(not scene.terrain.is_water(ex, ez), "no open water beside the road")
					assert(scene.terrain.height_at(ex, ez) > surface, "the road's ground must stay dry")
			var wet := 0
			for k in scene.terrain.water_mask.size():
				if scene.terrain.water_mask[k] >= 128:
					wet += 1
					assert(scene.terrain.near_h[k] <= surface - 2.9, "seabed must sit well under the surface")
				else:
					assert(scene.terrain.near_h[k] >= surface + 0.24, "land must stay above the surface")
			assert(wet > 0)
			print("SEA: ", city.id, " surface ", surface, " m, ", wet, " water cells")
		if city.id == "shkoder":
			# The lap shares Tirana's street trees and city facades.
			var street_trees := scene.props.vegetation
			assert(street_trees != null and street_trees.name == "StreetTrees", "Shkodër plants the shared street trees")
			assert(street_trees.entries.size() > 0)
			assert(scene.buildings.facade_mat.shader == Buildings.FACADE_SHADER, "Shkodër uses the shared city facades")
			assert(scene.track.L > 7000.0 and scene.track.L < 8500.0, "the lap runs from the centre round Rozafa's hill, about 7.7 km")
			# Under the castle the lap runs beside the rivers: the Buna by the
			# bridge roundabout, the Drin below the south walls.
			var by_water := 0.0
			for k in range(0, scene.track.M, 5):
				var p := scene.track.pos(k * scene.track.ds, 0.0)
				var near_river := false
				for offset: Vector2 in [Vector2(-200, 0), Vector2(200, 0), Vector2(0, -200), Vector2(0, 200), Vector2(-140, -140), Vector2(140, 140), Vector2(-140, 140), Vector2(140, -140)]:
					near_river = near_river or scene.terrain.is_water(p.x + offset.x, p.z + offset.y)
				if near_river:
					by_water += scene.track.ds * 5.0
			assert(by_water > 600.0, "the lap runs within 200 m of the river for a while (%.0f m)" % by_water)
			var shk_marks: Node = null
			for child in scene.props.get_children():
				if child is Landmarks:
					shk_marks = child
			for id in ["mosque", "flagpole"]:
				var at := (shk_marks.get_node(id) as Node3D).global_position
				assert(scene.track.dist_to(at.x, at.z) > scene.track.half_w + 8.0, "landmark off the road: " + id)
			# Rozafa from its mapped outlines: curtain wall, gate, towers, ruins.
			var castle := shk_marks.get_node_or_null("rozafa/RozafaCastle") as RozafaCastle
			assert(castle != null, "Rozafa is built from its mapped outlines")
			assert(castle.merlons > 300 and castle.slits > 100, "the curtain wall is crenellated with arrow slits")
			for kind in ["gate", "tower", "citadel", "church", "minaret", "museum", "cistern", "ruin"]:
				assert(int(castle.built.get(kind, 0)) > 0, "Rozafa has its " + kind)
			assert(int(castle.built.tower) == 8 and int(castle.built.gate) == 1)
			var masonry := castle.get_node("CastleMasonry") as MeshInstance3D
			var box := masonry.get_aabb()
			assert(box.size.x > 250.0 and box.size.z > 200.0, "the walls ring the whole hilltop")
			assert(masonry.visibility_range_end >= 2500.0, "the castle stays in sight from the lap")
			assert(castle.get_node_or_null("CastleFlag") != null, "the flag flies over the citadel")
			var root := castle.get_parent() as Node3D
			var nearest_wall := INF
			for p: Array in JSON.parse_string(FileAccess.get_file_as_string(RozafaCastle.DATA)).wall:
				var world := root.position + Vector3(float(p[0]), 0, float(p[1]))
				nearest_wall = minf(nearest_wall, scene.track.dist_to(world.x, world.z))
			assert(nearest_wall > scene.track.half_w + 20.0, "the castle walls stand clear of the road (%.0f m)" % nearest_wall)
			assert(nearest_wall < 250.0, "the lap passes under the castle walls (%.0f m)" % nearest_wall)
			print("SHKODER: ", snappedf(scene.track.L, 1.0), " m lap, ", street_trees.entries.size(), " street trees; Rozafa ",
				castle.built, ", ", castle.merlons, " merlons")
		if city.id == "korce":
			_test_korce(scene)
		if city.id == "berat":
			_test_berat(scene)
		if city.id == "gjirokaster":
			_test_gjirokaster(scene)
		if city.id == "tetove":
			_test_tetove(scene)
		if city.id == "prishtine":
			_test_prishtine(scene)
		if city.id == "vlore":
			# Lungomare: palms on the sea side, on dry ground and clear of the
			# road; café terraces on the land side.
			var grove := scene.props.get_node_or_null("Palms")
			assert(grove != null, "Lungomare needs its palms")
			var mm := (grove.get_node("PalmTrunks") as MultiMeshInstance3D).multimesh
			assert(mm.instance_count >= 40, "a promenade's worth of palms")
			var baked: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/cities/vlore/props.json"))
			assert(mm.instance_count == baked.palms.size())
			# Headless rendering does not retain individual MultiMesh transforms.
			for palm in baked.palms:
				var at := Vector3(palm[0], palm[1], palm[2])
				assert(not scene.terrain.is_water(at.x, at.z), "palms stand on dry ground")
				assert(scene.track.dist_to(at.x, at.z) >= scene.track.half_w + 2.0, "palms stay off the road")
				assert(at.y > scene.terrain.water_surface, "palms stand above the sea")
			assert(scene.props.get_node_or_null("BllokuCafes") != null, "Lungomare needs its café terraces")
			print("LUNGOMARE: ", mm.instance_count, " palms")
			var ground := scene.props.get_node_or_null("SeafrontPromenade/PromenadeGround") as MeshInstance3D
			assert(ground != null and ground.mesh != null and ground.mesh.get_surface_count() == 1, "Lungomare needs its paving and lawns")
			# The landmarks: each model loads, stands off the road, and is in
			# sight of it (within 70 m of the race line).
			var marks: Node = null
			for child in scene.props.get_children():
				if child is Landmarks:
					marks = child
			var expected := {"flamurtari": "FlamurtariStadium", "independence": "IndependenceMonument",
				"independence_museum": "IndependenceHouse", "flagpole_big": "GreatFlag",
				"vlora_house": "VloreHeritage/VloraHouseFacade", "muradie_mosque": "VloreHeritage/MuradieMasonry",
				"petro_marko": "VloreCivic/PetroMarkoTheatre", "skela_roundabout": "VloreCivic/SkelaPlantedIsland",
				"lungomare_gateway": "VloreCivic/LungomareTwinWings", "waterfront_courts": "WaterfrontCourts/CourtSurfacesAndFixtures",
				"vlore_municipality": "VloreCivic/MunicipalityFacade", "lungomare_paragliders": "Paragliders/Paraglider0",
				"flag_square_island": "VloreCivic/SkelaPlantedIsland"}
			for id: String in expected:
				var root := marks.get_node(id) as Node3D
				assert(root.get_node_or_null(str(expected[id])) != null, "Vlorë landmark model missing: " + id)
			var facade := marks.get_node("flamurtari/FlamurtariStadium/MainFacade") as Node3D
			var front := facade.global_transform * Vector3(FlamurtariStadium.FRONT, 0, 0)
			var gap := scene.track.dist_to(front.x, front.z)
			assert(gap > scene.track.half_w + 30.0 and gap < 70.0, "the stadium facade faces the boulevard across its plaza")
			for id in ["independence", "independence_museum", "flagpole_big"]:
				var at := (marks.get_node(id) as Node3D).global_position
				var d := scene.track.dist_to(at.x, at.z)
				# The great flag stands on Flag Square, beside the turn round its island.
				var off := 8.0 if id == "flagpole_big" else 20.0
				assert(d > scene.track.half_w + off and d < 70.0, "landmark off the road and in sight of it: " + id)
			var flag := marks.get_node("flagpole_big/GreatFlag") as MeshInstance3D
			# The great flag: the national flag's texture (5:7) on a rippling cloth.
			var cloth := flag.material_override as ShaderMaterial
			var eagle := cloth.get_shader_parameter("flag_tex") as Texture2D
			assert(eagle != null and absf(float(eagle.get_width()) / eagle.get_height() - 1.4) < 0.01, "the great flag shows the eagle at 5:7")
			assert(is_equal_approx(float(cloth.get_shader_parameter("width")) / float(cloth.get_shader_parameter("height")), 1.4))
			# Paragliders circle high over the seafront and move.
			var flock := marks.get_node("lungomare_paragliders/Paragliders") as Paragliders
			assert(flock.gliders.size() >= 5, "paragliders over Lungomare")
			var before := flock.gliders[0].global_position
			flock._place(30.0)
			assert(flock.gliders[0].global_position.distance_to(before) > 20.0, "the paragliders fly")
			for glider in flock.gliders:
				var g := glider.global_position
				assert(g.y - scene.terrain.height_at(g.x, g.z) > 60.0, "paragliders fly high")
				assert(scene.track.dist_to(g.x, g.z) < 700.0, "paragliders in sight of the road")
			_test_vlore_circuit(scene, marks)
			print("VLORE LANDMARKS: stadium facade ", snappedf(gap, 0.1), " m from the race line")
		elif not FileAccess.file_exists("res://assets/cities/%s/water_near.bin" % city.id):
			assert(scene.sea == null, "inland cities have no sea")
		await get_tree().process_frame
		print("CITY WORLD: ", city.id, " loaded with six cars")
		Sfx.stop_all()
		scene.queue_free()
		await get_tree().process_frame
		count += 1
	print("CITY WORLDS: ", count, " loaded")
	get_tree().quit()


func _test_vlore_circuit(scene: RaceScene, marks: Node) -> void:
	var track := scene.track
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/cities/vlore/track.json"))
	assert(track.L > 8800.0 and track.L < 10400.0, "the Vlorë out-and-back stays near 9.5 km")
	# Out and back on the seafront road: two one-way carriageways of two
	# lanes, joined into one road (tests/vlore_one_road).
	assert(bool(data.get("one_way", false)) and int(data.get("lanes", 0)) == 2, "Vlorë is raced on one-way carriageways")
	assert(is_equal_approx(track.half_w, 5.5), "each carriageway is 11 m wide")
	assert(scene.road.surface_mat.get_shader_parameter("one_way") == true, "a dashed lane line, not a centre line, down each carriageway")
	# Outbound, from the line on Bulevardi Ismail Qemali past Kuzum Baba
	# down to the waterfront courts; back the same way after the far loop.
	var outbound := ["petro_marko", "flamurtari", "skela_roundabout", "independence_museum",
		"lungomare_gateway"]
	var prior := 0.0
	var first := {}
	for landmark: String in outbound:
		var at := (marks.get_node(landmark) as Node3D).position
		var passes := _passes(track, at)
		assert(passes.size() == 2, "the lap passes %s twice (%d)" % [landmark, passes.size()])
		assert(passes[0] > prior, "Vlorë outbound landmarks must be passed in order: " + landmark)
		prior = passes[0]
		first[landmark] = passes
	# The sports courts and their rock-armoured shore are on the far loop,
	# past the merge, before the tunnel.
	var courts := _passes(track, (marks.get_node("waterfront_courts") as Node3D).position)
	assert(courts.size() == 1 and courts[0] > prior, "the far loop passes the waterfront courts once")
	prior = courts[0]
	var entry := track.locate_xz(data.tunnel[0][0], data.tunnel[0][1]).x
	var exit := track.locate_xz(data.tunnel[1][0], data.tunnel[1][1]).x
	var turn := track.locate_xz(data.turnaround[0][0], data.turnaround[0][1]).x
	assert(prior < entry and entry + 70.0 < exit and exit < turn, "the far loop: tunnel, then the turnaround")
	var back := turn
	outbound.reverse()
	for landmark: String in outbound:
		var second: float = first[landmark][1]
		assert(second > back, "Vlorë return passes the landmarks in reverse order: " + landmark)
		back = second
	# A lap from the line just before Sheshi i Flamurit, round the square's
	# island, down past the Muradie Mosque and back, home through the Muradie
	# quarter to the same line: no sprint, no hidden turn.
	var mosque := _passes(track, (marks.get_node("muradie_mosque") as Node3D).position)
	assert(not track.sprint and not data.has("sprint"), "Vlorë is a lap with one line")
	assert(mosque.size() == 2 and mosque[0] < first["petro_marko"][0] and back < mosque[1],
		"the lap passes the mosque out and back")
	for probe in range(0, int(track.L), 50):
		assert(not track.hidden(float(probe)), "no part of the lap is hidden (%d m)" % probe)
	assert(scene.road.surface_mat.get_shader_parameter("finish_s") == -1.0, "one chequer: the line is the finish")
	var street: Array = data.stone_street
	var line := track.pos(0.0, 0.0)
	var to_street := Geometry2D.get_closest_point_to_segment(Vector2(line.x, line.z), Vector2(street[0][0], street[0][1]),
		Vector2(street[1][0], street[1][1])).distance_to(Vector2(line.x, line.z))
	assert(to_street < 45.0, "the line just past the top of the Muradie street (%.1f m)" % to_street)
	var gantry := scene.road.get_node_or_null("StartGantry") as StartGantry
	assert(gantry != null and gantry.span > 2.0 * track.half_w, "a gantry spans the line")
	var race := Race.new(track, {"laps": 1, "seed": 7})
	assert(race.laps == 1 and is_equal_approx(race.distance, track.L), "one lap is the whole run")
	# Sheshi Pavarsia can be gone round either side (tests/vlore_roundabout).
	assert(track.crossings.size() == 2, "both ways round Sheshi Pavarsia")
	# The museum: in view of the road it now passes, its signers before it.
	var house := marks.get_node("independence_museum/IndependenceHouse") as IndependenceHouse
	assert(house.busts == IndependenceHouse.ARC.size(), "the signers' busts stand before the museum (%d)" % house.busts)
	var museum_at := (marks.get_node("independence_museum") as Node3D).position
	assert(track.dist_to(museum_at.x, museum_at.z) < 45.0, "the road passes the museum")
	for spot: Transform3D in IndependenceHouse.signer_spots():
		var w := (marks.get_node("independence_museum") as Node3D).transform * spot.origin
		assert(track.dist_to(w.x, w.z) > track.half_w + 4.0, "a signer stands clear of the road")
	# Pickups spread over both carriageways where they are one road.
	var across := 0
	for p: Dictionary in race.pickups:
		if absf(float(p.d)) > track.half_w:
			across += 1
	assert(across >= 5, "pickups on the other carriageway too (%d)" % across)
	# A car of the other pass drives through one in the world: it collects it.
	for p: Dictionary in race.pickups:
		if absf(float(p.d)) > track.half_w + 2.0 and bool(p.alive):
			var w := track.pos(float(p.s), float(p.d))
			var other := track.locate_xz(w.x, w.z)
			assert(absf(track.wrap_s(other.x - float(p.s))) > 200.0, "that pickup lies on the other pass's carriageway")
			var c: CarState = race.cars[1]
			c.slots.clear()
			c.s = other.x
			c.d = other.y
			race.update_pickups(0.016)
			assert(not bool(p.alive), "a car on the other carriageway collects it")
			break
	# Rrapi: the carriageways part at the Konomi split, with the island and
	# the lion fountain between them.
	assert(not track.splits.is_empty(), "the Konomi split is in track.json")
	var fountain := marks.get_node("rrapi_lion/RrapiFountain") as RrapiFountain
	assert(fountain.island_area > 300.0 and fountain.built_lion, "the island and the lion (%d m2)" % int(fountain.island_area))
	# The spring larger than life, people filling bottles in its jet.
	assert(fountain.people == 3 and fountain.bottle_top != Vector3.INF, "people at the lion spring (%d)" % fountain.people)
	var spring := fountain.get_node("Spring") as Node3D
	for person in spring.get_children():
		if not str(person.name).begins_with("Person_"):
			continue
		var w := (person as Node3D).global_position
		assert(track.dist_to(w.x, w.z) > track.half_w + 2.0, "%s stands off the road" % person.name)
	var lion_at := (marks.get_node("rrapi_lion") as Node3D).position
	var near_lion := _passes(track, lion_at)
	for s_at: float in near_lion:
		assert(not track.joined(s_at), "the carriageways are apart at the fountain")
	assert(track.dist_to(lion_at.x, lion_at.z) > track.half_w + 4.0, "the fountain stands clear of both roads")
	assert(marks.get_node_or_null("rrapi_tree/RrapiTree") != null, "the plane tree")
	assert(scene.infill != null and scene.infill.blocks > 120, "apartment blocks behind the boulevard (%d)" % (scene.infill.blocks if scene.infill else 0))
	# None on the race line, the turn round the square included.
	var infill: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/cities/vlore/infill.json"))
	for block: Array in infill.blocks:
		var reach := Vector2(float(block[3]), float(block[4])).length() * 0.5
		var gap := track.dist_to(float(block[0]), float(block[1])) - reach
		assert(gap > track.half_w, "apartment block at (%.0f, %.0f) on the race line" % [float(block[0]), float(block[1])])
	print("VLORE LAP: %.0f m, %d pickups across, island %d m2, %d people at the spring, %d infill blocks" % [track.L, across, int(fountain.island_area), fountain.people, scene.infill.blocks])
	# The two passes never overlap: wherever the lap comes back past itself,
	# each keeps its own carriageway (side by side, as one road).
	var tight := INF
	var grid := {}
	var pts := PackedVector2Array()
	for k in track.M:
		var p := track.pos(k * track.ds, 0.0)
		pts.append(Vector2(p.x, p.z))
		var cell := Vector2i(floori(p.x / 10.0), floori(p.z / 10.0))
		if not grid.has(cell):
			grid[cell] = []
		grid[cell].append(k)
	var apart := int(60.0 / track.ds)
	for k in track.M:
		var c := Vector2i(floori(pts[k].x / 10.0), floori(pts[k].y / 10.0))
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				for other: int in grid.get(c + Vector2i(dx, dz), []):
					var gap := absi(other - k)
					if mini(gap, track.M - gap) > apart:
						tight = minf(tight, pts[k].distance_to(pts[other]))
	assert(tight >= 2.0 * track.half_w + 0.4, "the carriageways never touch (closest %.1f m)" % tight)
	# Both roundabouts are driven round their islands, one pass each side.
	var baked: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/cities/vlore/props.json"))
	for anchor: Dictionary in baked.landmarks:
		if not anchor.has("radius"):
			continue
		var clear := track.dist_to(anchor.x, anchor.z) - track.half_w
		var least := 15.0 if anchor.id == "skela_roundabout" else 6.0
		assert(float(anchor.radius) >= least, "%s: a real island (%.1f m)" % [anchor.id, anchor.radius])
		assert(clear >= float(anchor.radius) + 0.5, "%s: the island clears the road (%.1f m)" % [anchor.id, clear])
	var approach := track.tangent(turn)
	var turn_dot := 1.0
	for after in range(25, 170, 5):
		turn_dot = minf(turn_dot, approach.dot(track.tangent(turn + after)))
	assert(turn_dot < -0.85, "the road reverses heading after the southern portal")
	assert(scene.road.get_node_or_null("UjiIFtohteTunnel/TunnelBore") != null)
	# The baked tunnel: four material slots, mobile budget, emissive strips
	# instead of lights, boulders on the shore and scrub on the seam.
	var tunnel_node := scene.road.get_node("UjiIFtohteTunnel")
	var slots := {}
	var tunnel_tris := 0
	for name: String in ["Cliff", "Portals", "WingWalls", "TunnelBore"]:
		var mesh := (tunnel_node.get_node(name) as MeshInstance3D).mesh
		tunnel_tris += mesh.get_faces().size() / 3
		for i in mesh.get_surface_count():
			slots[mesh.surface_get_material(i).resource_name] = true
	for slot: String in ["cliff_rock", "portal_masonry", "tunnel_interior", "ceiling_lights"]:
		assert(slots.has(slot), "tunnel material slot " + slot)
	assert(tunnel_tris < 12000, "tunnel stays under 12k triangles (%d)" % tunnel_tris)
	assert(tunnel_node.find_children("*", "OmniLight3D", true, false).is_empty(), "tunnel lighting is emissive, not real-time lights")
	_check_tunnel_cut(tunnel_node, track, entry, exit)
	var field := tunnel_node.get_node("TunnelRockField") as RockField
	assert(field.placed.size() > 120 and field.chunks.size() > 3, "clustered breakwater and talus on both approaches")
	assert(tunnel_node.get_node_or_null("SeamScrub0") != null, "scrub on the cliff-hillside seam")
	print("VLORE OUT-AND-BACK: %.0f m, carriageways at least %.1f m apart" % [track.L, tight])
	for i in track.M * 4:
		var s := i * track.ds * 0.25
		for side: float in [-1.0, 1.0]:
			var d := side * (track.half_w + 0.7)
			var at := track.pos(s, d)
			var next := track.pos(s + track.ds * 0.25, d)
			assert((next - at).dot(track.tangent(s)) > 0.0, "Vlorë road edge folds at %.1f m" % s)
	for s in range(int(entry) - 5, int(exit) + 5, 2):
		var at := track.pos(s, 0.0)
		assert(at.y > scene.terrain.height_at(at.x, at.z), "tunnel road must clear the cut terrain")
	_test_vlore_boulevard(scene, marks)
	var reverse := RaceTrack.load_city("vlore", true)
	var tunnel := preload("res://scripts/world/vlore_tunnel.gd").new()
	add_child(tunnel)
	tunnel.build(reverse, data.tunnel, true, scene.terrain)
	var bore := tunnel.get_node("TunnelBore") as MeshInstance3D
	assert(bore.mesh.get_aabb().size.length() < 145.0, "reverse race must build the same short bore")
	assert(tunnel.get_node("Portals").global_transform.is_equal_approx(tunnel_node.get_node("Portals").global_transform),
		"both directions share the same baked portal alignment")
	var reverse_field := tunnel.get_node("TunnelRockField") as RockField
	assert(reverse_field.placed == field.placed, "rock placement is stable across race directions")
	tunnel.queue_free()


## Check the actual triangle clearance outside the original bore geometry.
func _check_tunnel_cut(tunnel: Node3D, track: RaceTrack, entry: float, exit: float) -> void:
	assert(tunnel.find_children("*", "CollisionObject3D", true, false).is_empty())
	var cliff := tunnel.get_node("Cliff") as MeshInstance3D
	var portal := tunnel.get_node("Portals") as MeshInstance3D
	var wings := tunnel.get_node("WingWalls") as MeshInstance3D
	assert((cliff.get_surface_override_material(0) as ShaderMaterial).shader.resource_path.ends_with("vlore_limestone.gdshader"))
	assert((portal.get_surface_override_material(0) as ShaderMaterial).shader.resource_path.ends_with("vlore_portal_concrete.gdshader"))
	var stone: PackedColorArray = cliff.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var concrete: PackedColorArray = portal.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	assert(Array(stone).any(func(color: Color) -> bool: return color.r < .75 and color.b > .1), "baked limestone recesses and joints")
	assert(Array(concrete).any(func(color: Color) -> bool: return color.r < .58), "baked collar soffit occlusion")
	assert(cliff.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	var previous := Quality.preset
	Quality.set_preset("high")
	assert(portal.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON and wings.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	Quality.set_pressure_stage(2)
	assert(portal.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and wings.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	Quality.set_preset(previous)
	var checked := 0
	for surface: MeshInstance3D in [cliff, portal, wings]:
		var faces := surface.mesh.get_faces()
		for s in range(floori(entry) - 14, ceili(exit) + 14, 2):
			for d: float in [-track.half_w, -2.0, 0.0, 2.0, track.half_w]:
				var ray := surface.to_local(track.pos(s, d) + Vector3.UP * .15)
				for i in range(0, faces.size(), 3):
					var a := faces[i]
					var b := faces[i+1]
					var c := faces[i+2]
					if ray.x < minf(a.x, minf(b.x,c.x)) or ray.x > maxf(a.x, maxf(b.x,c.x)) or (
							ray.z < minf(a.z, minf(b.z,c.z)) or ray.z > maxf(a.z, maxf(b.z,c.z))):
						continue
					var hit: Variant = Geometry3D.ray_intersects_triangle(ray, Vector3.UP, a, b, c)
					assert(hit == null or hit.y - ray.y >= 4.0, "cut overlaps the driveable envelope at s=%d d=%.1f" % [s,d])
				checked += 1
	print("VLORE TUNNEL: cleared %d exterior rays with the bore and vehicle geometry intact" % checked)


## Arc positions where the lap passes closest to `at`, one per pass (a pass
## within 20 m of the nearest counts), in lap order.
func _passes(track: RaceTrack, at: Vector3) -> Array:
	var best := INF
	var d := PackedFloat32Array()
	d.resize(track.M)
	for k in track.M:
		var p := track.pos(k * track.ds, 0.0)
		d[k] = Vector2(p.x - at.x, p.z - at.z).length()
		best = minf(best, d[k])
	var out := []
	var k := 0
	while k < track.M:
		if d[k] <= best + 20.0:
			var low := k
			while k < track.M and d[k] <= best + 20.0:
				if d[k] < d[low]:
					low = k
				k += 1
			out.append(low * track.ds)
		k += 1
	return out


## Korçë: the lap down Bulevardi Republika past the Resurrection Cathedral and
## Mësonjëtorja, both built in detail, textured, in view and off the road.
## The boulevard past the Muradie Mosque as a street, and Sheshi i Flamurit.
func _test_vlore_boulevard(scene: RaceScene, marks: Node) -> void:
	var track := scene.track
	var b := scene.boulevard
	assert(b != null, "Vlorë's boulevard is built from boulevard.json")
	var on := 0
	for k in track.M:
		on += scene.road.street[k]
	assert(on * track.ds > 1000.0 and on * track.ds < 1600.0, "the street runs both passes from the flag square to Petro Marko (%d m)" % int(on * track.ds))
	var mosque := (marks.get_node("muradie_mosque") as Node3D).position
	var k := track.nearest(mosque.x, mosque.z, 120.0)
	assert(k >= 0 and scene.road.street[k] == 1, "the street passes the Muradie Mosque")
	assert(scene.road.street[track.nearest(-370.0, -1502.0, 120.0)] == 0, "race kerbs elsewhere")
	assert(b.kerb_m > 900.0 and b.sidewalk_m > 900.0, "granite kerbs and sidewalks down both sides (%d m)" % int(b.kerb_m))
	assert(b.verge_m > 250.0 and b.palms > 25 and b.benches > 10, "verge, palms and benches")
	assert(b.mouths > 0, "kerbs drop at the side roads' mouths")
	var monument := marks.get_node("independence/IndependenceMonument") as IndependenceMonument
	assert(monument.square_area > 900.0, "Sheshi i Flamurit is paved round the monument (%d m2)" % int(monument.square_area))
	assert(monument.spheres >= 10 and monument.flags >= 5, "spheres round the steps, flags behind")
	var root := marks.get_node("independence") as Node3D
	for part: String in ["FlagSquarePaving", "FlagSquareBorder"]:
		var mesh := (monument.get_node(part) as MeshInstance3D).mesh
		for v: Vector3 in mesh.get_faces():
			var w := root.transform * v
			assert(track.dist_to(w.x, w.z) > track.half_w + 0.3, "the square stays off the road")
	print("VLORE BOULEVARD: %d samples, kerbs %d m, verge %d m, %d palms, %d benches, %d mouths; square %d m2, %d spheres, %d flags" % [
		on, int(b.kerb_m), int(b.verge_m), b.palms, b.benches, b.mouths, int(monument.square_area), monument.spheres, monument.flags])


func _test_korce(scene: RaceScene) -> void:
	var trees := scene.props.vegetation
	assert(trees != null and trees.name == "StreetTrees" and trees.entries.size() > 0, "Korçë plants the shared street trees")
	assert(scene.track.L > 2800.0 and scene.track.L < 3500.0, "the centre loop is about 3.1 km")
	var marks: Node = null
	for child in scene.props.get_children():
		if child is Landmarks:
			marks = child
	var cathedral := marks.get_node_or_null("korce_cathedral/KorceCathedral") as KorceCathedral
	assert(cathedral != null, "the Resurrection Cathedral is built")
	assert(cathedral.doors == 3 and cathedral.domes == 4 and cathedral.tower_tops.size() == 2, "three portico doors, four domes, two bell towers")
	assert(cathedral.windows > 80, "arched windows round the church, drums and towers")
	for part in ["CathedralAshlar", "CathedralTrim", "CathedralTiles"]:
		var mesh := cathedral.get_node(part) as MeshInstance3D
		var mat := mesh.material_override as StandardMaterial3D
		assert(mat.albedo_texture != null and mat.normal_enabled and mat.roughness_texture != null, part + " is textured: colour, normal and roughness")
		assert(mesh.visibility_range_end >= 2500.0, part + " stays in sight round the lap")
	var tower: Vector3 = cathedral.to_global(cathedral.tower_tops[0])
	assert(tower.y - cathedral.global_position.y > 32.0, "the bell towers stand about 34 m")
	var front_dome := (cathedral.get_node("CathedralTiles") as MeshInstance3D).get_aabb()
	assert(front_dome.size.y > 15.0 and front_dome.size.x > 25.0, "tiled roof and domes rise over the round church")
	var cat_at := cathedral.global_position
	assert(scene.track.dist_to(cat_at.x, cat_at.z) > scene.track.half_w + 35.0, "the cathedral and its steps stand back across the square")
	var school := marks.get_node_or_null("mesonjetorja/KorceHeritage") as KorceHeritage
	assert(school != null and school.windows >= 30 and school.bars > 150, "Mësonjëtorja: its windows and the forecourt railing")
	for part in ["SchoolRubbleWalls", "SchoolRoof"]:
		var mat := (school.get_node(part) as MeshInstance3D).material_override as StandardMaterial3D
		assert(mat.albedo_texture != null and mat.normal_enabled, part + " is textured")
	assert(school.get_node_or_null("SchoolFlag") != null and school.get_node_or_null("SchoolPlaque") != null)
	var school_at := school.global_position
	var gap := scene.track.dist_to(school_at.x, school_at.z)
	assert(gap > scene.track.half_w + 13.0 and gap < scene.track.half_w + 22.0, "the school fronts the boulevard (%.1f m)" % gap)
	# No corner board between the road and the school's front.
	var signs := scene.road.get_node("RouteSigns")
	var hidden := 0
	for band: Dictionary in signs.bands:
		var pts: Array = band.points
		for i in pts.size():
			var p: Vector3 = pts[i]
			if Vector2(p.x - school_at.x, p.z - school_at.z).length() < 20.0:
				assert(not band.shown[i], "no chevron band in front of Mësonjëtorja")
				hidden += 1
	assert(hidden > 0, "the bend by the school has its band left out there")
	var warrior := marks.get_node_or_null("national_warrior/KorceHeritage")
	assert(warrior != null and warrior.get_node_or_null("WarriorBronze") != null, "Luftëtari Kombëtar stands on the square")
	var w_at := (warrior as Node3D).global_position
	assert(scene.track.dist_to(w_at.x, w_at.z) > scene.track.half_w + 6.0, "the warrior's pedestal is off the road")
	print("KORCE: ", snappedf(scene.track.L, 1.0), " m lap; cathedral ", cathedral.windows, " windows, ", cathedral.domes,
		" domes; school ", school.windows, " windows, ", snappedf(gap, 0.1), " m from the line")


## Berat: the lap along both banks of the Osum, the river and its bridges, the
## houses of Mangalem, Gorica and the castle, and the castle on its hill.
func _test_berat(scene: RaceScene) -> void:
	assert(scene.track.L > 8500.0 and scene.track.L < 9500.0, "the riverside lap is about 8.9 km")
	var river := scene.river
	assert(river != null and river.water_chunks >= 10, "the Osum runs through the city")
	assert(river.race_bridges == 2, "the race crosses the Osum twice, on bridges")
	assert(river.footbridges == 2 and river.arches >= 5, "Ura e Goricës on its arches, and the Mangalem footbridge")
	assert(river.wall_metres > 1000.0, "embankments where the road runs beside the river")
	# The race road stays above the water wherever it runs by the river.
	var lowest := INF
	for k in range(0, scene.track.M, 3):
		var p := scene.track.pos(k * scene.track.ds, 0.0)
		var best := INF
		var level := 0.0
		for i in range(0, river.pts.size(), 2):
			var d := river.pts[i].distance_squared_to(Vector2(p.x, p.z))
			if d < best:
				best = d
				level = river.surface[i]
		if best < 90.0 * 90.0:
			lowest = minf(lowest, p.y - level)
	assert(lowest > 1.5, "the road keeps above the river (%.1f m)" % lowest)
	var q := scene.quarters
	assert(q != null and q.houses > 400 and q.windows > 4000, "the old quarters' houses and their thousand windows")
	var meshes := 0
	for child in q.get_children():
		var mi := child as MeshInstance3D
		assert(mi.mesh != null and mi.material_override != null)
		meshes += 1
	assert(meshes == q.blocks * 5, "five materials a block: stone, plaster, roof, timber, windows")
	# No house stands on the race road.
	var houses: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OldQuarter.path_for("berat")))
	for house: Dictionary in houses.houses:
		for p: Array in house.ring:
			assert(scene.track.dist_to(float(p[0]), float(p[1])) > scene.track.half_w, "house %d off the road" % int(house.id))
	var marks: Node = null
	for child in scene.props.get_children():
		if child is Landmarks:
			marks = child
	var castle := marks.get_node_or_null("castle_berat/BeratCastle") as BeratCastle
	assert(castle != null, "Berat castle is built from its mapped walls")
	assert(castle.towers >= 20 and castle.merlons > 300 and castle.wall_lines >= 5, "curtain wall, towers and inner walls")
	assert(castle.churches >= 8 and castle.domes >= 3, "the castle's Byzantine churches, some domed")
	assert(castle.get_node_or_null("CastleFlag") != null, "the flag over the southern spur")
	var masonry := castle.get_node("CastleMasonry") as MeshInstance3D
	assert(masonry.visibility_range_end >= 4000.0, "the castle stays in sight from the lap")
	var hill := castle.global_position
	var above := hill.y - scene.track.height(scene.track.locate_xz(hill.x, hill.z).x)
	assert(above > 100.0, "the castle stands high over the river road (%.0f m)" % above)
	print("BERAT: ", snappedf(scene.track.L, 1.0), " m lap; ", q.houses, " houses, ", q.windows, " windows; castle ",
		castle.towers, " towers, ", castle.churches, " churches; river ", snappedf(river.wall_metres, 1.0), " m of embankment, lowest road ",
		snappedf(lowest, 0.1), " m above the water")



## Gjirokastër: the lap from the valley up to the bazaar and back, its setts,
## the stone city's houses, the castle with its clock tower, the Bazaar Mosque,
## Çerçiz Topulli and Zekate House; the road on the ground the whole way.
func _test_gjirokaster(scene: RaceScene) -> void:
	assert(scene.track.L > 3500.0 and scene.track.L < 4100.0, "the bazaar lap is about 3.8 km")
	var low := INF
	var high := -INF
	var off_ground := 0.0
	for k in range(0, scene.track.M, 2):
		var p := scene.track.pos(k * scene.track.ds, 0.0)
		low = minf(low, p.y)
		high = maxf(high, p.y)
		off_ground = maxf(off_ground, absf(p.y - scene.terrain.height_at(p.x, p.z)))
	assert(high - low > 100.0, "the lap climbs from the valley to the bazaar (%.0f m)" % (high - low))
	assert(off_ground < 1.5, "the road lies on the ground, not on stilts or in a trench (%.1f m)" % off_ground)
	var section: Vector2 = scene.road.surface_mat.get_shader_parameter("stone_section")
	assert(section.y > 900.0, "the old town is laid with setts (%.0f m)" % section.y)
	var q := scene.quarters
	assert(q != null and q.style == "stone" and q.houses > 450 and q.windows > 8000, "the stone city's tower houses")
	var meshes := 0
	for child in q.get_children():
		var mi := child as MeshInstance3D
		assert(mi.mesh != null and mi.material_override != null)
		meshes += 1
	assert(meshes == q.blocks * 5, "five materials a block")
	var roof_tex := (q.get_child(2) as MeshInstance3D).material_override as StandardMaterial3D
	assert(roof_tex.albedo_texture.resource_path.contains("stone_slab_roof"), "stone-slab roofs")
	var houses: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OldQuarter.path_for("gjirokaster")))
	for house: Dictionary in houses.houses:
		for p: Array in house.ring:
			assert(scene.track.dist_to(float(p[0]), float(p[1])) > scene.track.half_w, "house %d off the road" % int(house.id))
	var marks: Node = null
	for child in scene.props.get_children():
		if child is Landmarks:
			marks = child
	var castle := marks.get_node_or_null("castle_gjirokaster/GjirokasterCastle") as GjirokasterCastle
	assert(castle != null, "the castle is built from its mapped walls")
	assert(castle.towers >= 15 and castle.merlons > 250, "curtain wall and towers")
	assert(castle.built.get("clock", 0) == 1 and castle.clock_faces == 4, "the clock tower with a face on every side")
	assert(castle.halls >= 3, "the castle's vaulted halls and museums")
	assert(castle.get_node_or_null("CastleFlag") != null, "the flag over the town")
	var root := castle.get_parent() as Node3D
	var nearest_wall := INF
	for p: Array in JSON.parse_string(FileAccess.get_file_as_string(GjirokasterCastle.DATA_PATH)).wall:
		var world := root.position + Vector3(float(p[0]), 0, float(p[1]))
		nearest_wall = minf(nearest_wall, scene.track.dist_to(world.x, world.z))
	assert(nearest_wall > scene.track.half_w + 3.0, "the walls stand clear of Rruga Muzafer Asqeri (%.1f m)" % nearest_wall)
	assert(nearest_wall < 30.0, "the lap runs under the castle walls (%.0f m)" % nearest_wall)
	var clock := root.transform * castle.clock_top
	assert(scene.track.dist_to(clock.x, clock.z) < 60.0, "the clock tower stands over the road")
	var mosque := marks.get_node_or_null("bazaar_mosque/GjirokasterHeritage") as GjirokasterHeritage
	assert(mosque != null and mosque.domes >= 4 and mosque.minaret_top.y > 25.0, "the Bazaar Mosque, its domes and minaret")
	var m_at := (mosque.get_parent() as Node3D).global_position
	assert(scene.track.dist_to(m_at.x, m_at.z) > scene.track.half_w + 4.0, "the mosque stands off the road")
	assert(scene.track.dist_to(m_at.x, m_at.z) < 30.0, "over the bazaar crossroads")
	assert(marks.get_node_or_null("cerciz_topulli/GjirokasterHeritage/TopulliBronze") != null, "Çerçiz Topulli in his square")
	var zekate := marks.get_node_or_null("zekate_house/GjirokasterHeritage") as GjirokasterHeritage
	assert(zekate != null and zekate.arches >= 6 and zekate.windows >= 10, "Zekate House: its arcade and windows")
	print("GJIROKASTER: ", snappedf(scene.track.L, 1.0), " m lap, ", snappedf(high - low, 1.0), " m climb; ", q.houses, " houses, ",
		q.windows, " windows; castle ", castle.towers, " towers, ", castle.halls, " halls; road within ", snappedf(off_ground, 0.1), " m of the ground")


## Tetovë: the lap over the Pena twice, the Charshija's houses, the Painted
## Mosque and the Bey's hammam by the bridge, Arabati Baba Tekke inside its
## wall, Tetovo Kale on the hill.
func _test_prishtine(scene: RaceScene) -> void:
	assert(scene.track.L > 3500.0 and scene.track.L < 4300.0, "the lap of the centre is about 3.9 km")
	var marks: Node = null
	for child in scene.props.get_children():
		if child is Landmarks:
			marks = child
	var built := {}
	for id in ["national_library", "prishtine_cathedral", "newborn", "sitting_man", "grand_hotel", "sahat_kulla", "carshi_mosque", "jashar_pasha_mosque"]:
		var node := marks.get_node_or_null("%s/PrishtineLandmarks" % id) as PrishtineLandmarks
		assert(node != null and node.top > 0.5, "Prishtina landmark built: " + id)
		built[id] = node
	var library: PrishtineLandmarks = built.national_library
	assert(library.domes >= 70, "the library's domes (%d)" % library.domes)
	var newborn: PrishtineLandmarks = built.newborn
	assert(newborn.letters == 7, "N-E-W-B-O-R-N")
	var paint := (newborn.get_node("newborn_Letters") as MeshInstance3D).material_override as StandardMaterial3D
	assert(paint.albedo_texture.resource_path.ends_with("newborn_signatures.png"), "the letters are covered in signatures")
	var sitter: PrishtineLandmarks = built.sitting_man
	var bronze := sitter.get_node_or_null("SittingManBronze") as Node3D
	var bronze_mesh := (bronze if bronze is MeshInstance3D else bronze.find_children("*", "MeshInstance3D", true, false)[0]) as MeshInstance3D
	var bronze_mat := bronze_mesh.material_override as StandardMaterial3D
	assert(bronze_mat != null and bronze_mat.vertex_color_use_as_albedo and bronze_mat.metallic > 0.5, "Burri i Ulur is cast in bronze")
	for piece: PrishtineLandmarks in [sitter, newborn]:
		var root := piece.get_parent() as Node3D
		var road_y := scene.track.pos(scene.track.locate_xz(root.global_position.x, root.global_position.z).x, 0.0).y
		assert(root.global_position.y + piece.top > road_y + 1.5, "%s stands clear above the road's barrier" % root.name)
	var cathedral: PrishtineLandmarks = built.prishtine_cathedral
	assert(cathedral.top > 55.0, "the cathedral's bell tower")
	assert(marks.get_node_or_null("prishtine_skanderbeg/SkanderbegBronze") != null, "Skanderbeg at the head of the boulevard")
	var sign := built.grand_hotel.find_child("HotelSign", true, false) as Label3D
	assert(sign != null and sign.text == Data.t("sign.grand_hotel"), "the Grand Hotel's roof sign")
	# Landmarks beside the road stand clear of it and in sight of it.
	for id in ["national_library", "prishtine_cathedral", "newborn", "sitting_man", "grand_hotel", "carshi_mosque"]:
		var at := ((built[id] as Node3D).get_parent() as Node3D).global_position
		var gap := scene.track.dist_to(at.x, at.z)
		assert(gap > scene.track.half_w + 4.0 and gap < 230.0, "%s off the road, in sight of it (%.0f m)" % [id, gap])
	for id in ["newborn", "sitting_man"]:
		var kerb_side := ((built[id] as Node3D).get_parent() as Node3D).global_position
		assert(scene.track.dist_to(kerb_side.x, kerb_side.z) < 16.0, "%s stands right by Luan Haradinaj" % id)
	print("PRISHTINE: ", snappedf(scene.track.L, 1.0), " m lap; library ", library.domes, " domes; cathedral top ",
		snappedf(cathedral.top, 0.1), " m")


func _test_tetove(scene: RaceScene) -> void:
	assert(scene.track.L > 2900.0 and scene.track.L < 3500.0, "the Pena lap is about 3.2 km")
	var river := scene.river
	assert(river != null and river.water_chunks >= 4, "the Pena runs through the town")
	assert(river.race_bridges == 2, "the lap crosses the Pena twice, on bridges")
	var q := scene.quarters
	assert(q != null and q.houses > 100, "the Charshija's and the tekke's houses")
	var marks: Node = null
	for child in scene.props.get_children():
		if child is Landmarks:
			marks = child
	var mosque := marks.get_node_or_null("painted_mosque/TetoveHeritage") as TetoveHeritage
	assert(mosque != null and mosque.panels >= 60 and mosque.windows >= 20 and mosque.posts == 7, "the Painted Mosque: panels, windows, portico")
	assert(mosque.minaret_top.y > 25.0, "the minaret over the hall")
	var painted := mosque.get_node("painted_mosque_Painted") as MeshInstance3D
	var tex := (painted.material_override as StandardMaterial3D).albedo_texture
	assert(tex.resource_path.ends_with("painted_panels.png"), "the painted façade")
	var m_at := (mosque.get_parent() as Node3D).global_position
	var gap := scene.track.dist_to(m_at.x, m_at.z)
	assert(gap > scene.track.half_w + 8.0 and gap < 60.0, "the mosque off the road, in sight of the bridge (%.0f m)" % gap)
	var hamam := marks.get_node_or_null("bey_hamam/TetoveHeritage") as TetoveHeritage
	assert(hamam != null and hamam.domes >= 5, "the hammam's domes")
	var tekke := marks.get_node_or_null("arabati_tekke/TetoveHeritage") as TetoveHeritage
	assert(tekke != null and tekke.wall_metres > 300.0 and tekke.domes == 1, "the tekke's wall and türbe")
	var root := tekke.get_parent() as Node3D
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TetoveHeritage.DATA_PATH))
	var nearest := INF
	for p: Array in data.tekke.wall:
		var world := root.position + Vector3(float(p[0]), 0, float(p[1]))
		nearest = minf(nearest, scene.track.dist_to(world.x, world.z))
	assert(nearest > scene.track.half_w + 1.0 and nearest < 25.0, "the tekke wall beside Ljubotenska, off the road (%.1f m)" % nearest)
	var kale := marks.get_node_or_null("tetove_kale/TetoveKale") as TetoveKale
	assert(kale != null and kale.towers >= 3 and kale.get_node_or_null("CastleFlag") != null, "Tetovo Kale, its towers and flag")
	print("TETOVE: ", snappedf(scene.track.L, 1.0), " m lap, ", river.race_bridges, " bridges, ", q.houses, " houses; mosque ",
		mosque.panels, " panels, ", mosque.windows, " windows; tekke wall ", snappedf(tekke.wall_metres, 1.0), " m; kale ", kale.towers, " towers")
