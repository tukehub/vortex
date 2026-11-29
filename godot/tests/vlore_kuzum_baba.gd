extends Node3D
## Vlorë: Kuzum Baba on its hill, passed out and back on the sprint from
## Sheshi i Flamurit, which comes home through Muradie and finishes at the
## top of its street, short of the square.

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
	var tj: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/cities/vlore/track.json"))
	for reverse in [false, true]:
		var track := RaceTrack.load_city("vlore", reverse)
		# A sprint from Sheshi i Flamurit: the grid and the run past the
		# start on the boulevard's straight, the run in to the finish on the
		# Muradie street's (the turn round the square lies past both lines
		# and is not raced).
		# The boulevard's line sits on its straight (radius 80 m and more);
		# the Muradie street is 60 m long between two right-angle turns, so
		# its line (the finish, or reversed the start and its grid) sits on
		# the gentler middle it has (30 m and more).
		var boulevard_span := Vector2(-32.0, 40.0) if not reverse else Vector2(track.finish_s - 40.0, track.finish_s + 10.0)
		var muradie_span := Vector2(track.finish_s - 25.0, track.finish_s + 5.0) if not reverse else Vector2(-12.0, 25.0)
		for spec: Array in [[boulevard_span, 80.0, "boulevard"], [muradie_span, 30.0, "Muradie"]]:
			var span: Vector2 = spec[0]
			var tightest := INF
			var s := span.x
			while s <= span.y:
				var k := absf(track.curv(s))
				tightest = minf(tightest, 1.0 / k if k > 1e-6 else INF)
				s += 2.0
			check(tightest >= float(spec[1]), "the %s line sits on its straight (tightest radius %.0f m, reverse=%s)" % [spec[2], tightest, reverse])
		# The start on its carriageway at the square; reversed, where the
		# forward run finishes.
		var start: Array = tj.sprint.finish if reverse else tj.sprint.start
		var line := track.pos(0.0, 0.0)
		check(Vector2(line.x - float(start[0]), line.z - float(start[1])).length() < 3.0, "the line is by Sheshi i Flamurit (reverse=%s)" % reverse)
		var fin := track.pos(track.finish_s, 0.0)
		var gap := line.distance_to(fin)
		check(gap > 40.0 and gap < 120.0, "the finish is in Muradie, a street from the start (%.0f m)" % gap)
		# Forward the finish is on the Muradie street; reversed, the start.
		var street: Array = tj.stone_street
		var lo := Vector2(float(street[0][0]), float(street[0][1]))
		var hi := Vector2(float(street[1][0]), float(street[1][1]))
		var muradie := line if reverse else fin
		var on := Geometry2D.get_closest_point_to_segment(Vector2(muradie.x, muradie.z), lo, hi).distance_to(Vector2(muradie.x, muradie.z))
		check(on < 4.0, "on the Muradie street (%.1f m off it, reverse=%s)" % [on, reverse])
		# Both ways, the run passes Kuzum Baba's park twice, out and back.
		var passes := 0
		var was_near := false
		var probe := 0.0
		while probe < track.finish_s:
			var p := track.pos(probe, 0.0)
			var near := Vector2(p.x - PARK.x, p.z - PARK.y).length() < 200.0
			if near and not was_near:
				passes += 1
			was_near = near
			probe += 2.0
		check(passes == 2, "the run passes Kuzum Baba out and back (%d)" % passes)
	# The landmarks on the hill.
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/cities/vlore/props.json"))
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
