class_name TetoveHeritage
extends Node3D
## Tetovë's landmarks by the Pena: original interpretations after
## photographs.
##   "painted_mosque"  Xhamia e Larme (Šarena Džamija): a prayer hall whose
##       walls are painted panel by panel (assets/textures/painted_panels.png,
##       tools/build_painted_panels.py) above a stone dado, rows of dark
##       timber windows, a wooden portico on posts with a painted ceiling, a
##       hipped roof of clay tiles on deep eaves, a slim octagonal stone
##       minaret with its balcony and a pointed lead cap, the octagonal türbe
##       in the courtyard and a low stone wall round it.
##   "bey_hamam"  Hamami i Beut: walls of stone laced with brick courses,
##       a row of tiled domes over the hot rooms with small glass oculi, the
##       big dome over the hall.
##   "arabati_tekke"  Arabati Baba Tekke's mapped compound wall
##       (heritage.json, tools/pipeline/tetove_heritage.py) in rubble stone
##       with a tiled coping, the gatehouse where it meets Ljubotenska,
##       Sersem Ali Baba's octagonal türbe and the compound's cypresses; its
##       houses are built by OldQuarter.
## Local frame: each faces -Z. Walls and plinths reach down to the terrain.

const REACH := 2600.0
const DATA_PATH := "res://assets/cities/tetove/heritage.json"
const STONE := Color("#e3ddd2")
const STONE_DARK := Color("#c9c1b3")
const BRICK := Color("#b4674c")
const TIMBER := Color("#ffffff")
const TILE := Color("#ffffff")
const LEAD := Color("#7d8486")
const GLASS := Color("#2a333b")
const OPENING := Color("#2e2a26")
const CYPRESS := Color("#2f4a31")

var _terrain: Terrain
var _stone: SurfaceTool
var _painted: SurfaceTool
var _roof: SurfaceTool
var _timber: SurfaceTool
var _dark: SurfaceTool
## Counts for tests.
var panels := 0
var windows := 0
var domes := 0
var posts := 0
var wall_metres := 0.0
var minaret_top := Vector3.ZERO


func build(landmark_id: String, terrain: Terrain) -> void:
	_terrain = terrain
	_stone = ArchKit.begin()
	_painted = ArchKit.begin()
	_roof = ArchKit.begin()
	_timber = ArchKit.begin()
	_dark = LandmarkKit.begin()
	match landmark_id:
		"painted_mosque":
			_mosque()
		"bey_hamam":
			_hamam()
		"arabati_tekke":
			_tekke()
	_commit(landmark_id)


func _commit(id: String) -> void:
	add_child(ArchKit.node(_stone, ArchKit.material(preload("res://assets/textures/rubble_wall_diff.jpg"),
		preload("res://assets/textures/rubble_wall_nor.jpg"), preload("res://assets/textures/rubble_wall_arm.jpg"), 2.4,
		Color(1.04, 1.02, 0.98)), id + "_Stone", REACH))
	var paint := StandardMaterial3D.new()
	paint.albedo_texture = load("res://assets/textures/painted_panels.png")
	paint.vertex_color_use_as_albedo = true
	paint.vertex_color_is_srgb = true
	# Lime-washed, weathered paint rather than poster colour.
	paint.albedo_color = Color(0.9, 0.86, 0.79)
	paint.roughness = 0.82
	paint.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	add_child(ArchKit.node(_painted, paint, id + "_Painted", REACH))
	add_child(ArchKit.node(_roof, ArchKit.material(preload("res://assets/textures/clay_roof_diff.jpg"),
		preload("res://assets/textures/clay_roof_nor.jpg"), preload("res://assets/textures/clay_roof_arm.jpg"), 2.0,
		Color(0.95, 0.9, 0.88)), id + "_Roof", REACH))
	add_child(ArchKit.node(_timber, ArchKit.material(preload("res://assets/textures/dark_timber_diff.jpg"),
		preload("res://assets/textures/dark_timber_nor.jpg"), preload("res://assets/textures/dark_timber_arm.jpg"), 1.6,
		Color(0.95, 0.88, 0.8)), id + "_Timber", REACH))
	add_child(LandmarkKit.mesh_node(_dark, LandmarkKit.material(0.6), id + "_Detail", REACH * 0.7))


func _ground(x: float, z: float) -> float:
	var parent := get_parent() as Node3D
	if _terrain == null or parent == null:
		return 0.0
	var world := parent.transform * Vector3(x, 0.0, z)
	return _terrain.height_at(world.x, world.z) - parent.position.y


func _low(half: Vector2, c := Vector2.ZERO) -> float:
	var g := INF
	for x: float in [-half.x, 0.0, half.x]:
		for z: float in [-half.y, 0.0, half.y]:
			g = minf(g, _ground(c.x + x, c.y + z))
	return g


func _high(half: Vector2, c := Vector2.ZERO) -> float:
	var g := -INF
	for x: float in [-half.x, 0.0, half.x]:
		for z: float in [-half.y, 0.0, half.y]:
			g = maxf(g, _ground(c.x + x, c.y + z))
	return g


## A painted wall from a to b (both at y0), up to y1, divided into bays of
## about `bay` metres, one atlas panel per bay, facing `out`.
func _painted_wall(a: Vector3, b: Vector3, y0: float, y1: float, out: Vector3, bay: float, seed: int) -> void:
	var length := Vector2(b.x - a.x, b.z - a.z).length()
	var n := maxi(1, roundi(length / bay))
	for k in n:
		var p0 := a.lerp(b, float(k) / n)
		var p1 := a.lerp(b, float(k + 1) / n)
		var tile := (k + seed) % 4
		var u0 := tile * 0.25
		var u1 := u0 + 0.25
		ArchKit.quad_uv(_painted, Vector3(p0.x, y0, p0.z), Vector3(p1.x, y0, p1.z), Vector3(p1.x, y1, p1.z), Vector3(p0.x, y1, p0.z),
			Vector2(u0, 1), Vector2(u1, 1), Vector2(u1, 0), Vector2(u0, 0), Color.WHITE, out)
		panels += 1


## A dark window in a timber frame on the face `out`, its sill centred at `at`.
func _window(at: Vector3, right: Vector3, out: Vector3, size: Vector2) -> void:
	var o := at + out * 0.05
	LandmarkKit.quad_facing(_dark, o - right * size.x * 0.5, o + right * size.x * 0.5,
		o + right * size.x * 0.5 + Vector3.UP * size.y, o - right * size.x * 0.5 + Vector3.UP * size.y, GLASS, out)
	var b := Basis(right, Vector3.UP, out)
	for x: float in [-size.x * 0.5, 0.0, size.x * 0.5]:
		ArchKit.box(_timber, o + right * x + Vector3.UP * size.y * 0.5, Vector3(0.1, size.y + 0.1, 0.08), TIMBER, b)
	for y: float in [0.0, size.y * 0.55, size.y]:
		ArchKit.box(_timber, o + Vector3.UP * y, Vector3(size.x + 0.1, 0.09, 0.08), TIMBER, b)
	windows += 1


## A hipped roof over a w x d rectangle (local X, Z) centred at c, eaves at
## y, rising `rise`, tiles down the slope.
func _hip(c: Vector3, w: float, d: float, rise: float, st: SurfaceTool = null) -> void:
	if st == null:
		st = _roof
	var hw := w * 0.5
	var hd := d * 0.5
	var ridge := maxf(0.0, hw - hd)
	var r0 := c + Vector3(-ridge, rise, 0)
	var r1 := c + Vector3(ridge, rise, 0)
	var a := c + Vector3(-hw, 0, -hd)
	var b := c + Vector3(hw, 0, -hd)
	var cc := c + Vector3(hw, 0, hd)
	var dd := c + Vector3(-hw, 0, hd)
	for q in [[a, b, r1, r0], [cc, dd, r0, r1], [dd, a, r0, r0], [b, cc, r1, r1]]:
		_slope(st, q[0], q[1], q[2], q[3])


func _slope(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	var along := (b - a).normalized()
	var n := (b - a).cross(c - a).normalized()
	if n.y < 0.0:
		n = -n
	var up := n.cross(along).normalized()
	if up.y < 0.0:
		up = -up
	var uv := func(p: Vector3) -> Vector2: return Vector2((p - a).dot(along), -(p - a).dot(up))
	ArchKit.quad_uv(st, a, b, c, d, uv.call(a), uv.call(b), uv.call(c), uv.call(d), TILE, n)


## An octagonal türbe: stone drum, an octagonal tiled roof, arched windows.
func _turbe(c: Vector2, r: float) -> void:
	var g := _low(Vector2(r, r), c) - 0.6
	var top := _high(Vector2(r, r), c) + 3.6
	var centre := Vector3(c.x, 0, c.y)
	ArchKit.ring_wall(_stone, centre, r, g, top, STONE, 8)
	ArchKit.disc(_stone, centre, r, top, STONE_DARK, 8)
	ArchKit.frustum(_roof, centre, r + 0.45, top, 0.15, top + r * 0.85, TILE, 8)
	LandmarkKit.tube(_dark, centre + Vector3.UP * (top + r * 0.8), centre + Vector3.UP * (top + r * 0.8 + 0.9), 0.06, 0.03, Color("#c9a646"), 6)
	# Windows on every other face (ring_wall's corners sit at k * 45°).
	for k in 4:
		var a := TAU * (2 * k + 0.5) / 8.0
		var dir := Vector3(sin(a), 0, -cos(a))
		var right := Vector3.UP.cross(dir).normalized()
		_window(centre + dir * (r * cos(PI / 8.0)) + Vector3.UP * (top - 2.6), right, dir, Vector2(0.7, 1.3))
	domes += 1


# ================================================================== the Painted Mosque

const HALL := Vector2(6.6, 5.6)   # half width (x), half depth (z)
const HALL_Z := 2.0               # the hall's centre behind the anchor
const PORCH := 3.4                # the portico's depth in front of the hall

func _mosque() -> void:
	var front := HALL_Z - HALL.y
	var back := HALL_Z + HALL.y
	var floor_y := _high(Vector2(HALL.x + 1.0, HALL.y + PORCH)) + 0.5
	var low := _low(Vector2(HALL.x + 1.5, HALL.y + PORCH + 1.0)) - 0.6
	var eave := floor_y + 7.2
	# Stone platform under the hall and the portico.
	ArchKit.box(_stone, Vector3(0, (low + floor_y) * 0.5, (front - PORCH + back) * 0.5),
		Vector3(HALL.x * 2 + 1.2, floor_y - low, back - front + PORCH + 0.6), STONE_DARK)
	var corners := [Vector3(-HALL.x, 0, front), Vector3(HALL.x, 0, front), Vector3(HALL.x, 0, back), Vector3(-HALL.x, 0, back)]
	for i in 4:
		var a: Vector3 = corners[i]
		var b: Vector3 = corners[(i + 1) % 4]
		var along := (b - a).normalized()
		var mid := (a + b) * 0.5 - Vector3(0, 0, HALL_Z)
		var out := Vector3(signf(mid.x), 0, 0) if absf(mid.x) > absf(mid.z) else Vector3(0, 0, signf(mid.z))
		# Stone dado, then two tiers of painted panels and a painted frieze.
		ArchKit.wall_quad(_stone, Vector3(a.x, floor_y, a.z), Vector3(b.x, floor_y, b.z), Vector3(b.x, floor_y + 0.9, b.z),
			Vector3(a.x, floor_y + 0.9, a.z), STONE, out)
		_painted_wall(a + out * 0.01, b + out * 0.01, floor_y + 0.9, floor_y + 3.9, out, 1.55, i)
		_painted_wall(a + out * 0.01, b + out * 0.01, floor_y + 3.9, floor_y + 6.6, out, 1.35, i + 2)
		ArchKit.wall_quad(_stone, Vector3(a.x, floor_y + 6.6, a.z), Vector3(b.x, floor_y + 6.6, b.z), Vector3(b.x, eave, b.z),
			Vector3(a.x, eave, a.z), STONE_DARK, out)
		var length := Vector2(b.x - a.x, b.z - a.z).length()
		var count := int(length / 3.1)
		for k in count:
			var p := a.lerp(b, (k + 0.5) / count) + out * 0.02
			if i == 0 and k == count / 2:
				# The door under the portico.
				_window(p + Vector3.UP * floor_y, along, out, Vector2(1.5, 2.6))
				continue
			_window(p + Vector3.UP * (floor_y + 1.4), along, out, Vector2(1.05, 1.7))
			_window(p + Vector3.UP * (floor_y + 4.6), along, out, Vector2(0.8, 1.2))
	# The portico: timber posts and beam, a painted ceiling, the floor.
	var pz := front - PORCH
	ArchKit.box(_timber, Vector3(0, floor_y + 3.9, pz), Vector3(HALL.x * 2 + 0.4, 0.35, 0.3), TIMBER)
	for k in 7:
		var x := -HALL.x + 0.2 + k * (HALL.x * 2 - 0.4) / 6.0
		ArchKit.box(_timber, Vector3(x, floor_y + 1.9, pz), Vector3(0.28, 3.8, 0.28), TIMBER)
		ArchKit.box(_timber, Vector3(x, floor_y + 3.55, pz + 0.25), Vector3(0.18, 0.5, 0.7), TIMBER, Basis(Vector3.RIGHT, 0.6))
		posts += 1
	ArchKit.quad_uv(_painted, Vector3(-HALL.x, floor_y + 4.05, pz), Vector3(HALL.x, floor_y + 4.05, pz),
		Vector3(HALL.x, floor_y + 4.05, front), Vector3(-HALL.x, floor_y + 4.05, front),
		Vector2(0.5, 0), Vector2(0.75, 0), Vector2(0.75, 1), Vector2(0.5, 1), Color.WHITE, Vector3.DOWN)
	ArchKit.box(_timber, Vector3(0, floor_y + 0.08, pz + PORCH * 0.5), Vector3(HALL.x * 2, 0.16, PORCH), Color(0.8, 0.75, 0.7))
	# Steps up to the portico.
	for k in 3:
		ArchKit.box(_stone, Vector3(0, floor_y - 0.2 - k * 0.2, pz - 0.4 - k * 0.38), Vector3(3.2, 0.2, 0.4), STONE_DARK)
	# One hipped roof over the hall and the portico, eaves 1.1 m out.
	var roof_c := Vector3(0, eave, (pz + back) * 0.5)
	var roof_w := HALL.x * 2 + 2.2
	var roof_d := back - pz + 2.2
	_hip(roof_c, roof_w, roof_d, 2.6)
	ArchKit.quad_uv(_timber, roof_c + Vector3(-roof_w * 0.5, -0.05, -roof_d * 0.5), roof_c + Vector3(roof_w * 0.5, -0.05, -roof_d * 0.5),
		roof_c + Vector3(roof_w * 0.5, -0.05, roof_d * 0.5), roof_c + Vector3(-roof_w * 0.5, -0.05, roof_d * 0.5),
		Vector2(0, 0), Vector2(roof_w, 0), Vector2(roof_w, roof_d), Vector2(0, roof_d), TIMBER, Vector3.DOWN)
	# The minaret at the hall's front-left corner: an octagonal stone shaft.
	var m := Vector3(-HALL.x - 1.6, 0, front + 1.8)
	var mlow := _ground(m.x, m.z) - 1.0
	ArchKit.box(_stone, Vector3(m.x, (mlow + floor_y + 1.5) * 0.5, m.z), Vector3(2.4, floor_y + 1.5 - mlow, 2.4), STONE_DARK)
	ArchKit.ring_wall(_stone, m, 0.95, floor_y + 1.5, floor_y + 19.5, STONE, 8)
	ArchKit.frustum(_stone, m, 0.95, floor_y + 19.5, 1.45, floor_y + 20.2, STONE_DARK, 8)
	ArchKit.disc(_stone, m, 1.45, floor_y + 20.2, STONE_DARK, 8)
	for k in 8:
		var a := TAU * k / 8.0
		LandmarkKit.box(_dark, m + Vector3(sin(a) * 1.35, floor_y + 20.7, -cos(a) * 1.35), Vector3(0.06, 1.0, 0.06), Color("#3b2c22"))
	ArchKit.ring_wall(_stone, m, 0.78, floor_y + 20.2, floor_y + 23.0, STONE, 8)
	var lead := LandmarkKit.begin()
	LandmarkKit.tube(lead, m + Vector3.UP * (floor_y + 23.0), m + Vector3.UP * (floor_y + 27.0), 0.9, 0.04, LEAD, 8)
	LandmarkKit.tube(lead, m + Vector3.UP * (floor_y + 26.8), m + Vector3.UP * (floor_y + 27.9), 0.05, 0.03, Color("#c9a646"), 6)
	add_child(LandmarkKit.mesh_node(lead, LandmarkKit.material(0.45, 0.55), "MinaretCap", REACH))
	minaret_top = m + Vector3.UP * (floor_y + 27.9)
	# The türbe in the courtyard and a low wall round the yard.
	_turbe(Vector2(HALL.x + 5.0, back - 1.5), 2.6)
	_yard_wall(Rect2(-HALL.x - 4.0, pz - 3.0, HALL.x * 2 + 12.0, back - pz + 6.0))


## A low rubble wall round the yard with a gap in the front for the gate.
func _yard_wall(r: Rect2) -> void:
	var pts := [Vector2(r.position.x, r.position.y), Vector2(r.end.x, r.position.y), Vector2(r.end.x, r.end.y), Vector2(r.position.x, r.end.y)]
	for i in 4:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % 4]
		var length := a.distance_to(b)
		var steps := maxi(1, int(length / 3.0))
		for k in steps:
			var t0 := float(k) / steps
			var t1 := float(k + 1) / steps
			if i == 0 and absf(lerpf(a.x, b.x, (t0 + t1) * 0.5)) < 2.2:
				continue
			var p := a.lerp(b, (t0 + t1) * 0.5)
			var g := _ground(p.x, p.y)
			ArchKit.box(_stone, Vector3(p.x, g + 0.4, p.y), Vector3(length / steps + 0.05, 1.6, 0.5), STONE_DARK,
				Basis(Vector3.UP, -atan2(b.y - a.y, b.x - a.x)))
			wall_metres += length / steps


# ================================================================== the Bey's hammam

func _hamam() -> void:
	var half := Vector2(13.4, 5.4)
	var low := _low(half) - 0.8
	var floor_y := _high(half) + 0.2
	var top := floor_y + 4.8
	ArchKit.box(_stone, Vector3(0, (low + top) * 0.5, 0), Vector3(half.x * 2, top - low, half.y * 2), STONE)
	# Brick courses laced through the stone, as on Ottoman hammams.
	for y in [floor_y + 1.2, floor_y + 2.4, floor_y + 3.6, top - 0.2]:
		ArchKit.box(_stone, Vector3(0, y, 0), Vector3(half.x * 2 + 0.06, 0.18, half.y * 2 + 0.06), BRICK)
	# A low tiled roof over the vaults, the domes rising through it.
	_hip(Vector3(0, top, 0), half.x * 2 + 0.8, half.y * 2 + 0.8, 1.1)
	# The hall's big dome on a drum, then the hot rooms' smaller domes.
	var specs := [[-8.6, 4.4, 1.9], [-1.8, 2.6, 1.3], [3.2, 2.6, 1.3], [8.2, 2.6, 1.3], [11.4, 1.5, 1.1]]
	for spec: Array in specs:
		var c := Vector3(float(spec[0]), 0, 0)
		var r: float = spec[1]
		var drum: float = spec[2]
		ArchKit.ring_wall(_stone, c, r + 0.2, top, top + drum, STONE_DARK, 16)
		ArchKit.disc(_stone, c, r + 0.25, top + drum, STONE_DARK, 16)
		ArchKit.dome(_roof, c, r, r * 0.8, top + drum, TILE, 20, 7)
		# Glass oculi in the domes over the hot rooms.
		if r < 3.0:
			for k in 6:
				var a := TAU * k / 6.0
				LandmarkKit.sphere(_dark, c + Vector3(sin(a) * r * 0.55, top + drum + r * 0.62, -cos(a) * r * 0.55),
					Vector3(0.14, 0.1, 0.14), Color("#9fc6c2"), 3, 6)
		domes += 1
	# The entrance on the front, small windows high up.
	_window(Vector3(-8.6, floor_y, -half.y - 0.02), Vector3.RIGHT, Vector3.FORWARD, Vector2(1.6, 2.6))
	for x: float in [-11.6, -5.8, 0.0, 5.8, 11.0]:
		_window(Vector3(x, floor_y + 2.9, -half.y - 0.02), Vector3.RIGHT, Vector3.FORWARD, Vector2(0.6, 0.9))


# ================================================================== Arabati Baba Tekke

func _tekke() -> void:
	if not FileAccess.file_exists(DATA_PATH):
		return
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	var tekke: Dictionary = data.tekke
	var ring := PackedVector2Array()
	for p: Array in tekke.wall:
		ring.append(Vector2(float(p[0]), float(p[1])))
	var gate := Vector2(float(tekke.gate[0]), float(tekke.gate[1]))
	var n := ring.size()
	for i in n:
		var a := ring[i]
		var b := ring[(i + 1) % n]
		var length := a.distance_to(b)
		var steps := maxi(1, int(length / 3.0))
		for k in steps:
			var p := a.lerp(b, (k + 0.5) / steps)
			if p.distance_to(gate) < 3.0:
				continue
			var g := _ground(p.x, p.y)
			var basis := Basis(Vector3.UP, -atan2(b.y - a.y, b.x - a.x))
			ArchKit.box(_stone, Vector3(p.x, g + 1.2, p.y), Vector3(length / steps + 0.05, 4.2, 0.7), STONE, basis)
			ArchKit.box(_roof, Vector3(p.x, g + 3.4, p.y), Vector3(length / steps + 0.08, 0.2, 1.1), TILE, basis)
			wall_metres += length / steps
	# The gatehouse: a stone block over an arched passage, a tiled hip roof.
	var g := _ground(gate.x, gate.y)
	var c := Vector2.ZERO
	for p in ring:
		c += p
	c /= n
	var inward := (c - gate).normalized()
	var basis := Basis(Vector3.UP, atan2(inward.x, inward.y))
	var gc := Vector3(gate.x, 0, gate.y)
	ArchKit.box(_stone, gc + Vector3.UP * (g + 2.8), Vector3(5.6, 6.4, 4.4), STONE_DARK, basis)
	var out := -Vector3(inward.x, 0, inward.y)
	var right := Vector3.UP.cross(out).normalized()
	for side: float in [1.0, -1.0]:
		var face := gc + out * 2.22 * side + Vector3.UP * (g - 0.1)
		LandmarkKit.quad_facing(_dark, face - right * 1.2, face + right * 1.2, face + right * 1.2 + Vector3.UP * 2.6,
			face - right * 1.2 + Vector3.UP * 2.6, OPENING, out * side)
		ArchKit.voussoirs(_stone, face + Vector3.UP * 2.6, right, out * side, 1.2, 0.35, 0.15, STONE, BRICK, 9)
	var y := g + 6.0
	var corners := [Vector2(-3.4, -2.8), Vector2(3.4, -2.8), Vector2(3.4, 2.8), Vector2(-3.4, 2.8)]
	var apex := gc + Vector3.UP * (y + 2.0)
	for i in 4:
		var a3 := gc + basis * Vector3(corners[i].x, 0, corners[i].y) + Vector3.UP * y
		var b3 := gc + basis * Vector3(corners[(i + 1) % 4].x, 0, corners[(i + 1) % 4].y) + Vector3.UP * y
		_slope(_roof, a3, b3, apex, apex)
	# Sersem Ali Baba's türbe near the middle, cypresses round the yard.
	_turbe(c + inward * 12.0, 3.2)
	var trees := LandmarkKit.begin()
	for k in 14:
		var t := float(k) / 14.0
		var p := ring[int(t * n) % n].lerp(c, 0.22 + 0.1 * (k % 3))
		var tg := _ground(p.x, p.y)
		var h := 9.0 + 3.0 * float((k * 7) % 5) / 4.0
		LandmarkKit.tube(trees, Vector3(p.x, tg, p.y), Vector3(p.x, tg + 1.2, p.y), 0.18, 0.15, Color("#4a3a2c"), 6)
		LandmarkKit.tube(trees, Vector3(p.x, tg + 0.8, p.y), Vector3(p.x, tg + h, p.y), 1.1, 0.08, CYPRESS, 8)
	add_child(LandmarkKit.mesh_node(trees, LandmarkKit.material(0.9), "TekkeCypresses", REACH))
