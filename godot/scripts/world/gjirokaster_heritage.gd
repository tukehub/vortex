class_name GjirokasterHeritage
extends Node3D
## Gjirokastër's landmarks below the castle: original interpretations after
## photographs.
##   "bazaar_mosque"   Xhamia e Pazarit (1757) over the bazaar crossroads: a
##       square prayer hall of grey ashlar on a vaulted base of shops, a
##       lead-grey dome on an octagonal drum, a portico of three arches under
##       three small domes, a slim stone minaret with its balcony and a
##       pointed lead cap.
##   "cerciz_topulli"  Çerçiz Topulli in bronze, rifle in hand, in his
##       fustanella and plis, on a stepped plinth in his square.
##   "zekate_house"    Shtëpia e Zekateve (1812) on the Palorto slope: twin
##       stone towers either side of a two-tier arcaded gallery, a
##       whitewashed top floor with its rows of windows, stone-slab roofs.
## Local frame: each faces -Z. Walls and plinths reach down to the terrain.

const REACH := 2400.0
const ASHLAR := Color("#e9e9e6")
const ASHLAR_DARK := Color("#cfd0cd")
const LEAD := Color("#7d8486")
const OPENING := Color("#2e2a26")
const TIMBER := Color("#3b2c22")
const PLASTER := Color("#f7f6f1")
const SLAB := Color("#e4e4e4")
const BRONZE := Color("#4f4b3c")
const GLASS := Color("#2a333b")

var _terrain: Terrain
var _stone: SurfaceTool
var _plaster: SurfaceTool
var _slab: SurfaceTool
var _dark: SurfaceTool
## Counts for tests: arches, windows and domes built.
var arches := 0
var windows := 0
var domes := 0
var minaret_top := Vector3.ZERO


func build(landmark_id: String, terrain: Terrain) -> void:
	_terrain = terrain
	_stone = ArchKit.begin()
	_plaster = ArchKit.begin()
	_slab = ArchKit.begin()
	_dark = LandmarkKit.begin()
	match landmark_id:
		"bazaar_mosque":
			_mosque()
		"cerciz_topulli":
			_topulli()
			return
		"zekate_house":
			_zekate()
	_commit(landmark_id)


func _commit(id: String) -> void:
	add_child(ArchKit.node(_stone, ArchKit.material(preload("res://assets/textures/rubble_wall_diff.jpg"),
		preload("res://assets/textures/rubble_wall_nor.jpg"), preload("res://assets/textures/rubble_wall_arm.jpg"), 2.4,
		Color(0.98, 1.0, 1.03)), id + "_Stone", REACH))
	add_child(ArchKit.node(_plaster, ArchKit.material(preload("res://assets/textures/stucco_diff.jpg"),
		preload("res://assets/textures/stucco_nor.jpg"), preload("res://assets/textures/stucco_arm.jpg"), 2.2,
		Color(1.05, 1.05, 1.04), 0.7), id + "_Plaster", REACH))
	add_child(ArchKit.node(_slab, ArchKit.material(load("res://assets/textures/stone_slab_roof_diff.jpg"),
		load("res://assets/textures/stone_slab_roof_nor.jpg"), load("res://assets/textures/stone_slab_roof_arm.jpg"), 2.2,
		Color(0.92, 0.92, 0.92)), id + "_Roof", REACH))
	add_child(LandmarkKit.mesh_node(_dark, LandmarkKit.material(0.7), id + "_Openings", REACH * 0.6))


func _ground(x: float, z: float) -> float:
	var parent := get_parent() as Node3D
	if _terrain == null or parent == null:
		return 0.0
	var world := parent.transform * Vector3(x, 0.0, z)
	return _terrain.height_at(world.x, world.z) - parent.position.y


func _low(half: Vector2) -> float:
	var g := INF
	for x: float in [-half.x, 0.0, half.x]:
		for z: float in [-half.y, 0.0, half.y]:
			g = minf(g, _ground(x, z))
	return g


func _high(half: Vector2) -> float:
	var g := -INF
	for x: float in [-half.x, 0.0, half.x]:
		for z: float in [-half.y, 0.0, half.y]:
			g = maxf(g, _ground(x, z))
	return g


## A round-headed opening on the face whose outward normal is `out`.
func _arch(foot: Vector3, right: Vector3, out: Vector3, w: float, rise: float, dressed := true, open := false) -> void:
	if open:
		# An open arcade: only the voussoirs over the gap.
		ArchKit.voussoirs(_stone, foot + Vector3.UP * rise, right, out, w * 0.5, 0.3, 0.12, ASHLAR, ASHLAR_DARK, 9)
		arches += 1
		return
	LandmarkKit.quad_facing(_dark, foot + out * 0.03 - right * w * 0.5, foot + out * 0.03 + right * w * 0.5,
		foot + out * 0.03 + right * w * 0.5 + Vector3.UP * rise, foot + out * 0.03 - right * w * 0.5 + Vector3.UP * rise, OPENING, out)
	var c := foot + out * 0.03 + Vector3.UP * rise
	for k in 10:
		var a0 := PI * k / 10.0
		var a1 := PI * (k + 1) / 10.0
		var p0 := c + (right * cos(a0) + Vector3.UP * sin(a0)) * w * 0.5
		var p1 := c + (right * cos(a1) + Vector3.UP * sin(a1)) * w * 0.5
		LandmarkKit.quad_facing(_dark, c, p0, p1, p1, OPENING, out)
	if dressed:
		ArchKit.voussoirs(_stone, foot + Vector3.UP * rise, right, out, w * 0.5, 0.3, 0.12, ASHLAR, ASHLAR_DARK, 9)
	arches += 1


## A shuttered window: dark glass in a timber frame on the face `out`.
func _window(at: Vector3, right: Vector3, out: Vector3, size: Vector2) -> void:
	var o := at + out * 0.04
	LandmarkKit.quad_facing(_dark, o - right * size.x * 0.5, o + right * size.x * 0.5,
		o + right * size.x * 0.5 + Vector3.UP * size.y, o - right * size.x * 0.5 + Vector3.UP * size.y, GLASS, out)
	var b := Basis(right, Vector3.UP, out)
	for x: float in [-size.x * 0.5, 0.0, size.x * 0.5]:
		LandmarkKit.box(_dark, o + right * x + Vector3.UP * size.y * 0.5, Vector3(0.08, size.y, 0.06), TIMBER, b)
	for y: float in [0.0, size.y * 0.5, size.y]:
		LandmarkKit.box(_dark, o + Vector3.UP * y, Vector3(size.x + 0.08, 0.08, 0.06), TIMBER, b)
	windows += 1


## Hipped roof of stone slabs over a w x d rectangle centred at `c`.
func _hip(c: Vector3, w: float, d: float, rise: float, basis := Basis.IDENTITY) -> void:
	if w < d:
		_hip(c, d, w, rise, basis * Basis(Vector3.UP, PI * 0.5))
		return
	var hw := w * 0.5
	var hd := d * 0.5
	var ridge := hw - hd
	var r0 := c + basis * Vector3(-ridge, rise, 0)
	var r1 := c + basis * Vector3(ridge, rise, 0)
	var a := c + basis * Vector3(-hw, 0, -hd)
	var b := c + basis * Vector3(hw, 0, -hd)
	var cc := c + basis * Vector3(hw, 0, hd)
	var dd := c + basis * Vector3(-hw, 0, hd)
	_roof_quad(a, b, r1, r0)
	_roof_quad(cc, dd, r0, r1)
	_roof_quad(dd, a, r0, r0)
	_roof_quad(b, cc, r1, r1)


func _roof_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	var along := (b - a).normalized()
	var n := (b - a).cross(c - a).normalized()
	if n.y < 0.0:
		n = -n
	var up_slope := n.cross(along).normalized()
	if up_slope.y < 0.0:
		up_slope = -up_slope
	var uv := func(p: Vector3) -> Vector2: return Vector2((p - a).dot(along), -(p - a).dot(up_slope))
	ArchKit.quad_uv(_slab, a, b, c, d, uv.call(a), uv.call(b), uv.call(c), uv.call(d), SLAB, n)


# ================================================================== the mosque

## The hall's centre sits HALL_Z behind the anchor so the portico's front
## (PORTICO_FRONT) stays clear of Rruga Ismail Kadare in front of it.
const HALL_Z := 2.6
const HALL_HALF := 6.3
const PORTICO_DEPTH := 4.4

func _mosque() -> void:
	var front := HALL_Z - HALL_HALF - PORTICO_DEPTH
	var back := HALL_Z + HALL_HALF
	var low := _low(Vector2(7.5, 8.5)) - 1.0
	var floor_y := _high(Vector2(7.0, 7.0)) + 3.2
	# The vaulted base of shops the mosque stands on, under the portico too.
	ArchKit.box(_stone, Vector3(0, (low + floor_y) * 0.5, (front + back) * 0.5), Vector3(HALL_HALF * 2 + 1.0, floor_y - low, back - front), ASHLAR_DARK)
	var faces := [-front, HALL_HALF + 0.5, back, HALL_HALF + 0.5]
	for side in 4:
		var basis := Basis(Vector3.UP, side * PI * 0.5)
		var out := basis * Vector3(0, 0, -1)
		var right := basis * Vector3(1, 0, 0)
		var shift := Vector3(0, 0, (front + back) * 0.5) if side % 2 == 1 else Vector3.ZERO
		for x: float in [-4.4, 0.0, 4.4]:
			var foot: Vector3 = basis * Vector3(x, 0, -float(faces[side])) + shift
			foot.y = floor_y - 2.8
			_arch(foot, right, out, 1.7, 1.1)
	# The prayer hall.
	var eave := floor_y + 8.2
	ArchKit.box(_stone, Vector3(0, (floor_y + eave) * 0.5, HALL_Z), Vector3(HALL_HALF * 2, eave - floor_y, HALL_HALF * 2), ASHLAR)
	ArchKit.box(_stone, Vector3(0, eave + 0.15, HALL_Z), Vector3(HALL_HALF * 2 + 0.4, 0.3, HALL_HALF * 2 + 0.4), ASHLAR_DARK)
	for side in 4:
		var basis := Basis(Vector3.UP, side * PI * 0.5)
		var out := basis * Vector3(0, 0, -1)
		var right := basis * Vector3(1, 0, 0)
		var face := basis * Vector3(0, 0, -HALL_HALF) + Vector3(0, 0, HALL_Z)
		for x: float in [-3.4, 0.0, 3.4]:
			if side == 0 and x == 0.0:
				_arch(face + right * x + Vector3.UP * floor_y, right, out, 1.8, 2.1)
				continue
			_window(face + right * x + Vector3.UP * (floor_y + 1.4), right, out, Vector2(1.0, 1.9))
			_arch(face + right * x + Vector3.UP * (floor_y + 5.0), right, out, 0.8, 0.9)
	# Octagonal drum and the lead dome.
	var hall := Vector3(0, 0, HALL_Z)
	var drum_top := eave + 2.0
	ArchKit.ring_wall(_stone, hall, 5.6, eave, drum_top, ASHLAR, 8)
	ArchKit.disc(_stone, hall, 5.8, drum_top, ASHLAR_DARK, 8, 5.3)
	for k in 8:
		var a := TAU * (k + 0.5) / 8.0
		var d := Vector3(sin(a), 0, -cos(a))
		_arch(hall + Vector3.UP * (eave + 0.5) + d * 5.25, Vector3.UP.cross(d).normalized(), d, 0.6, 0.7, false)
	var dome := LandmarkKit.begin()
	LandmarkKit.sphere(dome, hall + Vector3.UP * drum_top, Vector3(5.35, 4.4, 5.35), LEAD, 7, 16)
	LandmarkKit.tube(dome, hall + Vector3.UP * (drum_top + 4.3), hall + Vector3.UP * (drum_top + 6.0), 0.12, 0.05, Color("#c9a646"), 6)
	LandmarkKit.sphere(dome, hall + Vector3.UP * (drum_top + 5.2), Vector3(0.22, 0.22, 0.22), Color("#c9a646"), 4, 8)
	domes += 1
	# The portico: three arches on four columns under three small domes.
	var pz := front + PORTICO_DEPTH * 0.5
	ArchKit.box(_stone, Vector3(0, floor_y + 0.15, pz), Vector3(HALL_HALF * 2, 0.3, PORTICO_DEPTH), ASHLAR_DARK)
	var col_z := front + 0.4
	for x: float in [-6.0, -2.0, 2.0, 6.0]:
		ArchKit.frustum(_stone, Vector3(x, 0, col_z), 0.32, floor_y + 0.3, 0.28, floor_y + 3.6, ASHLAR, 10)
	ArchKit.box(_stone, Vector3(0, floor_y + 4.5, col_z), Vector3(HALL_HALF * 2 + 0.2, 1.8, 0.6), ASHLAR)
	ArchKit.box(_stone, Vector3(0, floor_y + 5.55, pz), Vector3(HALL_HALF * 2 + 0.3, 0.3, PORTICO_DEPTH + 0.2), ASHLAR_DARK)
	for x: float in [-4.0, 0.0, 4.0]:
		_arch(Vector3(x, floor_y + 0.3, col_z - 0.32), Vector3.RIGHT, Vector3.FORWARD, 3.2, 3.3, true, true)
		LandmarkKit.sphere(dome, Vector3(x, floor_y + 5.7, pz), Vector3(1.7, 1.3, 1.7), LEAD, 5, 12)
		domes += 1
	# The minaret on the hall's north-east corner.
	var m := Vector3(HALL_HALF + 1.4, 0, HALL_Z - HALL_HALF + 1.6)
	var mlow := _ground(m.x, m.z) - 1.0
	ArchKit.box(_stone, Vector3(m.x, (mlow + floor_y + 2.0) * 0.5, m.z), Vector3(2.6, floor_y + 2.0 - mlow, 2.6), ASHLAR_DARK)
	ArchKit.ring_wall(_stone, m, 1.0, floor_y + 2.0, floor_y + 21.0, ASHLAR, 12)
	ArchKit.frustum(_stone, m, 1.0, floor_y + 21.0, 1.55, floor_y + 21.7, ASHLAR_DARK, 12)
	ArchKit.disc(_stone, m, 1.55, floor_y + 21.7, ASHLAR_DARK, 12)
	for k in 12:
		var a := TAU * k / 12.0
		LandmarkKit.box(_dark, m + Vector3(sin(a) * 1.45, floor_y + 22.2, -cos(a) * 1.45), Vector3(0.06, 1.0, 0.06), TIMBER)
	ArchKit.ring_wall(_stone, m, 0.82, floor_y + 21.7, floor_y + 25.0, ASHLAR, 12)
	LandmarkKit.tube(dome, m + Vector3.UP * (floor_y + 25.0), m + Vector3.UP * (floor_y + 29.0), 0.95, 0.04, LEAD, 12)
	LandmarkKit.tube(dome, m + Vector3.UP * (floor_y + 28.8), m + Vector3.UP * (floor_y + 29.9), 0.05, 0.03, Color("#c9a646"), 6)
	minaret_top = m + Vector3.UP * (floor_y + 29.9)
	add_child(LandmarkKit.mesh_node(dome, LandmarkKit.material(0.45, 0.55), "BazaarMosqueLead", REACH))


# ================================================================== Çerçiz Topulli

func _topulli() -> void:
	var stone := ArchKit.begin()
	var g := minf(minf(_ground(-2.2, -2.2), _ground(2.2, -2.2)), minf(_ground(-2.2, 2.2), _ground(2.2, 2.2)))
	for step in [[4.4, 0.35], [3.5, 0.35]]:
		ArchKit.box(stone, Vector3(0, g + float(step[1]) * 0.5, 0), Vector3(step[0], step[1], step[0]), ASHLAR_DARK)
		g += float(step[1])
	ArchKit.box(stone, Vector3(0, g + 1.5, 0), Vector3(2.0, 3.0, 2.0), ASHLAR)
	ArchKit.box(stone, Vector3(0, g + 3.1, 0), Vector3(2.3, 0.2, 2.3), ASHLAR_DARK)
	ArchKit.box(stone, Vector3(0, g + 1.9, -1.02), Vector3(1.4, 0.24, 0.04), Color("#4a4434"))
	add_child(ArchKit.node(stone, ArchKit.material(preload("res://assets/textures/rubble_wall_diff.jpg"),
		preload("res://assets/textures/rubble_wall_nor.jpg"), preload("res://assets/textures/rubble_wall_arm.jpg"), 2.0,
		Color(0.98, 1.0, 1.03)), "TopulliPlinth", REACH))
	var top := g + 3.2
	var st := LandmarkKit.begin()
	var b := BRONZE
	# Legs in leggings, the pleated fustanella flaring to the knee.
	for x: float in [-0.16, 0.16]:
		LandmarkKit.tube(st, Vector3(x * 1.4, top, 0), Vector3(x, top + 0.95, 0), 0.1, 0.12, b.darkened(0.15), 8)
		LandmarkKit.box(st, Vector3(x * 1.4, top + 0.07, -0.08), Vector3(0.18, 0.14, 0.34), b.darkened(0.25))
	LandmarkKit.tube(st, Vector3(0, top + 0.75, 0), Vector3(0, top + 1.3, 0), 0.62, 0.3, b.lightened(0.06), 16)
	# Waistcoat, sash and shoulders.
	LandmarkKit.tube(st, Vector3(0, top + 1.25, 0), Vector3(0, top + 2.05, 0), 0.31, 0.36, b, 10)
	LandmarkKit.tube(st, Vector3(0, top + 1.28, 0), Vector3(0, top + 1.45, 0), 0.34, 0.34, b.darkened(0.25), 10)
	LandmarkKit.sphere(st, Vector3(0, top + 2.05, 0), Vector3(0.44, 0.16, 0.25), b, 5, 10)
	# Head with moustache, the white felt plis (still bronze).
	LandmarkKit.tube(st, Vector3(0, top + 2.1, 0), Vector3(0, top + 2.28, 0), 0.09, 0.09, b, 8)
	LandmarkKit.sphere(st, Vector3(0, top + 2.43, -0.02), Vector3(0.14, 0.17, 0.15), b.lightened(0.05), 6, 10)
	LandmarkKit.tube(st, Vector3(0, top + 2.53, -0.01), Vector3(0, top + 2.66, -0.01), 0.15, 0.13, b.lightened(0.08), 10)
	# Left hand on the hip; right arm raised, the rifle held up and forward.
	LandmarkKit.tube(st, Vector3(-0.42, top + 2.0, 0), Vector3(-0.5, top + 1.62, 0.02), 0.09, 0.08, b, 8)
	LandmarkKit.tube(st, Vector3(-0.5, top + 1.62, 0.02), Vector3(-0.3, top + 1.42, -0.06), 0.08, 0.07, b, 8)
	LandmarkKit.tube(st, Vector3(0.42, top + 2.0, 0), Vector3(0.6, top + 2.45, -0.18), 0.09, 0.08, b, 8)
	LandmarkKit.tube(st, Vector3(0.6, top + 2.45, -0.18), Vector3(0.66, top + 2.95, -0.3), 0.08, 0.07, b, 8)
	LandmarkKit.tube(st, Vector3(0.7, top + 2.2, -0.12), Vector3(0.62, top + 3.55, -0.42), 0.035, 0.025, b.darkened(0.3), 6)
	LandmarkKit.box(st, Vector3(0.72, top + 2.05, -0.08), Vector3(0.09, 0.4, 0.16), b.darkened(0.3), Basis(Vector3.RIGHT, -0.3))
	add_child(LandmarkKit.mesh_node(st, LandmarkKit.material(0.42, 0.65), "TopulliBronze", REACH))


# ================================================================== Zekate House

func _zekate() -> void:
	var low := _low(Vector2(10.0, 7.0)) - 1.5
	var floor_y := _high(Vector2(9.5, 6.5)) + 0.4
	var tower_top := floor_y + 12.6
	var body_top := floor_y + 11.4
	# The main body behind, its two stone floors and the whitewashed top.
	ArchKit.box(_stone, Vector3(0, (low + floor_y + 7.6) * 0.5, 2.0), Vector3(16.0, floor_y + 7.6 - low, 8.0), ASHLAR)
	ArchKit.box(_plaster, Vector3(0, (floor_y + 7.6 + body_top) * 0.5, 2.0), Vector3(16.0, body_top - floor_y - 7.6, 8.0), PLASTER)
	# The twin towers either side of the front.
	for x: float in [-5.6, 5.6]:
		ArchKit.box(_stone, Vector3(x, (low + floor_y + 8.4) * 0.5, -3.0), Vector3(4.8, floor_y + 8.4 - low, 6.0), ASHLAR)
		ArchKit.box(_plaster, Vector3(x, (floor_y + 8.4 + tower_top) * 0.5, -3.0), Vector3(4.8, tower_top - floor_y - 8.4, 6.0), PLASTER)
		ArchKit.box(_stone, Vector3(x, floor_y + 8.5, -3.0), Vector3(5.0, 0.2, 6.2), ASHLAR_DARK)
		# Slit windows low, small windows in the stone, a row up top.
		_window(Vector3(x, floor_y + 2.2, -6.0), Vector3.RIGHT, Vector3.FORWARD, Vector2(0.4, 0.7))
		_window(Vector3(x, floor_y + 5.2, -6.0), Vector3.RIGHT, Vector3.FORWARD, Vector2(0.8, 1.2))
		for wx: float in [-1.4, 0.0, 1.4]:
			_window(Vector3(x + wx, floor_y + 9.3, -6.0), Vector3.RIGHT, Vector3.FORWARD, Vector2(0.84, 1.66))
		_hip(Vector3(x, tower_top + 0.05, -3.0), 5.8, 7.0, 2.1)
	# Between the towers: the two-tier arcade, three arches on each storey.
	ArchKit.box(_stone, Vector3(0, (low + floor_y + 2.4) * 0.5, -2.6), Vector3(6.4, floor_y + 2.4 - low, 5.2), ASHLAR_DARK)
	for tier in 2:
		var y := floor_y + 2.6 + tier * 4.2
		ArchKit.box(_stone, Vector3(0, y - 0.15, -2.6), Vector3(6.4, 0.3, 5.2), ASHLAR_DARK)
		for x: float in [-2.1, 0.0, 2.1]:
			_arch(Vector3(x, y, -0.5), Vector3.RIGHT, Vector3.FORWARD, 1.7, 2.2)
		for x: float in [-3.15, -1.05, 1.05, 3.15]:
			ArchKit.box(_stone, Vector3(x, y + 1.6, -5.1), Vector3(0.36, 3.2, 0.36), ASHLAR)
		ArchKit.box(_stone, Vector3(0, y + 3.6, -5.1), Vector3(6.4, 0.8, 0.4), ASHLAR)
	# The top floor of the middle, whitewashed with its row of windows.
	ArchKit.box(_plaster, Vector3(0, (floor_y + 11.0 + body_top) * 0.5 - 0.6, -2.6), Vector3(6.4, 2.0, 5.2), PLASTER)
	for wx: float in [-2.2, -0.75, 0.75, 2.2]:
		_window(Vector3(wx, floor_y + 9.9, -5.22), Vector3.RIGHT, Vector3.FORWARD, Vector2(0.84, 1.4))
	# Windows on the body's sides and back.
	for side: float in [-1.0, 1.0]:
		for z: float in [0.0, 3.6]:
			_window(Vector3(side * 8.02, floor_y + 8.6, z), Vector3(0, 0, -side), Vector3(side, 0, 0), Vector2(0.84, 1.66))
			_window(Vector3(side * 8.02, floor_y + 4.6, z), Vector3(0, 0, -side), Vector3(side, 0, 0), Vector2(0.7, 1.1))
	_hip(Vector3(0, body_top + 0.05, 1.2), 17.0, 9.6, 2.6)
	# Tall stone chimneys.
	for x: float in [-3.5, 3.5]:
		ArchKit.box(_stone, Vector3(x, body_top + 2.6, 3.2), Vector3(0.8, 4.0, 0.8), ASHLAR)
		ArchKit.box(_slab, Vector3(x, body_top + 4.7, 3.2), Vector3(1.2, 0.14, 1.2), SLAB)
