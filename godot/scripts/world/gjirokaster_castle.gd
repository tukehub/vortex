class_name GjirokasterCastle
extends RozafaCastle
## Gjirokastër castle (Kalaja e Gjirokastrës) on its ridge over the bazaar,
## from castle.json (tools/pipeline/gjirokaster_castle.py; data (c)
## OpenStreetMap contributors). Built with Rozafa's wall and tower kit:
##   wall    the 1.15 km curtain wall round the ridge, higher than Rozafa's
##           and Berat's (its walk 12.5 m over the ground) on a battered
##           talus, grey limestone, a crenellated parapet with arrow slits;
##           held clear of the race road under the north-east walls
##   towers  flanking towers where the wall turns, square or round
##   clock   Kulla e Sahatit (1811) on the north-east bastion over the
##           bazaar: a tall square stone tower with string courses, a clock
##           face on every side, an open belfry of arches and a pyramid roof
##           of grey stone slabs
##   halls   the castle's roofed buildings: the great vaulted gallery and
##           the museums, stone with rows of round-headed arches and low
##           slab roofs
## The flag flies on the wall's northern point, over the town.

const DATA_PATH := "res://assets/cities/gjirokaster/castle.json"
const GREY := Color("#d9dadb")
const GREY_DARK := Color("#bcbdbe")
const DIAL := Color("#f4f1e6")
const HAND := Color("#1d1d1f")
const SLAB := Color("#e6e6e6")

var towers := 0
var halls := 0
## The clock tower's top, for tests and the review captures.
var clock_top := Vector3.ZERO
var clock_faces := 0
var _slab: SurfaceTool


func build(terrain: Terrain) -> bool:
	_terrain = terrain
	if not FileAccess.file_exists(DATA_PATH):
		return false
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	wall_rise = 12.5
	_stone = LandmarkKit.begin()
	_roof = LandmarkKit.begin()
	_slab = LandmarkKit.begin()
	_curtain_wall(_points(data.wall))
	built["wall"] = 1
	for t: Dictionary in data.towers:
		var at := Vector2(float(t.at[0]), float(t.at[1]))
		var out := Vector2(float(t.out[0]), float(t.out[1])).normalized()
		var size := float(t.size) + 1.2
		var ring := _tower_ring(at + out * size * 0.3, out, size, bool(t.get("round", false)))
		_tower(ring, 16.0 if size > 7.5 else 14.0, STONE if towers % 2 == 0 else STONE_DARK, size > 7.5)
		towers += 1
	built["tower"] = towers
	for h: Dictionary in data.halls:
		_hall(_points(h.ring), int(h.id))
	built["hall"] = halls
	var clock := _points(data.clock)
	if clock.size() >= 3:
		_clock_tower(clock)
		built["clock"] = 1
	var stone_mat := LandmarkKit.material(0.93)
	stone_mat.albedo_texture = preload("res://assets/textures/castle_wall_diff.jpg")
	stone_mat.albedo_color = Color(0.93, 0.93, 0.94)
	stone_mat.normal_enabled = true
	stone_mat.normal_texture = preload("res://assets/textures/castle_wall_nor.jpg")
	stone_mat.roughness_texture = preload("res://assets/textures/castle_wall_arm.jpg")
	stone_mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	stone_mat.roughness = 1.0
	stone_mat.uv1_triplanar = true
	stone_mat.uv1_scale = Vector3.ONE * 0.3
	add_child(LandmarkKit.mesh_node(_stone, stone_mat, "CastleMasonry", REACH))
	var slab_mat := LandmarkKit.material(0.9)
	slab_mat.albedo_texture = load("res://assets/textures/stone_slab_roof_diff.jpg")
	slab_mat.normal_enabled = true
	slab_mat.normal_texture = load("res://assets/textures/stone_slab_roof_nor.jpg")
	slab_mat.uv1_triplanar = true
	slab_mat.uv1_scale = Vector3.ONE * 0.45
	add_child(LandmarkKit.mesh_node(_slab, slab_mat, "SlabRoofs", REACH))
	# Clock faces and hands: unlit-bright enough to read from the bazaar.
	var dial_mat := LandmarkKit.material(0.6)
	add_child(LandmarkKit.mesh_node(_roof, dial_mat, "ClockFaces", 1600.0))
	var f := Vector2(float(data.flag[0]), float(data.flag[1]))
	flag_top = Vector3(f.x, _ground(f) + wall_rise + 2.0, f.y)
	_flag(flag_top)
	return true


## A tower's footprint: a square turned to the wall, or a 12-sided round one.
func _tower_ring(c: Vector2, out: Vector2, size: float, round_tower: bool) -> PackedVector2Array:
	var ring := PackedVector2Array()
	if round_tower:
		for k in 12:
			var a := -TAU * k / 12.0
			ring.append(c + Vector2(cos(a), sin(a)) * size * 0.5)
		return ring
	var side := Vector2(-out.y, out.x)
	var h := size * 0.5
	for p in [c - side * h - out * h, c - side * h + out * h, c + side * h + out * h, c + side * h - out * h]:
		ring.append(p)
	if _signed_area(ring) < 0.0:
		ring.reverse()
	return ring


## Kulla e Sahatit: the footprint as mapped, raised in coursed grey stone
## with three string courses, a clock face on each side, an arcaded belfry
## and a stone-slab pyramid with a finial.
func _clock_tower(ring: PackedVector2Array) -> void:
	if _signed_area(ring) < 0.0:
		ring.reverse()
	var low := _ground_min(ring) - 3.0
	var foot := _ground_max(ring)
	var shaft := foot + 23.0
	_prism(_stone, ring, low, shaft, GREY)
	for y: float in [foot + 7.0, foot + 15.0, shaft - 0.2]:
		_prism(_stone, ring, y, y + 0.35, DRESSED, 0.16)
	_cap(_stone, ring, shaft, GREY_DARK)
	# Belfry: a smaller stage with an open arch on every side.
	var belfry := _inset(ring, 0.9)
	var bell_top := shaft + 4.2
	_prism(_stone, belfry, shaft, bell_top, GREY)
	_prism(_stone, belfry, bell_top - 0.3, bell_top, DRESSED, 0.12)
	var signed := _signed_area(belfry)
	var c := _centroid(ring)
	for i in belfry.size():
		var a := belfry[i]
		var b := belfry[(i + 1) % belfry.size()]
		var length := a.distance_to(b)
		if length < 3.0:
			continue
		var out := _outward(a, b, signed)
		var mid := (a + b) * 0.5
		var along := (b - a).normalized()
		_arch(_stone, mid + out * 0.05, along, out, shaft + 0.6, minf(2.2, length * 0.45), 2.2, OPENING, false)
	# A clock face on each of the four long sides of the shaft.
	var rs := _signed_area(ring)
	for i in ring.size():
		var a := ring[i]
		var b := ring[(i + 1) % ring.size()]
		if a.distance_to(b) < 5.0:
			continue
		var out := _outward(a, b, rs)
		var mid := (a + b) * 0.5 + out * 0.08
		_dial(_v3(mid, shaft - 3.0), _v3(out, 0.0), _v3((b - a).normalized(), 0.0), 1.45)
		clock_faces += 1
	# Stone-slab pyramid over the belfry, its eaves a little proud.
	var eaves_ring := Geometry2D.offset_polygon(belfry, 0.6)
	var eaves: PackedVector2Array = eaves_ring[0] if not eaves_ring.is_empty() else belfry
	var apex := _v3(c, bell_top + 4.6)
	var es := _signed_area(eaves)
	for i in eaves.size():
		var a := eaves[i]
		var b := eaves[(i + 1) % eaves.size()]
		if a.distance_to(b) < 0.05:
			continue
		LandmarkKit.quad_facing(_slab, _v3(a, bell_top), _v3(b, bell_top), apex, apex, SLAB, _v3(_outward(a, b, es), 0.0) + Vector3.UP)
	LandmarkKit.tube(_stone, apex - Vector3.UP * 0.2, apex + Vector3.UP * 1.3, 0.16, 0.04, Color("#6d6f70"), 6)
	clock_top = apex


## A white clock dial with a dark rim, twelve hour marks and two hands,
## centred at `at`, facing `out`.
func _dial(at: Vector3, out: Vector3, right: Vector3, r: float) -> void:
	var up := Vector3.UP
	var steps := 20
	for k in steps:
		var a0 := TAU * k / steps
		var a1 := TAU * (k + 1) / steps
		var p0 := at + (right * cos(a0) + up * sin(a0)) * r
		var p1 := at + (right * cos(a1) + up * sin(a1)) * r
		var q0 := at + (right * cos(a0) + up * sin(a0)) * (r + 0.16)
		var q1 := at + (right * cos(a1) + up * sin(a1)) * (r + 0.16)
		LandmarkKit.quad_facing(_roof, at, p0, p1, p1, DIAL, out)
		LandmarkKit.quad_facing(_roof, p0, p1, q1, q0, HAND, out)
	var basis := Basis(right, up, out)
	for k in 12:
		var a := TAU * k / 12.0
		var p := at + (right * cos(a) + up * sin(a)) * (r * 0.82) + out * 0.02
		LandmarkKit.box(_roof, p, Vector3(0.09, 0.22, 0.02), HAND, Basis(out, -a + PI * 0.5) * basis)
	# Ten past ten.
	LandmarkKit.box(_roof, at + out * 0.04 + (right * -0.5 + up * 0.35) * 0.55, Vector3(0.1, r * 0.62, 0.03), HAND, Basis(out, 0.96) * basis)
	LandmarkKit.box(_roof, at + out * 0.05 + (right * 0.5 + up * 0.35) * 0.72, Vector3(0.07, r * 0.9, 0.03), HAND, Basis(out, -0.96) * basis)


## One of the castle's roofed buildings: stone walls over the ground, a row
## of round-headed arches on the long sides (the great gallery's vaults), a
## low hipped roof of stone slabs.
func _hall(ring: PackedVector2Array, seed: int) -> void:
	if ring.size() < 3:
		return
	if _signed_area(ring) < 0.0:
		ring.reverse()
	var low := _ground_min(ring) - 2.0
	var floor_y := _ground_max(ring)
	var eaves := floor_y + (7.5 if _area(ring) > 500.0 else 6.0)
	_prism(_stone, ring, low, eaves, GREY if seed % 2 == 0 else GREY_DARK)
	_prism(_stone, ring, eaves - 0.3, eaves, DRESSED, 0.1)
	var signed := _signed_area(ring)
	for i in ring.size():
		var a := ring[i]
		var b := ring[(i + 1) % ring.size()]
		var length := a.distance_to(b)
		if length < 6.0:
			continue
		var out := _outward(a, b, signed)
		var count := int(length / 4.2)
		for k in count:
			var at := a.lerp(b, (k + 0.5) / count) + out * 0.05
			_arch(_stone, at, (b - a).normalized(), out, floor_y + 0.2, 1.5, 2.8, OPENING, true)
	var roof_ring := Geometry2D.offset_polygon(ring, 0.4)
	_hip(_slab, roof_ring[0] if not roof_ring.is_empty() else ring, eaves, 1.6, SLAB)
	halls += 1
