class_name RaceWorld
extends RefCounted
## Builds the selected city in loading-screen order. Keep world nodes under
## the race scene so a restart can rebuild the race alone.

const RouteGuide = preload("res://scripts/sim/route_guide.gd")
const RouteSigns = preload("res://scripts/world/route_signs.gd")


static func build(scene: RaceScene) -> void:
	var splat: Texture2D = load("res://assets/cities/%s/splat.png" % scene.city_id)
	scene.terrain = Terrain.new()
	scene.add_child(scene.terrain)
	scene.terrain.load_city(scene.city_id, splat)
	scene._mark("terrain")
	scene.sea = Sea.new()
	if scene.sea.build(scene.terrain, scene.city_id == "vlore"):
		scene.add_child(scene.sea)
	else:
		scene.sea.free()
		scene.sea = null
	scene._mark("sea")
	await _stage(scene, 0.12)
	var reverse := bool(Game.race_setting("reverse"))
	scene.track = RaceTrack.load_city(scene.city_id, reverse)
	scene.route_guide = RouteGuide.new(scene.track)
	var tj: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/cities/%s/track.json" % scene.city_id))
	scene.sky = SkyEnv.new()
	scene.sky.city_id = scene.city_id
	scene.add_child(scene.sky)
	if scene.city_id == "tirane":
		scene.sky.rain.set_tirana_profile(scene.track.half_w)
	scene.sky.apply(scene.env_id)
	scene._mark("track_sky")
	scene.road = RoadMesh.new()
	scene.add_child(scene.road)
	var boulevard_data := VloreBoulevard.load_data(scene.city_id)
	if not boulevard_data.is_empty():
		scene.road.street = VloreBoulevard.street_samples(scene.track, boulevard_data)
	scene.road.build(scene.track, float(tj.get("hw", scene.track.half_w)), scene.sky.wet, scene.terrain.base_height_at, reverse)
	scene.road.set_layout(int(tj.get("lanes", 4)), bool(tj.get("one_way", false)))
	scene.road.add_island_aprons(scene.track)
	scene._mark("road")
	await _stage(scene, 0.3)
	if tj.has("tunnel"):
		var tunnel := preload("res://scripts/world/vlore_tunnel.gd").new()
		tunnel.name = "UjiIFtohteTunnel"
		scene.road.add_child(tunnel)
		tunnel.build(scene.track, tj.tunnel, reverse, scene.terrain)
	if tj.has("median"):
		var median := _road_section(scene.track, tj.median, reverse)
		scene.road.add_paved_median(scene.track, median.x, median.y)
	if tj.has("stone_street"):
		var section := _road_section(scene.track, tj.stone_street, reverse)
		var street := preload("res://scripts/world/muradie_street.gd").new()
		street.name = "MuradieStreet"
		scene.road.add_child(street)
		street.build(scene.track, section.x, section.y)
		scene.road.surface_mat.set_shader_parameter("stone_section", section)
	elif tj.has("setts"):
		# Gjirokastër's old town: grey limestone setts, no Muradie frontages.
		scene.road.surface_mat.set_shader_parameter("stone_section", _road_section(scene.track, tj.setts, reverse))
		scene.road.surface_mat.set_shader_parameter("stone_tint", Vector3(0.25, 0.25, 0.245))
	if scene.city_id == "vlore":
		# Start and finish share the line before Sheshi i Flamurit: a gantry over it.
		var gantry := StartGantry.new()
		scene.road.add_child(gantry)
		gantry.build(scene.track)
	var route_signs := RouteSigns.new()
	route_signs.name = "RouteSigns"
	scene.road.add_child(route_signs)
	route_signs.build(scene.track, scene.route_guide, scene.terrain.base_height_at, tj.get("views", []))
	RaceReflections.hide_detail(route_signs.posts)
	scene._mark("road_features")
	await _stage(scene, 0.38)
	scene.buildings = Buildings.new()
	var side_path := "res://assets/cities/%s/roads.glb" % scene.city_id
	if Quality.preset != "low" and ResourceLoader.exists(side_path):
		var side_scene: PackedScene = load(side_path)
		scene.side_roads = side_scene.instantiate()
		scene.add_child(scene.side_roads)
		for node in scene.side_roads.find_children("*", "MeshInstance3D", true, false):
			var ribbon := node as MeshInstance3D
			ribbon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ribbon.visibility_range_end = 750.0
			ribbon.visibility_range_end_margin = 75.0
	scene._mark("side_roads")
	await _stage(scene, 0.45)
	var bld := scene.buildings
	scene.add_child(bld)
	bld.load_city(scene.city_id)
	bld.set_env(scene.sky.night, scene.sky.wet)
	scene._mark("buildings")
	await _stage(scene, 0.56)
	if FileAccess.file_exists(CityRiver.path_for(scene.city_id)):
		scene.river = CityRiver.new()
		scene.add_child(scene.river)
		scene.river.build(scene.city_id, scene.terrain, scene.track)
		scene.river.set_env(scene.sky.wet, scene.sky.night)
	scene._mark("river")
	await _stage(scene, 0.63)
	if FileAccess.file_exists(OldQuarter.path_for(scene.city_id)):
		scene.quarters = OldQuarter.new()
		scene.add_child(scene.quarters)
		scene.quarters.build(scene.city_id, scene.terrain)
		scene.quarters.set_night(scene.sky.night)
	scene._mark("old_quarters")
	await _stage(scene, 0.74)
	if FileAccess.file_exists(VloreInfill.path_for(scene.city_id)):
		scene.infill = VloreInfill.new()
		scene.add_child(scene.infill)
		scene.infill.build(scene.city_id, scene.terrain)
		scene.infill.set_env(scene.sky.night, scene.sky.wet)
	if not boulevard_data.is_empty():
		scene.boulevard = VloreBoulevard.new()
		scene.add_child(scene.boulevard)
		scene.boulevard.build(scene.track, boulevard_data, scene.road.street, scene.terrain)
	scene._mark("infill_boulevard")
	await _stage(scene, 0.78)
	scene.props = Props.new()
	scene.add_child(scene.props)
	scene.props.load_city(scene.city_id, scene.terrain, scene.track, reverse)
	scene.props.set_night(scene.sky.night)
	scene.road.set_crossings(scene.track, scene.props.road_marks.get("crossings", []), true)
	scene._mark("props_landmarks")
	await _stage(scene, 0.9)
	scene.reflections = RaceReflections.new()
	scene.reflections.name = "Reflections"
	scene.add_child(scene.reflections)
	scene.reflections.build_landmarks(scene.track, scene.props.landmarks)
	_build_sea_rocks(scene)
	if scene.props.street != null:
		RaceReflections.hide_detail(scene.props.street)
	scene.pine_forest = scene.get_node_or_null("PineForest") as Node3D
	_setup_pines(scene)
	scene._mark("reflections_rocks")
	scene.terrain.set_env(scene.sky.wet, 0.0, scene.sky.night)
	if scene.sea != null:
		scene.sea.set_env(scene.sky.wet, scene.sky.night)
	scene.road.set_wet(scene.sky.wet)


static func _stage(scene: RaceScene, progress: float) -> void:
	await WorldBuild.stage(scene, scene.staged, progress)
	scene._load_t = Time.get_ticks_usec()


## Rock armour on the shore beside the race road, where a city's landmarks
## name a seafront (SeaRocks.ANCHORS).
static func _build_sea_rocks(scene: RaceScene) -> void:
	if scene.sea == null or not scene.terrain.has_water:
		return
	var anchors := []
	for anchor: Dictionary in scene.props.landmarks:
		if SeaRocks.ANCHORS.has(anchor.get("id", "")):
			anchors.append({"x": anchor.x, "z": anchor.z, "yaw": anchor.yaw, "radius": SeaRocks.ANCHORS[anchor.id]})
	if anchors.is_empty():
		return
	scene.sea_rocks = SeaRocks.new()
	scene.sea_rocks.name = "SeaRocks"
	scene.add_child(scene.sea_rocks)
	scene.sea_rocks.build(scene.terrain, scene.track, anchors)
	RaceReflections.hide_detail(scene.sea_rocks)


static func _road_section(track: RaceTrack, endpoints: Array, reverse: bool) -> Vector2:
	var entry: Array = endpoints[1 if reverse else 0]
	var exit: Array = endpoints[0 if reverse else 1]
	var start := track.locate_xz(entry[0], entry[1]).x
	var length := track.mod_s(track.locate_xz(exit[0], exit[1]).x - start)
	return Vector2(start, length)


static func _setup_pines(scene: RaceScene) -> void:
	# Replace a sparse selection of the existing mapped Tirana trees, instead of
	# scattering trees randomly over the road, buildings, or other cities.
	if scene.city_id != "tirane" or scene.props.vegetation == null or scene.pine_forest == null or not scene.pine_forest.has_method("build_forest"):
		return
	var limit := 8 if Quality.preset == "low" else (24 if Quality.preset == "medium" else 32)
	var candidates := {}
	for id in scene.props.vegetation.entries.size():
		var world: Transform3D = scene.props.vegetation.entries[id].world
		var p := world.origin
		var idx := scene.track.nearest(p.x, p.z, 60.0)
		if idx < 0:
			continue
		var distance := Vector2(scene.track.X[idx] - p.x, scene.track.Z[idx] - p.z).length()
		if distance < scene.track.half_w + 15.0 or distance > 55.0:
			continue
		var near_landmark := false
		for anchor in scene.props.landmarks:
			if Vector2(float(anchor.x) - p.x, float(anchor.z) - p.z).length_squared() < 65.0 * 65.0:
				near_landmark = true
				break
		if near_landmark:
			continue
		var bucket := mini(limit - 1, int(float(idx) / float(scene.track.M) * limit))
		var score := absf(distance - 38.0)
		if not candidates.has(bucket) or score < float(candidates[bucket].score):
			candidates[bucket] = {"id": id, "score": score}
	var transforms: Array[Transform3D] = []
	var buckets := candidates.keys()
	buckets.sort()
	for bucket in buckets:
		var id: int = candidates[bucket].id
		scene.props.vegetation.exclude(id)
		transforms.append(scene.props.vegetation.entries[id].world)
	scene.pine_forest.call("build_forest", transforms)
