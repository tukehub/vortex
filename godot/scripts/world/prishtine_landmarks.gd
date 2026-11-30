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
##   "newborn"  NEWBORN (2008): seven free-standing block letters on a dark
##       blue platform, yellow and covered in signatures.
##   "sitting_man"  Burri i Ulur: the bronze of a man sitting cross-legged,
##       his cheek in his hand, after the 1990 protests.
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
		"sitting_man":
			_sitting_man()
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
## NEWBORN as it stands: seven free-standing letters in a heavy sans-serif,
## 3.2 m tall and 0.9 m deep, side by side on a dark blue platform with
## small floodlights, painted yellow and covered in signatures
## (assets/textures/newborn_signatures.png, tools/build_newborn_signatures.py).
const LETTER_H := 3.2
const LETTER_DEPTH := 0.9
const STROKE := 0.72
const LETTER_GAP := 0.28
const LETTER_WIDTHS := {"N": 2.35, "E": 1.85, "W": 3.05, "B": 2.15, "O": 2.5, "R": 2.25}
const PLATFORM := Color("#26324a")
## Metres of letter one repeat of the signature texture covers.
const SIGNATURE_METRES := 1.6
var _letters: SurfaceTool


func _newborn() -> void:
	_letters = ArchKit.begin()
	_letters.set_uv(Vector2.ZERO)
	var word := Data.t("sign.newborn")
	var total := (word.length() - 1) * LETTER_GAP
	for ch in word:
		total += float(LETTER_WIDTHS.get(ch, 2.2))
	var floor_y := _low(Vector2(total * 0.5 + 1.5, 2.0))
	var plinth := _ground(0, 0) - floor_y + 0.12
	ArchKit.box(_flat, Vector3(0, floor_y + plinth * 0.5, 0), Vector3(total + 2.4, plinth, 3.2), PLATFORM, Basis.IDENTITY, false)
	var y0 := floor_y + plinth
	# Floodlights along the front edge of the platform.
	for k in 8:
		var x := -total * 0.5 + total * (k + 0.5) / 8.0
		ArchKit.box(_flat, Vector3(x, y0 + 0.08, -1.35), Vector3(0.22, 0.16, 0.18), METAL)
	var left := 0.0
	for ch in word:
		var w := float(LETTER_WIDTHS.get(ch, 2.2))
		_glyph(ch, w, left, total, y0)
		left += w + LETTER_GAP
		letters += 1
	var paint := StandardMaterial3D.new()
	paint.albedo_texture = load("res://assets/textures/newborn_signatures.png")
	# Brighter than the texture's average, which the ink pulls down at a distance.
	paint.albedo_color = Color(1.18, 1.12, 1.0)
	paint.roughness = 0.6
	paint.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	add_child(ArchKit.node(_letters, paint, "newborn_Letters", REACH))
	top = y0 + LETTER_H


## Letter `ch`, `w` wide, its left edge `left` metres along the word of
## length `total`, standing on y0. Built from convex strokes and rings,
## each extruded LETTER_DEPTH; overlaps hide inside the solid letter.
func _glyph(ch: String, w: float, left: float, total: float, y0: float) -> void:
	var h := LETTER_H
	var t := STROKE
	# Word space (x along the word from its left end, y up) to the node's
	# frame. Read from the front (-Z): left to right runs toward -X.
	var at := func(p: Vector2) -> Vector2: return Vector2(total * 0.5 - (left + p.x), y0 + p.y)
	var rect := func(x0: float, x1: float, ya: float, yb: float) -> void:
		_prism([at.call(Vector2(x0, ya)), at.call(Vector2(x1, ya)), at.call(Vector2(x1, yb)), at.call(Vector2(x0, yb))])
	var slant := func(top_x: float, top_y: float, bottom_x: float, width: float) -> void:
		_prism([at.call(Vector2(bottom_x - width * 0.5, 0.0)), at.call(Vector2(bottom_x + width * 0.5, 0.0)),
			at.call(Vector2(top_x + width * 0.5, top_y)), at.call(Vector2(top_x - width * 0.5, top_y))])
	match ch:
		"N":
			rect.call(0.0, t, 0.0, h)
			rect.call(w - t, w, 0.0, h)
			_prism([at.call(Vector2(0.0, h)), at.call(Vector2(t * 1.15, h)), at.call(Vector2(w, 0.0)), at.call(Vector2(w - t * 1.15, 0.0))])
		"E":
			rect.call(0.0, t, 0.0, h)
			rect.call(0.0, w, h - t * 0.92, h)
			rect.call(0.0, w * 0.86, h * 0.5 - t * 0.42, h * 0.5 + t * 0.42)
			rect.call(0.0, w, 0.0, t * 0.92)
		"W":
			slant.call(t * 0.5, h, w * 0.27, t * 1.05)
			slant.call(w * 0.5, h * 0.82, w * 0.27, t * 0.95)
			slant.call(w * 0.5, h * 0.82, w * 0.73, t * 0.95)
			slant.call(w - t * 0.5, h, w * 0.73, t * 1.05)
		"B":
			rect.call(0.0, t, 0.0, h)
			_bowl(at, w - h * 0.265, h * 0.265, h * 0.265, h * 0.265, t)
			_bowl(at, w - 0.12 - h * 0.235, h * 0.765, h * 0.235, h * 0.235, t * 0.95)
		"O":
			_ring(at, Vector2(w * 0.5, h * 0.5), Vector2(w * 0.5, h * 0.5), Vector2(t * 1.05, t * 0.9), 0.0, TAU, 28)
		"R":
			rect.call(0.0, t, 0.0, h)
			_bowl(at, w - h * 0.27, h * 0.73, h * 0.27, h * 0.27, t)
			_prism([at.call(Vector2(w * 0.32, h * 0.47)), at.call(Vector2(w * 0.32 + t * 1.2, h * 0.47)),
				at.call(Vector2(w, 0.0)), at.call(Vector2(w - t * 1.2, 0.0))])


## A B or R bowl: bars from the stem to the centre x `cx`, then a half ring
## round (cx, cy) of radii (rx, ry), stroke `t`.
func _bowl(at: Callable, cx: float, cy: float, rx: float, ry: float, t: float) -> void:
	for y: float in [cy + ry - t * 0.9, cy - ry]:
		_prism([at.call(Vector2(0.0, y)), at.call(Vector2(cx, y)), at.call(Vector2(cx, y + t * 0.9)), at.call(Vector2(0.0, y + t * 0.9))])
	_ring(at, Vector2(cx, cy), Vector2(rx, ry), Vector2(t, t * 0.9), -PI * 0.5, PI * 0.5, 14)


## An elliptical ring (or arc a0..a1) round `c`, outer radii `r`, stroke
## `t` (horizontal, vertical), as convex segments.
func _ring(at: Callable, c: Vector2, r: Vector2, t: Vector2, a0: float, a1: float, segments: int) -> void:
	for k in segments:
		var s0 := a0 + (a1 - a0) * k / segments
		var s1 := a0 + (a1 - a0) * (k + 1) / segments
		var o0 := c + Vector2(cos(s0) * r.x, sin(s0) * r.y)
		var o1 := c + Vector2(cos(s1) * r.x, sin(s1) * r.y)
		var i0 := c + Vector2(cos(s0) * (r.x - t.x), sin(s0) * (r.y - t.y))
		var i1 := c + Vector2(cos(s1) * (r.x - t.x), sin(s1) * (r.y - t.y))
		_prism([at.call(i0), at.call(o0), at.call(o1), at.call(i1)])


## A convex outline in the node's XY plane (any winding), extruded from
## z = -LETTER_DEPTH / 2 (the front) to +LETTER_DEPTH / 2. UVs in metres /
## SIGNATURE_METRES: the front and back by position, the sides along them.
func _prism(outline: Array) -> void:
	var pts: Array[Vector2] = []
	for p: Vector2 in outline:
		pts.append(p)
	var area := 0.0
	for i in pts.size():
		area += pts[i].cross(pts[(i + 1) % pts.size()])
	if area < 0.0:
		pts.reverse()
	var zf := -LETTER_DEPTH * 0.5
	var zb := LETTER_DEPTH * 0.5
	var uv := func(p: Vector2) -> Vector2: return Vector2(p.x, -p.y) / SIGNATURE_METRES
	for i in range(1, pts.size() - 1):
		# Godot draws clockwise faces as seen from their normal side: the
		# outline is counter-clockwise from +Z, so clockwise from the front (-Z).
		for j in [0, i, i + 1]:
			_letters.set_normal(Vector3.FORWARD)
			_letters.set_uv(uv.call(pts[j]))
			_letters.add_vertex(Vector3(pts[j].x, pts[j].y, zf))
		for j in [0, i + 1, i]:
			_letters.set_normal(Vector3.BACK)
			_letters.set_uv(uv.call(pts[j]) + Vector2(0.37, 0.21))
			_letters.add_vertex(Vector3(pts[j].x, pts[j].y, zb))
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		var edge := b - a
		var n := Vector3(edge.y, -edge.x, 0.0).normalized()
		var run := edge.length() / SIGNATURE_METRES
		var base := (a.x + a.y) / SIGNATURE_METRES
		var quad := [[Vector3(a.x, a.y, zf), Vector2(base, 0.0)], [Vector3(b.x, b.y, zf), Vector2(base + run, 0.0)],
			[Vector3(b.x, b.y, zb), Vector2(base + run, LETTER_DEPTH / SIGNATURE_METRES)], [Vector3(a.x, a.y, zb), Vector2(base, LETTER_DEPTH / SIGNATURE_METRES)]]
		for j: int in [0, 2, 1, 0, 3, 2]:
			_letters.set_normal(n)
			_letters.set_uv(quad[j][1])
			_letters.add_vertex(quad[j][0])


# ---------------------------------------------------------------- Burri i Ulur
## "Burri i Ulur" (The Sitting Man): a life-size bronze on the boulevard's
## paving after Hazir Reka's photograph of Faik Rexhepi, who sat down
## cross-legged in front of the police in the 1990 protests. Built from
## smooth bronze volumes: crossed legs, the jacket over a bowed back, one
## elbow on a knee with the cheek in the hand, the other hand on the ground.
const BRONZE := Color("#6f5428")
## Worn bright where hands touch it: knees, feet, head.
const BRONZE_POLISHED := Color("#c39a4f")
var _bronze: SurfaceTool


## A smooth ellipsoid turned by `basis`, radii along its local axes.
func _ellipsoid(c: Vector3, radii: Vector3, basis: Basis, col: Color, rings := 9, sides := 14) -> void:
	_bronze.set_color(col)
	for i in rings:
		for k in sides:
			var quad := []
			for corner in [[i, k], [i, k + 1], [i + 1, k + 1], [i + 1, k]]:
				var th: float = PI * corner[0] / rings
				var ph: float = TAU * corner[1] / sides
				quad.append(Vector3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph)))
			for j in [0, 2, 1, 0, 3, 2]:
				var u: Vector3 = quad[j]
				_bronze.set_normal((basis * (u / radii)).normalized())
				_bronze.add_vertex(c + basis * (u * radii))


## A limb from a to b: an ellipsoid along the segment, `r` thick (and
## `flat` of that across, for a flattened forearm or a jacket sleeve).
func _limb(a: Vector3, b: Vector3, r: float, col := BRONZE, flat := 1.0) -> void:
	var axis := b - a
	var y := axis.normalized()
	var x := y.cross(Vector3.UP if absf(y.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT).normalized()
	var z := x.cross(y)
	_ellipsoid((a + b) * 0.5, Vector3(r, axis.length() * 0.5 + r * 0.55, r * flat), Basis(x, y, z), col)


func _sitting_man() -> void:
	_bronze = ArchKit.begin()
	_bronze.set_uv(Vector2.ZERO)
	var y := _ground(0, 0) + 0.02
	var up := Vector3.UP
	var p := func(x: float, h: float, z: float) -> Vector3: return Vector3(x, y + h, z)
	# He faces -Z. Hips and the crossed legs: right shin over the left.
	_ellipsoid(p.call(0, 0.14, 0.05), Vector3(0.21, 0.12, 0.17), Basis.IDENTITY, BRONZE)
	_limb(p.call(-0.12, 0.13, 0.02), p.call(-0.3, 0.16, -0.3), 0.085)            # left thigh
	_limb(p.call(-0.3, 0.16, -0.32), p.call(0.12, 0.08, -0.4), 0.065)            # left shin
	_limb(p.call(0.12, 0.13, 0.02), p.call(0.31, 0.2, -0.29), 0.085)             # right thigh
	_limb(p.call(0.31, 0.21, -0.31), p.call(-0.12, 0.15, -0.44), 0.065)          # right shin
	_ellipsoid(p.call(0.33, 0.21, -0.31), Vector3(0.07, 0.07, 0.07), Basis.IDENTITY, BRONZE_POLISHED)   # knees
	_ellipsoid(p.call(-0.31, 0.16, -0.32), Vector3(0.07, 0.07, 0.07), Basis.IDENTITY, BRONZE_POLISHED)
	_limb(p.call(0.14, 0.05, -0.42), p.call(0.24, 0.05, -0.47), 0.045, BRONZE_POLISHED)   # feet
	_limb(p.call(-0.15, 0.12, -0.46), p.call(-0.26, 0.1, -0.5), 0.045, BRONZE_POLISHED)
	# The back bowed forward under the jacket, the collar, the shoulders.
	var lean := Basis(Vector3.RIGHT, -0.5)
	_ellipsoid(p.call(0, 0.4, -0.04), Vector3(0.19, 0.24, 0.11), lean, BRONZE)
	_ellipsoid(p.call(0, 0.27, 0.03), Vector3(0.2, 0.12, 0.13), lean, BRONZE)               # jacket hem
	_ellipsoid(p.call(0, 0.56, -0.14), Vector3(0.21, 0.075, 0.11), lean, BRONZE)            # shoulders
	_limb(p.call(0, 0.59, -0.17), p.call(0.02, 0.63, -0.21), 0.05)                          # neck
	# The head bowed into the right hand, polished by visitors.
	_ellipsoid(p.call(0.05, 0.71, -0.27), Vector3(0.095, 0.12, 0.11), Basis(Vector3.BACK, -0.25) * Basis(Vector3.RIGHT, 0.35), BRONZE_POLISHED)
	_ellipsoid(p.call(0.04, 0.69, -0.37), Vector3(0.022, 0.035, 0.03), Basis.IDENTITY, BRONZE_POLISHED)   # nose
	# Right arm: elbow on the right knee, hand up to the cheek.
	_limb(p.call(0.2, 0.55, -0.14), p.call(0.26, 0.3, -0.3), 0.065)
	_limb(p.call(0.26, 0.3, -0.3), p.call(0.14, 0.62, -0.3), 0.055, BRONZE, 0.8)
	_ellipsoid(p.call(0.13, 0.66, -0.3), Vector3(0.05, 0.075, 0.035), Basis(Vector3.BACK, 0.35), BRONZE_POLISHED)
	# Left arm: down past the knee, the hand flat on the paving.
	_limb(p.call(-0.2, 0.55, -0.14), p.call(-0.3, 0.33, -0.2), 0.065)
	_limb(p.call(-0.3, 0.33, -0.18), p.call(-0.36, 0.05, -0.28), 0.05, BRONZE, 0.8)
	_ellipsoid(p.call(-0.37, 0.025, -0.33), Vector3(0.05, 0.02, 0.07), Basis.IDENTITY, BRONZE_POLISHED)
	var bronze := StandardMaterial3D.new()
	bronze.vertex_color_use_as_albedo = true
	bronze.vertex_color_is_srgb = true
	bronze.metallic = 0.85
	bronze.roughness = 0.4
	add_child(ArchKit.node(_bronze, bronze, "sitting_man_Bronze", 900.0))
	# The boulevard's paving under him.
	ArchKit.box(_stone, Vector3(0, y - 0.06, -0.15), Vector3(3.2, 0.12, 3.2), STONE, Basis.IDENTITY, false)
	top = y + 0.85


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
