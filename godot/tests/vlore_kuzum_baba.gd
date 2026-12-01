extends Node3D
## Vlorë: Kuzum Baba on its hill, passed out and back on the lap from the
## line just before Sheshi i Flamurit, which comes home through Muradie to
## the same line.

var failures := 0
## OSM: the Kuzum Baba park (leisure=park, way 1222923148) in local metres.
const PARK := Vector2(189.9, -2580.9)
## The temple's mapped outline (way 1222923149), now drawn by the model.
const TEMPLE_FOOTPRINT := [Vector2(293.52, -2585.59), Vector2(294.6, -2577.69), Vector2(291.9, -2577.33),
	Vector2(289.33, -2575.36), Vector2(289.79, -2570.54), Vector2(291.9, -2568.42), Vector2(295.81, -2568.94),
	Vector2(297.26, -2558.36), Vector2(319.26, -2561.34), Vector2(315.54, -2588.57)]

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("CHECK FAILED: " + message)


func _ready() -> void:
	Quality.set_preset("medium")
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/cities/vlore/props.json"))
	var monument := Vector2.ZERO
	for lm: Dictionary in data.landmarks:
		if lm.id == "independence":
			monument = Vector2(float(lm.x), float(lm.z))
	for reverse in [false, true]:
		var track := RaceTrack.load_city("vlore", reverse)
		check(not track.sprint, "a lap: one line for the start and the finish")
		# The line on the way home off the Muradie street, just before
		# Sheshi i Flamurit. Forward, the monument stands ahead on the grid
		# and as a car comes to the line; the lap opens with the turn round
		# the square's island, past it.
		var line := track.pos(0.0, 0.0)
		var island := track.islands[1] if track.islands.size() > 1 else Vector3.ZERO
		var to_island := Vector2(line.x - island.x, line.z - island.y).length()
		check(to_island < 70.0, "the line is just before the square's island (%.0f m)" % to_island)
		if not reverse:
			# Over the grid, which stands up to 31 m behind the line.
			for back: float in [0.0, 15.0, 31.0]:
				var at := track.pos(-back, 0.0)
				var t := track.tangent(-back)
				var dir := Vector2(t.x, t.z).normalized()
				var to := (monument - Vector2(at.x, at.z)).normalized()
				var angle := rad_to_deg(acos(clampf(dir.dot(to), -1.0, 1.0)))
				check(angle < 40.0, "the monument is ahead %.0f m before the line (%.0f deg off)" % [back, angle])
		# Forward, the grid stands on the straight into the square.
		var tightest := INF
		var s := -32.0
		while s <= 6.0:
			var k := absf(track.curv(s))
			tightest = minf(tightest, 1.0 / k if k > 1e-6 else INF)
			s += 2.0
		# Reversed, the back rows stand on the start of the turn round the
		# island (the straight before the square is 40 m long).
		check(tightest >= (12.0 if reverse else 20.0), "the grid's bend is gentle enough to start on (%.0f m, reverse=%s)" % [tightest, reverse])
		# Both ways, the lap passes Kuzum Baba's park twice, out and back.
		var passes := 0
		var was_near := false
		var probe := 0.0
		while probe < track.L:
			var p := track.pos(probe, 0.0)
			var near := Vector2(p.x - PARK.x, p.z - PARK.y).length() < 200.0
			if near and not was_near:
				passes += 1
			was_near = near
			probe += 2.0
		check(passes == 2, "the lap passes Kuzum Baba out and back (%d)" % passes)
	# The landmarks on the hill.
	var ids := {}
	for lm: Dictionary in data.landmarks:
		ids[lm.id] = lm
	check(ids.has("kuzum_baba_tekke") and ids.has("kuzum_baba_turbe"), "Kuzum Baba's temple and tomb are Vlorë landmarks")
	check(float(ids.kuzum_baba_tekke.y) > 75.0, "the temple stands on the summit")
	for tree: Array in data.trees:
		for id in ["kuzum_baba_tekke", "kuzum_baba_turbe"]:
			var lm: Dictionary = ids[id]
			var half := 25.0 if id == "kuzum_baba_tekke" else 9.0
			if absf(float(tree[0]) - float(lm.x)) <= half and absf(float(tree[2]) - float(lm.z)) <= half:
				check(false, "no tree grows inside %s" % id)
	var terrain := Terrain.new()
	add_child(terrain)
	terrain.load_city("vlore", null)
	var props := Props.new()
	add_child(props)
	props.load_city("vlore", terrain)
	var temple := props.find_child("KuzumBabaTemple", true, false) as MeshInstance3D
	var turbe := props.find_child("KuzumBabaTurbe", true, false) as MeshInstance3D
	check(temple != null and turbe != null, "both are built")
	if temple != null:
		var size := temple.mesh.get_aabb().size
		check(size.x > 50.0 and size.y > 13.0, "the temple, its towers and its terrace wall (%s)" % size)
		var facade := -(temple.get_parent().get_parent() as Node3D).global_basis.z
		check(facade.x < -0.95, "the temple's facade faces west, down the hill (%s)" % facade)
	# The mapped temple block is gone from the generic buildings.
	var buildings := Buildings.new()
	add_child(buildings)
	buildings.load_city("vlore")
	var inside := 0
	for mi in buildings.find_children("*", "MeshInstance3D", true, false):
		var mesh := (mi as MeshInstance3D).mesh
		if mesh == null:
			continue
		var origin := (mi as MeshInstance3D).global_position
		for surface in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(surface)
			var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			for t in range(0, idx.size(), 3):
				var c := (v[idx[t]] + v[idx[t + 1]] + v[idx[t + 2]]) / 3.0 + origin
				if Geometry2D.is_point_in_polygon(Vector2(c.x, c.z), PackedVector2Array(TEMPLE_FOOTPRINT)):
					inside += 1
	check(inside == 0, "no generic building inside the temple's footprint (%d triangles)" % inside)
	print("VLORE KUZUM BABA: failures=%d" % failures)
	get_tree().quit(1 if failures else 0)
