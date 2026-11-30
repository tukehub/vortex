class_name PrishtineLandmarks
extends Node3D
## Prishtina's landmarks round the lap: clean, original interpretations after
## photographs, in a few flat-coloured materials each.
##   "national_library"  Biblioteka Kombëtare (Andrija Mutnjaković, 1982):
##       a cluster of stone cubes of different heights, each crowned with
##       white domes (99 in the building) and wrapped in a dark metal lattice.
##   "prishtine_cathedral"  Katedralja Shën Nënë Tereza (2017): a cream nave
##       under a red-tiled roof with lower aisles, a rose window over the
##       portal and the tall square bell tower with its spire on the corner.
##   "newborn"  NEWBORN (2008): seven three-metre letters on a low plinth,
##       painted the yellow of its first edition.
##   "grand_hotel"  Grand Hotel Prishtina: the banded slab on its podium
##       with the red sign on the roof.
##   "sahat_kulla"  The Clock Tower: a stone shaft, the clock storey, the
##       open belfry and its lead roof.
##   "carshi_mosque", "jashar_pasha_mosque"  A domed prayer hall with an
##       octagonal drum, a three-domed portico and a slim stone minaret.
## Local frame: each faces -Z. Plinths reach down to the terrain.

const REACH := 2600.0
const CREAM := Color("#eee6d6")
const STONE := Color("#d9cfbd")
const STONE_DARK := Color("#b9ad98")
const WHITE := Color("#f6f4ef")
const METAL := Color("#3c4043")
const GLASS := Color("#2d3843")
const LEAD := Color("#7e878b")
const ROOF := Color("#ffffff")
const NEWBORN_YELLOW := Color("#f3c20f")
const SIGN_RED := Color("#e0262f")

var _terrain: Terrain
var _stone: SurfaceTool     # ashlar walls (mosques, tower, plinths)
var _plaster: SurfaceTool   # smooth rendered walls
var _roof: SurfaceTool      # clay tiles
var _flat: SurfaceTool      # vertex-coloured, no texture (domes, lattice, glass, letters)
## Counts for tests.
var domes := 0
var letters := 0
var top := 0.0


func build(landmark_id: String, terrain: Terrain) -> void:
	_terrain = terrain
	_stone = ArchKit.begin()
	_plaster = ArchKit.begin()
	_roof = ArchKit.begin()
	_flat = ArchKit.begin()
	# Tubes add vertices without a UV of their own: seed one so every
	# vertex of a stream carries the same format.
	for st: SurfaceTool in [_stone, _plaster, _roof, _flat]:
		st.set_uv(Vector2.ZERO)
	match landmark_id:
		"national_library":
			_library()
		"prishtine_cathedral":
			_cathedral()
		"newborn":
			_newborn()
		"grand_hotel":
			_grand_hotel()
		"sahat_kulla":
			_clock_tower()
		"carshi_mosque":
			_mosque(13.0, 8.5, 6.2, 27.0, true)
		"jashar_pasha_mosque":
			_mosque(11.0, 8.0, 5.4, 24.0, false)
	_commit(landmark_id)


func _commit(id: String) -> void:
	add_child(ArchKit.node(_stone, ArchKit.material(preload("res://assets/textures/ashlar_buff_diff.jpg"),
		preload("res://assets/textures/ashlar_buff_nor.jpg"), preload("res://assets/textures/ashlar_buff_arm.jpg"), 2.2,
		Color(1.02, 1.0, 0.97)), id + "_Stone", REACH))
	add_child(ArchKit.node(_plaster, ArchKit.material(preload("res://assets/textures/stucco_diff.jpg"),
		preload("res://assets/textures/stucco_nor.jpg"), preload("res://assets/textures/stucco_arm.jpg"), 3.0,
		Color(1.06, 1.05, 1.02), 0.5), id + "_Plaster", REACH))
	add_child(ArchKit.node(_roof, ArchKit.material(preload("res://assets/textures/clay_roof_diff.jpg"),
		preload("res://assets/textures/clay_roof_nor.jpg"), preload("res://assets/textures/clay_roof_arm.jpg"), 2.0,
		Color(0.92, 0.82, 0.78)), id + "_Roof", REACH))
	add_child(ArchKit.node(_flat, LandmarkKit.material(0.45, 0.15), id + "_Detail", REACH))


func _ground(x: float, z: float) -> float:
	var parent := get_parent() as Node3D
	if _terrain == null or parent == null:
		return 0.0
	var world := parent.transform * Vector3(x, 0.0, z)
	return _terrain.height_at(world.x, world.z) - parent.position.y


## Lowest ground under a rectangle of half size `half` round `c`.
func _low(half: Vector2, c := Vector2.ZERO) -> float:
	var g := INF
	for x: float in [-half.x, 0.0, half.x]:
		for z: float in [-half.y, 0.0, half.y]:
			g = minf(g, _ground(c.x + x, c.y + z))
	return g


func _dome(st: SurfaceTool, c: Vector3, r: float, rise: float, col: Color, segments := 24) -> void:
	ArchKit.dome(st, c, r, rise, c.y, col, segments, 8)
	domes += 1


## The library's diagonal lattice, `off` in front of the face from a to b
## (bottom corners, outward normal `out`) between y0 and y1: two families of
## bars at 45 degrees, `step` metres apart, each one box clipped to the face.
func _lattice(a: Vector3, b: Vector3, out: Vector3, y0: float, y1: float, step: float, off := 0.55) -> void:
	var along := b - a
	var length := along.length()
	var dir := along / length
	var height := y1 - y0
	var normal := out.normalized()
	for family: float in [1.0, -1.0]:
		# Lines u = family * v + c in face coordinates (u along, v up).
		var c := -height if family > 0.0 else 0.0
		var c_end := length if family > 0.0 else length + height
		while c <= c_end:
			var pts: Array[Vector2] = []
			for v: float in [0.0, height]:
				var u := family * v + c
				if u >= 0.0 and u <= length:
					pts.append(Vector2(u, v))
			for u: float in [0.0, length]:
				var v := (u - c) * family
				if v > 0.0 and v < height:
					pts.append(Vector2(u, v))
			if pts.size() >= 2:
				var p0 := a + dir * pts[0].x + Vector3.UP * (y0 - a.y + pts[0].y) + normal * off
				var p1 := a + dir * pts[1].x + Vector3.UP * (y0 - a.y + pts[1].y) + normal * off
				var span := p1 - p0
				if span.length() > 0.5:
					var axis := span.normalized()
					var basis := Basis(axis.cross(normal).normalized(), axis, normal)
					ArchKit.box(_flat, (p0 + p1) * 0.5, Vector3(0.32, span.length(), 0.28), METAL, basis)
			c += step


# ---------------------------------------------------------------- library
func _library() -> void:
	# Nine stone cubes on a 3 x 3 grid, the middle ones taller, cut back at a
	# corner as the real building steps. Each cube is cantilevered over a
	# stone pier on a stepped plinth, wrapped in the dark lattice and crowned
	# with white domes.
	var side := 21.0
	var heights := [[0.0, 13.0, 10.0], [13.0, 17.0, 14.0], [10.0, 14.0, 11.0]]
	var floor_y := _low(Vector2(36, 36))
	var base := _ground(0, 0) - floor_y
	for step in 3:
		var grow := (2 - step) * 2.4
		ArchKit.box(_stone, Vector3(0, floor_y + (base + 0.4 * (step + 1)) * 0.5, 0),
			Vector3(side * 3 + 4 + grow * 2, base + 0.4 * (step + 1), side * 3 + 4 + grow * 2), STONE_DARK if step < 2 else STONE)
	var deck := floor_y + base + 1.2
	var lift := 5.0
	for i in 3:
		for j in 3:
			var h: float = heights[i][j]
			if h <= 0.0:
				continue
			var c := Vector3((i - 1) * side, deck, (j - 1) * side)
			# The pier and the dark recess under the cantilever.
			ArchKit.box(_stone, c + Vector3.UP * lift * 0.5, Vector3(side * 0.42, lift, side * 0.42), STONE)
			ArchKit.box(_flat, c + Vector3.UP * lift * 0.5, Vector3(side * 0.7, lift - 0.2, side * 0.7), GLASS)
			var y0 := deck + lift
			ArchKit.box(_plaster, Vector3(c.x, y0 + h * 0.5, c.z), Vector3(side - 1.2, h, side - 1.2), CREAM)
			for face in 4:
				var out := Basis(Vector3.UP, face * PI * 0.5) * Vector3(0, 0, -1)
				var right := Vector3.UP.cross(out)
				var centre := c + out * (side * 0.5 - 0.6)
				var a := centre - right * (side * 0.5 - 0.6)
				var b := centre + right * (side * 0.5 - 0.6)
				_lattice(Vector3(a.x, y0, a.z), Vector3(b.x, y0, b.z), out, y0 + 0.3, y0 + h - 0.2, 2.6)
			# The domes: a big one in the middle, a ring of small ones round it.
			var roof_y := y0 + h
			ArchKit.box(_plaster, Vector3(c.x, roof_y + 0.2, c.z), Vector3(side - 0.8, 0.4, side - 0.8), WHITE)
			_dome(_flat, Vector3(c.x, roof_y + 0.4, c.z), side * 0.26, side * 0.2, WHITE, 28)
			for k in 8:
				var ang := TAU * k / 8.0
				var p := Vector3(c.x + cos(ang) * side * 0.37, roof_y + 0.4, c.z + sin(ang) * side * 0.37)
				_dome(_flat, p, side * 0.08, side * 0.07, WHITE, 12)
			top = maxf(top, roof_y + side * 0.2)


# ---------------------------------------------------------------- cathedral
func _cathedral() -> void:
	var length := 58.0
	var nave_w := 18.0
	var aisle_w := 8.0
	var wall_h := 19.0
	var aisle_h := 11.0
	var floor_y := _low(Vector2(20, 32))
	var lift := _ground(0, 0) - floor_y
	var y0 := floor_y
	var plinth := lift + 1.2
	ArchKit.box(_stone, Vector3(0, y0 + plinth * 0.5, 0), Vector3(nave_w + aisle_w * 2 + 2, plinth, length + 6), STONE_DARK)
	y0 += plinth
	# Nave and aisles.
	ArchKit.box(_plaster, Vector3(0, y0 + wall_h * 0.5, 0), Vector3(nave_w, wall_h, length), CREAM)
	for s: float in [-1.0, 1.0]:
		ArchKit.box(_plaster, Vector3(s * (nave_w + aisle_w) * 0.5, y0 + aisle_h * 0.5, 2.0), Vector3(aisle_w, aisle_h, length - 8.0), CREAM)
		_slope_roof(Vector3(s * nave_w * 0.5, y0 + aisle_h + 3.0, 2.0), Vector3(s * (nave_w * 0.5 + aisle_w + 0.6), y0 + aisle_h - 0.2, 2.0), length - 8.0)
		# Tall round-headed windows along the clerestory and the aisles.
		for k in 7:
			var z := -length * 0.5 + 9.0 + k * 7.0
			ArchKit.arch_panel(_flat, Vector3(s * (nave_w * 0.5 + 0.02), y0 + aisle_h + 2.0, z), Vector3(0, 0, 1), Vector3(s, 0, 0), 1.6, 3.2, GLASS)
			ArchKit.arch_panel(_flat, Vector3(s * (nave_w * 0.5 + aisle_w + 0.02), y0 + 2.5, z + 2.0), Vector3(0, 0, 1), Vector3(s, 0, 0), 1.4, 4.0, GLASS)
	# The nave's gable roof.
	_gable(Vector3(0, y0 + wall_h, 0), nave_w + 1.2, 7.0, length + 0.6)
	# The front: gable wall, portal and rose window, a cross on the apex.
	var front := -length * 0.5 - 0.02
	ArchKit.arch_panel(_flat, Vector3(0, y0, front), Vector3(1, 0, 0), Vector3(0, 0, -1), 4.4, 5.0, Color("#3a2f28"))
	ArchKit.voussoirs(_stone, Vector3(0, y0 + 5.0, front), Vector3(1, 0, 0), Vector3(0, 0, -1), 2.2, 0.7, 0.5, STONE, STONE_DARK, 11)
	var rose := Vector3(0, y0 + 13.5, front - 0.02)
	LandmarkKit.tube(_flat, rose, rose + Vector3(0, 0, -0.25), 3.1, 3.1, STONE, 24)
	LandmarkKit.tube(_flat, rose + Vector3(0, 0, -0.25), rose + Vector3(0, 0, -0.3), 2.6, 2.6, GLASS, 24)
	ArchKit.cross(_flat, Vector3(0, y0 + wall_h + 7.0, front + 0.4), 3.0, Vector3(0, 0, -1), STONE)
	# Apse at the back.
	ArchKit.ring_wall(_plaster, Vector3(0, 0, length * 0.5), nave_w * 0.5, y0, y0 + wall_h - 3.0, CREAM, 24, PI * 0.5, PI * 1.5)
	ArchKit.frustum(_roof, Vector3(0, 0, length * 0.5), nave_w * 0.5 + 0.6, y0 + wall_h - 3.0, 0.4, y0 + wall_h + 3.5, ROOF, 24, PI * 0.5, PI * 1.5)
	# The bell tower on the front corner: shaft, belfry, spire, cross.
	var t := Vector3(-(nave_w * 0.5 + aisle_w - 4.5), 0, -length * 0.5 + 4.5)
	var tower_w := 9.0
	var shaft := 44.0
	ArchKit.box(_plaster, Vector3(t.x, y0 + shaft * 0.5, t.z), Vector3(tower_w, shaft, tower_w), CREAM)
	for band: float in [12.0, 24.0, 36.0]:
		ArchKit.box(_stone, Vector3(t.x, y0 + band, t.z), Vector3(tower_w + 0.5, 0.7, tower_w + 0.5), STONE)
	var belfry := y0 + shaft
	ArchKit.box(_stone, Vector3(t.x, belfry + 0.4, t.z), Vector3(tower_w + 0.8, 0.8, tower_w + 0.8), STONE)
	for face in 4:
		var out := Basis(Vector3.UP, face * PI * 0.5) * Vector3(0, 0, -1)
		var right := Vector3.UP.cross(out)
		for s: float in [-1.0, 1.0]:
			var corner := t + out * (tower_w * 0.5 - 0.8) + right * s * (tower_w * 0.5 - 0.8)
			ArchKit.box(_plaster, Vector3(corner.x, belfry + 4.6, corner.z), Vector3(1.6, 8.4, 1.6), CREAM)
		ArchKit.arch_panel(_flat, Vector3(t.x, belfry + 1.2, t.z) + out * (tower_w * 0.5 - 1.0), right, out, 3.6, 4.2, METAL)
	ArchKit.box(_stone, Vector3(t.x, belfry + 9.2, t.z), Vector3(tower_w + 0.8, 0.8, tower_w + 0.8), STONE)
	var spire := belfry + 9.6
	for i in 4:
		var b := Basis(Vector3.UP, i * PI * 0.5)
		var a := t + Vector3.UP * spire + b * Vector3(-tower_w * 0.5, 0, -tower_w * 0.5)
		var c := t + Vector3.UP * spire + b * Vector3(tower_w * 0.5, 0, -tower_w * 0.5)
		var apex := t + Vector3.UP * (spire + 14.0)
		ArchKit.wall_quad(_roof, a, c, apex, apex, ROOF, b * Vector3(0, 0.4, -1))
	top = spire + 14.0
	ArchKit.cross(_flat, t + Vector3.UP * top, 3.4, Vector3(0, 0, -1), STONE)


## A gable roof on walls whose top centre is `c`: width, rise, length along Z.
func _gable(c: Vector3, width: float, rise: float, length: float) -> void:
	var h := width * 0.5
	var z0 := c.z - length * 0.5
	var z1 := c.z + length * 0.5
	for s: float in [-1.0, 1.0]:
		var eave0 := Vector3(c.x + s * h, c.y, z0)
		var eave1 := Vector3(c.x + s * h, c.y, z1)
		var ridge0 := Vector3(c.x, c.y + rise, z0)
		var ridge1 := Vector3(c.x, c.y + rise, z1)
		ArchKit.wall_quad(_roof, eave0, eave1, ridge1, ridge0, ROOF, Vector3(s, 1.2, 0))
	# Gable ends.
	for z: float in [z0 + 0.3, z1 - 0.3]:
		var out := Vector3(0, 0, -1 if z < c.z else 1)
		var a := Vector3(c.x - h + 0.6, c.y, z)
		var b := Vector3(c.x + h - 0.6, c.y, z)
		var apex := Vector3(c.x, c.y + rise - 0.4, z)
		ArchKit.wall_quad(_plaster, a, b, apex, apex, CREAM, out)


## A lean-to roof from the high edge `hi` down to `lo` (centres), along Z.
func _slope_roof(hi: Vector3, lo: Vector3, length: float) -> void:
	var dz := Vector3(0, 0, length * 0.5)
	var out := Vector3(signf(lo.x - hi.x), 1.5, 0)
	ArchKit.wall_quad(_roof, lo - dz, lo + dz, hi + dz, hi - dz, ROOF, out)


# ---------------------------------------------------------------- NEWBORN
const GLYPHS := {
	"N": ["10001", "11001", "11001", "10101", "10011", "10011", "10001"],
	"E": ["11111", "10000", "10000", "11110", "10000", "10000", "11111"],
	"W": ["10001", "10001", "10001", "10101", "10101", "11011", "10001"],
	"B": ["11110", "10001", "10001", "11110", "10001", "10001", "11110"],
	"O": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
	"R": ["11110", "10001", "10001", "11110", "10100", "10010", "10001"],
}


func _newborn() -> void:
	var word := Data.t("sign.newborn")
	var cell := 0.55
	var gap := 0.8
	var letter_w := cell * 5.0
	var total := word.length() * letter_w + (word.length() - 1) * gap
	var floor_y := _low(Vector2(total * 0.5 + 1.5, 2.5))
	var plinth := _ground(0, 0) - floor_y + 0.45
	ArchKit.box(_stone, Vector3(0, floor_y + plinth * 0.5, 0), Vector3(total + 3.0, plinth, 4.0), STONE)
	var y0 := floor_y + plinth
	for i in word.length():
		var glyph: Array = GLYPHS[word[i]]
		var left := -total * 0.5 + i * (letter_w + gap)
		for row in 7:
			var line: String = glyph[row]
			var run_start := -1
			for col in 6:
				var on := col < 5 and line[col] == "1"
				if on and run_start < 0:
					run_start = col
				elif not on and run_start >= 0:
					var x0 := left + run_start * cell
					var x1 := left + col * cell
					var y := y0 + (6 - row) * cell + cell * 0.5
					# Mirrored: read from the front (-Z), left to right runs toward -X.
					ArchKit.box(_flat, Vector3(-(x0 + x1) * 0.5, y, 0), Vector3(x1 - x0, cell, 0.9), NEWBORN_YELLOW, Basis.IDENTITY, false)
					run_start = -1
		letters += 1
	top = y0 + cell * 7.0


# ---------------------------------------------------------------- Grand Hotel
func _grand_hotel() -> void:
	var floor_y := _low(Vector2(24, 34))
	var lift := _ground(0, 0) - floor_y
	var podium := 8.0 + lift
	ArchKit.box(_plaster, Vector3(0, floor_y + podium * 0.5, 0), Vector3(44, podium, 66), STONE)
	ArchKit.box(_flat, Vector3(0, floor_y + podium - 4.0, 0), Vector3(44.2, 4.2, 66.2), GLASS)
	var y0 := floor_y + podium
	var slab := Vector3(17, 44, 58)
	ArchKit.box(_plaster, Vector3(0, y0 + slab.y * 0.5, 0), slab, CREAM)
	# Ribbon windows: a dark band on every storey, all round.
	var storey := 3.4
	for k in 12:
		var y := y0 + 1.9 + k * storey
		ArchKit.box(_flat, Vector3(0, y, 0), Vector3(slab.x + 0.12, 1.5, slab.z + 0.12), GLASS)
	var roof := y0 + slab.y
	ArchKit.box(_plaster, Vector3(0, roof + 1.6, 0), Vector3(12, 3.2, 20), CREAM)
	top = roof + 7.0
	# The red sign on the roof, read from both long sides.
	for s: float in [-1.0, 1.0]:
		var sign := Label3D.new()
		sign.name = "HotelSign"
		sign.text = Data.t("sign.grand_hotel")
		sign.font_size = 200
		sign.pixel_size = 0.018
		sign.outline_size = 0
		sign.modulate = SIGN_RED
		sign.shaded = false
		sign.double_sided = false
		sign.position = Vector3(s * (slab.x * 0.5 - 0.5), roof + 3.6, 0)
		# A Label3D reads from +Z: turn it to face out of its side of the slab.
		sign.rotation.y = s * PI * 0.5
		sign.visibility_range_end = REACH
		add_child(sign)
		ArchKit.box(_flat, Vector3(s * (slab.x * 0.5 - 0.8), roof + 3.6, 0), Vector3(0.3, 3.4, 30.0), METAL)


# ---------------------------------------------------------------- Clock Tower
func _clock_tower() -> void:
	var floor_y := _low(Vector2(3, 3))
	var y0 := floor_y
	var shaft := 17.0 + (_ground(0, 0) - floor_y)
	var w := 4.2
	ArchKit.box(_stone, Vector3(0, y0 + shaft * 0.5, 0), Vector3(w, shaft, w), STONE)
	var clock := y0 + shaft
	ArchKit.box(_stone, Vector3(0, clock + 0.25, 0), Vector3(w + 0.5, 0.5, w + 0.5), STONE_DARK)
	ArchKit.box(_plaster, Vector3(0, clock + 2.8, 0), Vector3(w, 4.6, w), WHITE)
	for face in 4:
		var out := Basis(Vector3.UP, face * PI * 0.5) * Vector3(0, 0, -1)
		var dial := Vector3(0, clock + 2.9, 0) + out * (w * 0.5 + 0.02)
		LandmarkKit.tube(_flat, dial, dial + out * 0.08, 1.15, 1.15, METAL, 24)
		LandmarkKit.tube(_flat, dial + out * 0.08, dial + out * 0.1, 1.0, 1.0, WHITE, 24)
		var basis := Basis(Vector3.UP, face * PI * 0.5)
		ArchKit.box(_flat, dial + out * 0.13 + Vector3.UP * 0.32, Vector3(0.08, 0.64, 0.03), METAL, basis)
		ArchKit.box(_flat, dial + out * 0.13 + basis * Vector3(0.22, 0, 0), Vector3(0.44, 0.07, 0.03), METAL, basis)
	var belfry := clock + 5.1
	ArchKit.box(_stone, Vector3(0, belfry + 0.2, 0), Vector3(w + 0.4, 0.4, w + 0.4), STONE_DARK)
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			ArchKit.box(_plaster, Vector3(x * (w * 0.5 - 0.3), belfry + 1.6, z * (w * 0.5 - 0.3)), Vector3(0.6, 2.4, 0.6), WHITE)
	ArchKit.box(_stone, Vector3(0, belfry + 3.0, 0), Vector3(w + 0.6, 0.35, w + 0.6), STONE_DARK)
	var cap := belfry + 3.2
	for i in 4:
		var b := Basis(Vector3.UP, i * PI * 0.5)
		var a := Vector3.UP * cap + b * Vector3(-w * 0.55, 0, -w * 0.55)
		var c := Vector3.UP * cap + b * Vector3(w * 0.55, 0, -w * 0.55)
		var apex := Vector3.UP * (cap + 3.6)
		ArchKit.wall_quad(_flat, a, c, apex, apex, LEAD, b * Vector3(0, 0.5, -1))
	LandmarkKit.tube(_flat, Vector3.UP * (cap + 3.5), Vector3.UP * (cap + 4.6), 0.08, 0.04, METAL, 6)
	top = cap + 4.6


# ---------------------------------------------------------------- mosques
## A prayer hall `w` square and `h` tall under a dome of radius `r` on an
## octagonal drum, a portico of three small domes in front (-Z), a minaret
## `minaret` tall on the front right. Stone walls, or rendered ones.
func _mosque(w: float, h: float, r: float, minaret: float, stone: bool) -> void:
	var walls := _stone if stone else _plaster
	var wall_col := STONE if stone else WHITE
	var floor_y := _low(Vector2(w * 0.5 + 1.0, w * 0.5 + 4.5))
	var lift := _ground(0, 0) - floor_y
	var y0 := floor_y
	var hall_h := h + lift
	ArchKit.box(walls, Vector3(0, y0 + hall_h * 0.5, 0), Vector3(w, hall_h, w), wall_col)
	var top_y := y0 + hall_h
	# Octagonal drum, then the lead dome and its finial.
	ArchKit.ring_wall(walls, Vector3.ZERO, r + 0.3, top_y, top_y + 1.6, wall_col, 8)
	ArchKit.disc(walls, Vector3.ZERO, r + 0.6, top_y + 1.6, STONE_DARK, 8)
	_dome(_flat, Vector3(0, top_y + 1.6, 0), r, r * 0.8, LEAD, 24)
	LandmarkKit.tube(_flat, Vector3(0, top_y + 1.6 + r * 0.78, 0), Vector3(0, top_y + 1.6 + r * 0.8 + 1.4, 0), 0.12, 0.05, Color("#c9a64a"), 6)
	# Windows: two rows of round-headed ones on each side but the front.
	for face in [1, 2, 3]:
		var out := Basis(Vector3.UP, face * PI * 0.5) * Vector3(0, 0, -1)
		var right := Vector3.UP.cross(out)
		for s: float in [-1.0, 1.0]:
			var foot := out * (w * 0.5) + right * s * w * 0.22 + Vector3.UP * (y0 + lift + 1.4)
			ArchKit.arch_panel(_flat, foot, right, out, 1.1, 1.6, GLASS)
			ArchKit.arch_panel(_flat, foot + Vector3.UP * 3.4, right, out, 0.9, 1.0, GLASS)
	# The portico: four columns, three small domes.
	var pz := -w * 0.5 - 2.6
	var por_h := 4.6
	ArchKit.box(_stone, Vector3(0, y0 + lift * 0.5, pz), Vector3(w + 0.4, lift + 0.4, 5.6), STONE_DARK)
	for k in 4:
		var x := -w * 0.5 + 0.6 + k * (w - 1.2) / 3.0
		LandmarkKit.tube(_flat, Vector3(x, y0 + lift, pz - 2.2), Vector3(x, y0 + lift + por_h, pz - 2.2), 0.28, 0.24, STONE, 10)
	ArchKit.box(walls, Vector3(0, y0 + lift + por_h + 0.4, pz), Vector3(w, 0.8, 5.2), wall_col)
	for k in 3:
		var x := -w * 0.33 + k * w * 0.33
		_dome(_flat, Vector3(x, y0 + lift + por_h + 0.8, pz), 1.8, 1.4, LEAD, 14)
	ArchKit.arch_panel(_flat, Vector3(0, y0 + lift, -w * 0.5 - 0.02), Vector3(1, 0, 0), Vector3(0, 0, -1), 1.6, 2.4, Color("#3a2f28"))
	# The minaret: base, shaft, balcony, lead cone.
	var m := Vector3(w * 0.5 + 1.4, 0, -w * 0.5 + 1.4)
	ArchKit.box(_stone, Vector3(m.x, y0 + (lift + 2.0) * 0.5, m.z), Vector3(2.8, lift + 2.0, 2.8), STONE)
	var shaft0 := y0 + lift + 2.0
	var balcony := shaft0 + minaret * 0.72
	ArchKit.ring_wall(_stone, m, 1.05, shaft0, balcony, STONE, 12)
	ArchKit.disc(_stone, m, 1.7, balcony, STONE_DARK, 12)
	ArchKit.ring_wall(_stone, m, 1.7, balcony - 0.6, balcony, STONE_DARK, 12)
	ArchKit.ring_wall(_stone, m, 0.85, balcony, shaft0 + minaret * 0.9, STONE, 12)
	ArchKit.frustum(_flat, m, 1.0, shaft0 + minaret * 0.9, 0.05, shaft0 + minaret * 1.12, LEAD, 12)
	LandmarkKit.tube(_flat, m + Vector3.UP * (shaft0 + minaret * 1.12), m + Vector3.UP * (shaft0 + minaret * 1.12 + 1.2), 0.08, 0.03, Color("#c9a64a"), 6)
	top = shaft0 + minaret * 1.12 + 1.2
