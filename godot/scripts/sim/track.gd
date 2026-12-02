class_name RaceTrack
extends RefCounted
## Centreline of a city loop: uniform arc-length samples with frames, curvature
## and elevation. Port of src/02_track.js minus the procedural terrain (the
## pipeline already baked elevation into track.json).

var id := ""
var name := ""
var half_w := 10.0
var sea_level := 0.0
var style := "asphalt"

var M := 0            # sample count
var L := 0.0          # true 3D length (m)
var ds := 2.0         # arc-length spacing (3D)
var ds_h := 2.0       # horizontal spacing used for curvature
var X := PackedFloat32Array()
var Y := PackedFloat32Array()
var Z := PackedFloat32Array()
var NX := PackedFloat32Array()   # driver's right normal (x)
var NZ := PackedFloat32Array()   # driver's right normal (z)
var HD := PackedFloat32Array()   # heading (rad), atan2(-tx, tz) like the original
var K := PackedFloat32Array()    # curvature (1/m), smoothed
var TX := PackedFloat32Array()
var TY := PackedFloat32Array()
var TZ := PackedFloat32Array()
var bbox := Rect2()
var centre := Vector2.ZERO

var _i0 := 0
var _i1 := 0
var _t := 0.0

const CELL := 30.0
var _grid := {}

## One road both ways (track.json "one_way", Vlorë's out-and-back): where the
## other pass of the lap runs alongside, the opposite way, about a carriageway
## away, the two carriageways are one road with nothing between them.
## JOIN[i]: signed metres from the centreline to the middle of that road
## (negative: on the driver's left), 0 where no pass runs alongside.
## PAIR[i]: the alongside pass's sample, or -1.
var JOIN := PackedFloat32Array()
var PAIR := PackedInt32Array()
## Drivable reach either side of the centreline (metres, both positive):
## half_w, or out to the far edge of the other carriageway where joined. It
## closes over JOIN_TAPER before the road splits again (an island ahead).
var EDGE_L := PackedFloat32Array()
var EDGE_R := PackedFloat32Array()
## Roundabout islands (track.json "islands": [x, z, radius]): the road runs
## right up to each island's kerb, round a circle. ISLE[i] is the side (-1
## left, 1 right) of sample i that faces an island within ISLAND_ZONE of its
## kerb, 0 elsewhere; that side has no kerb or barrier, and its edge reaches
## the island (or half way to another pass, in the gores between them).
var islands: Array[Vector3] = []
var ISLE := PackedFloat32Array()
const ISLAND_ZONE := 75.0
## Lungomare's median (track.json "median"): 0..1 per sample on both passes,
## easing in and out over its first and last metres.
var MEDIAN := PackedFloat32Array()
## A sprint (track.json "sprint": {"start": [x, z], "finish": [x, z]}):
## Vlorë's out-and-back starts on one carriageway and finishes beside the
## start line on the other, without turning round. The loop still closes
## through the turn past the line (the sim's road is a loop), but no car
## races it: finish_s is where the race ends, and HIDE marks the turn's
## samples, from SPRINT_RUNOUT past the finish to SPRINT_GRID behind the
## start, which are not drawn.
var sprint := false
var finish_s := 0.0
var HIDE := PackedByteArray()
const SPRINT_RUNOUT := 42.0
const SPRINT_GRID := 42.0
## Splits (track.json "splits": [[x, z, radius], ...]): where the two passes
## of an out-and-back part (Vlorë: the shore road to the tunnel, and
## Dhimitër Konomi coming down), they are two roads with an island between,
## not one, within radius of the point.
var splits: Array[Vector3] = []
## Centre to centre: two carriageways (Vlorë's are 11 m wide, their centres
## 13 m apart) and at most a 4 m strip between them.
const JOIN_MAX_APART := 15.0
const JOIN_TAPER := 80.0
## The median: rounded, 10 cm at its crown, 2 m across. Tyres feel the
## slopes; the crown is flat for 0.9 m.
const MEDIAN_H := 0.10
const MEDIAN_HALF := 1.0
const MEDIAN_TOP := 0.45
const MEDIAN_EASE := 6.0
## Both ways round a roundabout (Vlorë's Sheshi Pavarsia): where the two
## passes of an out-and-back part round an island and meet again, a car on
## the other pass's carriageway at the nose may carry on round the island on
## that side, against its traffic, and rejoins its own pass beyond. One
## crossing per pass and island:
##   in, out     the last joined sample before the island and the first after
##   j_in, j_out the other pass's samples alongside them
##   first       the first sample the virtual frame covers (CROSS_PAD before in)
##   base, count where its samples start in the V* arrays, and how many
## A car keeps its own s and d (CarState.via: the crossing, 1-based); round
## the island its world frame is the other pass's carriageway run backwards,
## one virtual sample per own sample (geo() maps an s into it), placed so
## that the frames agree where the passes are joined and d never jumps.
var crossings: Array[Dictionary] = []
var VX := PackedFloat32Array()
var VY := PackedFloat32Array()
var VZ := PackedFloat32Array()
var VNX := PackedFloat32Array()
var VNZ := PackedFloat32Array()
var VTX := PackedFloat32Array()
var VTY := PackedFloat32Array()
var VTZ := PackedFloat32Array()
var VHD := PackedFloat32Array()
var VK := PackedFloat32Array()
var VEL := PackedFloat32Array()
var VER := PackedFloat32Array()
## Virtual arc positions: VIRT + crossing * VIRT_SPAN + metres past `first`.
const VIRT := 1.0e6
const VIRT_SPAN := 1.0e5
const CROSS_PAD := 4
const CROSS_BLEND := 10
## Samples of a pass that go round an island: within this of its kerb.
const CROSS_RING := 16.0
var _virt := false


static func load_city(city_id: String, reverse := false) -> RaceTrack:
	var path := "res://assets/cities/%s/track.json" % city_id
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("track.json missing for %s" % city_id)
		return null
	var data = JSON.parse_string(f.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		push_error("track.json invalid for %s" % city_id)
		return null
	var t := RaceTrack.new()
	t.build(data, reverse)
	return t


func build(data: Dictionary, reverse := false) -> void:
	_building = true
	id = str(data.get("id", ""))
	name = str(data.get("name", id))
	half_w = float(data.get("hw", 10.0))
	sea_level = float(data.get("sea_level", 0.0))
	style = str(data.get("style", "asphalt"))
	var raw: Array = data["pts"]
	var pts: Array[Vector3] = []
	for p in raw:
		pts.append(Vector3(float(p[0]), float(p[1]), float(p[2])))
	if reverse and data.has("sprint") and pts.size() > 2:
		# Reversed, the sprint starts where it used to finish.
		var f: Array = data.sprint.finish
		var k := 0
		var best := INF
		for i in pts.size():
			var d := Vector2(pts[i].x - float(f[0]), pts[i].z - float(f[1])).length_squared()
			if d < best:
				best = d
				k = i
		var turned: Array[Vector3] = []
		for i in pts.size():
			turned.append(pts[(k + i) % pts.size()])
		pts = turned
	if reverse and pts.size() > 2:
		# Keep the start/finish anchored while travelling around the loop in
		# the opposite order; recomputing frames also reverses steering normals.
		var start: Vector3 = pts.pop_front()
		pts.reverse()
		pts.push_front(start)
	_resample(pts)
	_frames()
	_grid_build()
	splits.clear()
	for row: Array in data.get("splits", []):
		splits.append(Vector3(float(row[0]), float(row[1]), float(row[2])))
	_join_build(data, reverse)
	_island_build(data)
	_crossing_build()
	_sprint_build(data, reverse)
	# The frames and crossings are final now; nothing located while they
	# were being built may stand.
	_building = false
	_loc_s = NAN
	# Built with the track, not on the first look-ahead mid-race.
	_kmax_build()


func _sprint_build(data: Dictionary, reverse: bool) -> void:
	HIDE.resize(M)
	HIDE.fill(0)
	sprint = data.has("sprint")
	finish_s = L
	if not sprint:
		return
	var f: Array = data.sprint.start if reverse else data.sprint.finish
	finish_s = locate_xz(float(f[0]), float(f[1])).x
	for i in M:
		var at := i * ds
		if at > finish_s + SPRINT_RUNOUT and at < L - SPRINT_GRID:
			HIDE[i] = 1


## True on the turn past a sprint's finish (never raced, not drawn).
func hidden(s: float) -> bool:
	if HIDE.size() != M or s >= VIRT * 0.5:
		return false
	return HIDE[posmod(roundi(mod_s(s) / ds), M)] == 1


# Closed Catmull-Rom through the control points, resampled to ~2 m arc length.
func _resample(pts: Array[Vector3]) -> void:
	var n := pts.size()
	var dense: Array[Vector3] = []
	var sub := 8
	for i in n:
		var p0 := pts[(i - 1 + n) % n]
		var p1 := pts[i]
		var p2 := pts[(i + 1) % n]
		var p3 := pts[(i + 2) % n]
		for k in sub:
			var u := float(k) / sub
			dense.append(_catmull(p0, p1, p2, p3, u))
	# cumulative horizontal length
	var cum := PackedFloat32Array()
	cum.resize(dense.size() + 1)
	cum[0] = 0.0
	for i in dense.size():
		var a := dense[i]
		var b := dense[(i + 1) % dense.size()]
		cum[i + 1] = cum[i] + Vector2(b.x - a.x, b.z - a.z).length()
	var L0 := cum[dense.size()]
	M = int(round(L0 / 2.0))
	ds_h = L0 / M
	X.resize(M); Y.resize(M); Z.resize(M)
	var j := 0
	for i in M:
		var target := i * ds_h
		while j + 1 < cum.size() - 1 and cum[j + 1] <= target:
			j += 1
		var seg := cum[j + 1] - cum[j]
		var u := 0.0 if seg <= 1e-6 else (target - cum[j]) / seg
		var a := dense[j]
		var b := dense[(j + 1) % dense.size()]
		var p := a.lerp(b, u)
		X[i] = p.x; Y[i] = p.y; Z[i] = p.z


static func _catmull(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


func _frames() -> void:
	NX.resize(M); NZ.resize(M); HD.resize(M); K.resize(M)
	TX.resize(M); TY.resize(M); TZ.resize(M)
	var minx := INF; var maxx := -INF; var minz := INF; var maxz := -INF
	for i in M:
		var a := (i - 1 + M) % M
		var b := (i + 1) % M
		var tx := X[b] - X[a]
		var tz := Z[b] - Z[a]
		var l := sqrt(tx * tx + tz * tz)
		if l < 1e-9:
			l = 1.0
		tx /= l; tz /= l
		NX[i] = -tz; NZ[i] = tx
		HD[i] = atan2(-tx, tz)
		minx = minf(minx, X[i]); maxx = maxf(maxx, X[i]); minz = minf(minz, Z[i]); maxz = maxf(maxz, Z[i])
	bbox = Rect2(minx, minz, maxx - minx, maxz - minz)
	centre = Vector2((minx + maxx) * 0.5, (minz + maxz) * 0.5)
	var k0 := PackedFloat32Array()
	k0.resize(M)
	for i in M:
		var a := (i - 1 + M) % M
		var b := (i + 1) % M
		k0[i] = wrap_ang(HD[b] - HD[a]) / (2.0 * ds_h)
	for i in M:
		var s := 0.0
		for k in range(-3, 4):
			s += k0[(i + k + M) % M]
		K[i] = s / 7.0
	# 3D tangents and true length
	var len := 0.0
	for i in M:
		var b := (i + 1) % M
		var a := (i - 1 + M) % M
		len += Vector3(X[b] - X[i], Y[b] - Y[i], Z[b] - Z[i]).length()
		var t := Vector3(X[b] - X[a], Y[b] - Y[a], Z[b] - Z[a])
		var l := t.length()
		if l < 1e-9:
			l = 1.0
		TX[i] = t.x / l; TY[i] = t.y / l; TZ[i] = t.z / l
	L = len
	ds = L / M


func _grid_build() -> void:
	_grid.clear()
	for i in M:
		var key := _gkey(int(floor(X[i] / CELL)), int(floor(Z[i] / CELL)))
		if not _grid.has(key):
			_grid[key] = PackedInt32Array()
		var arr: PackedInt32Array = _grid[key]
		arr.append(i)
		_grid[key] = arr


static func _gkey(ix: int, iz: int) -> int:
	return (ix + 32768) * 65536 + (iz + 32768)


static func wrap_ang(a: float) -> float:
	return fposmod(a + PI, TAU) - PI


func mod_s(p: float) -> float:
	return fposmod(p, L)


func wrap_s(d: float) -> float:
	d = fmod(d, L)
	if d > L * 0.5:
		d -= L
	elif d < -L * 0.5:
		d += L
	return d


## The arc position the last locate() resolved, and the frame it was in:
## pos(), tangent(), curv() ... at the same s (as the simulation asks several
## times a tick) reuse it instead of resolving it again. The result is the
## same bits either way.
var _loc_s := NAN
var _loc_l := NAN
var _loc_ds := NAN
var _loc_m := -1
var _loc_crossings := -1
## While build() runs the frames and crossings change under fixed sizes:
## no reuse then.
var _building := false


func locate(s: float) -> void:
	if s == _loc_s and not _building and L == _loc_l and ds == _loc_ds and M == _loc_m and crossings.size() == _loc_crossings:
		return
	_loc_s = s
	_loc_l = L
	_loc_ds = ds
	_loc_m = M
	_loc_crossings = crossings.size()
	_virt = false
	if s >= VIRT * 0.5:
		var k := floori((s - VIRT + VIRT_SPAN * 0.5) / VIRT_SPAN)
		if k >= 0 and k < crossings.size():
			var cr: Dictionary = crossings[k]
			var rel := s - VIRT - k * VIRT_SPAN
			var f := rel / ds
			if f >= 0.0 and f < float(cr.count) - 1.0:
				var fi := int(floor(f))
				_virt = true
				_i0 = int(cr.base) + fi
				_i1 = _i0 + 1
				_t = f - fi
				return
			# Looking past the island: back on the lap.
			s = float(cr.first) * ds + rel
	s = fposmod(s, L)
	var f := s / ds
	var fi := int(floor(f))
	_i0 = fi % M
	_i1 = (_i0 + 1) % M
	_t = f - fi


## Everything the simulation reads about one arc position, filled in one
## locate() by sample(): the same values pos(), tangent(), normal(), curv()
## and the edges return, bit for bit. Reuse one per caller.
class Sample:
	var point := Vector3.ZERO     # pos(s, d)
	var tangent := Vector3.ZERO   # tangent(s): unit, 3D
	var normal := Vector3.ZERO    # normal(s): the driver's right, flat
	var curv := 0.0
	var edge_l := 0.0
	var edge_r := 0.0


func sample(out: Sample, s: float, d: float) -> Sample:
	locate(s)
	var i0 := _i0
	var i1 := _i1
	var t := _t
	if _virt:
		var vnx := lerpf(VNX[i0], VNX[i1], t)
		var vnz := lerpf(VNZ[i0], VNZ[i1], t)
		out.point = Vector3(lerpf(VX[i0], VX[i1], t) + vnx * d, lerpf(VY[i0], VY[i1], t), lerpf(VZ[i0], VZ[i1], t) + vnz * d)
		out.tangent = Vector3(lerpf(VTX[i0], VTX[i1], t), lerpf(VTY[i0], VTY[i1], t), lerpf(VTZ[i0], VTZ[i1], t)).normalized()
		out.normal = Vector3(vnx, 0.0, vnz)
		out.curv = lerpf(VK[i0], VK[i1], t)
		out.edge_l = lerpf(VEL[i0], VEL[i1], t) if EDGE_L.size() == M else half_w
		out.edge_r = lerpf(VER[i0], VER[i1], t) if EDGE_R.size() == M else half_w
		return out
	var nx := lerpf(NX[i0], NX[i1], t)
	var nz := lerpf(NZ[i0], NZ[i1], t)
	out.point = Vector3(lerpf(X[i0], X[i1], t) + nx * d, lerpf(Y[i0], Y[i1], t), lerpf(Z[i0], Z[i1], t) + nz * d)
	out.tangent = Vector3(lerpf(TX[i0], TX[i1], t), lerpf(TY[i0], TY[i1], t), lerpf(TZ[i0], TZ[i1], t)).normalized()
	out.normal = Vector3(nx, 0.0, nz)
	out.curv = lerpf(K[i0], K[i1], t)
	out.edge_l = lerpf(EDGE_L[i0], EDGE_L[i1], t) if EDGE_L.size() == M else half_w
	out.edge_r = lerpf(EDGE_R[i0], EDGE_R[i1], t) if EDGE_R.size() == M else half_w
	return out


func pos(s: float, d: float) -> Vector3:
	locate(s)
	if _virt:
		var vnx := lerpf(VNX[_i0], VNX[_i1], _t)
		var vnz := lerpf(VNZ[_i0], VNZ[_i1], _t)
		return Vector3(lerpf(VX[_i0], VX[_i1], _t) + vnx * d, lerpf(VY[_i0], VY[_i1], _t), lerpf(VZ[_i0], VZ[_i1], _t) + vnz * d)
	var nx := lerpf(NX[_i0], NX[_i1], _t)
	var nz := lerpf(NZ[_i0], NZ[_i1], _t)
	return Vector3(lerpf(X[_i0], X[_i1], _t) + nx * d, lerpf(Y[_i0], Y[_i1], _t), lerpf(Z[_i0], Z[_i1], _t) + nz * d)


func tangent(s: float) -> Vector3:
	locate(s)
	if _virt:
		return Vector3(lerpf(VTX[_i0], VTX[_i1], _t), lerpf(VTY[_i0], VTY[_i1], _t), lerpf(VTZ[_i0], VTZ[_i1], _t)).normalized()
	return Vector3(lerpf(TX[_i0], TX[_i1], _t), lerpf(TY[_i0], TY[_i1], _t), lerpf(TZ[_i0], TZ[_i1], _t)).normalized()


func normal(s: float) -> Vector3:
	locate(s)
	if _virt:
		return Vector3(lerpf(VNX[_i0], VNX[_i1], _t), 0.0, lerpf(VNZ[_i0], VNZ[_i1], _t))
	return Vector3(lerpf(NX[_i0], NX[_i1], _t), 0.0, lerpf(NZ[_i0], NZ[_i1], _t))


func curv(s: float) -> float:
	locate(s)
	if _virt:
		return lerpf(VK[_i0], VK[_i1], _t)
	return lerpf(K[_i0], K[_i1], _t)


func heading(s: float) -> float:
	locate(s)
	if _virt:
		return VHD[_i0] + wrap_ang(VHD[_i1] - VHD[_i0]) * _t
	return HD[_i0] + wrap_ang(HD[_i1] - HD[_i0]) * _t


func height(s: float) -> float:
	locate(s)
	if _virt:
		return lerpf(VY[_i0], VY[_i1], _t)
	return lerpf(Y[_i0], Y[_i1], _t)


## Range maxima of |K| over the lap samples (a sparse table, built with the
## track, or when first asked for on a track built by hand): curv_bound() answers "how sharp can any bend be in
## the next `reach` metres" without walking them. The AI's look-ahead scans
## use it to skip, or stop early, where no bend could lower their answer.
var _kmax := PackedFloat32Array()
var _kmax_levels := 0
var _kmax_m := -1


func _kmax_build() -> void:
	_kmax_m = M
	_kmax_levels = 1
	while (1 << _kmax_levels) <= M:
		_kmax_levels += 1
	_kmax.resize(_kmax_levels * M)
	for i in M:
		_kmax[i] = absf(K[i])
	for level in range(1, _kmax_levels):
		var half := 1 << (level - 1)
		var row := level * M
		var prev := (level - 1) * M
		for i in M - (1 << level) + 1:
			_kmax[row + i] = maxf(_kmax[prev + i], _kmax[prev + i + half])


func _kmax_range(a: int, b: int) -> float:
	var n := b - a + 1
	var level := 0
	while (2 << level) <= n:
		level += 1
	return maxf(_kmax[level * M + a], _kmax[level * M + b - (1 << level) + 1])


## An upper bound (never below) of |curv(s + x)| for every x in [0, reach],
## s on the lap. Interpolated curvature lies between its two samples, so the
## largest sample in the covered range bounds it; a hair of margin covers
## rounding in the interpolation.
func curv_bound(s: float, reach: float) -> float:
	if M < 2:
		return INF
	if _kmax_m != M or K.size() != M:
		_kmax_build()
	var first := int(floor(fposmod(s, L) / ds)) % M
	var count := int(ceil(reach / ds)) + 3
	var top: float
	if count >= M:
		top = _kmax_range(0, M - 1)
	elif first + count - 1 < M:
		top = _kmax_range(first, first + count - 1)
	else:
		top = maxf(_kmax_range(first, M - 1), _kmax_range(0, first + count - 1 - M))
	return top * 1.000001 + 1e-9


## Nearest sample index within max_r metres, or -1.
func nearest(x: float, z: float, max_r := 60.0) -> int:
	var R := int(ceil(max_r / CELL))
	var cx := int(floor(x / CELL))
	var cz := int(floor(z / CELL))
	var best := -1
	var bd := INF
	for ix in range(cx - R, cx + R + 1):
		for iz in range(cz - R, cz + R + 1):
			var key := _gkey(ix, iz)
			if not _grid.has(key):
				continue
			for i in _grid[key]:
				var dx := X[i] - x
				var dz := Z[i] - z
				var d2 := dx * dx + dz * dz
				if d2 < bd:
					bd = d2
					best = i
	return best


## Distance from (x,z) to the centreline (brute force fallback for far points).
func dist_to(x: float, z: float) -> float:
	var n := nearest(x, z, 90.0)
	if n >= 0:
		return Vector2(X[n] - x, Z[n] - z).length()
	var bd := INF
	for i in range(0, M, 2):
		var dx := X[i] - x
		var dz := Z[i] - z
		bd = minf(bd, dx * dx + dz * dz)
	return sqrt(bd)


## Project a world point to (s, d) track coordinates (approximate, uses nearest sample).
func locate_xz(x: float, z: float) -> Vector2:
	var i := nearest(x, z, 120.0)
	if i < 0:
		return Vector2(0.0, 0.0)
	var dx := x - X[i]
	var dz := z - Z[i]
	var tx := TX[i]
	var tz := TZ[i]
	var along := dx * tx + dz * tz
	var d := dx * NX[i] + dz * NZ[i]
	return Vector2(mod_s(i * ds + along), d)


## Which samples have the other pass alongside, how far away, and the edges
## and median that follow from it (see JOIN). Elevations of the two passes
## meet: the pipeline sampled each carriageway's centre on its own, up to
## 0.75 m apart across the same street, and one road is level across.
func _join_build(data: Dictionary, reverse: bool) -> void:
	JOIN.resize(M)
	JOIN.fill(0.0)
	PAIR.resize(M)
	PAIR.fill(-1)
	EDGE_L.resize(M)
	EDGE_L.fill(half_w)
	EDGE_R.resize(M)
	EDGE_R.fill(half_w)
	MEDIAN.resize(M)
	MEDIAN.fill(0.0)
	if not bool(data.get("one_way", false)) or M < 8:
		return
	var other_y := PackedFloat32Array()
	other_y.resize(M)
	var hint := -1
	for i in M:
		var j := _alongside_near(i, hint) if hint >= 0 else -1
		if j < 0:
			j = _alongside_grid(i)
		hint = j
		if j < 0:
			continue
		# The nearest point of the other pass's polyline, not just its sample.
		var p := Vector2(X[i], Z[i])
		var best := Vector3(X[j], Y[j], Z[j])
		var best_d := INF
		for k: int in [posmod(j - 1, M), j]:
			var a := Vector3(X[k], Y[k], Z[k])
			var b := Vector3(X[(k + 1) % M], Y[(k + 1) % M], Z[(k + 1) % M])
			var ab := Vector2(b.x - a.x, b.z - a.z)
			var u := clampf((p - Vector2(a.x, a.z)).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
			var q := a.lerp(b, u)
			var dq := p.distance_squared_to(Vector2(q.x, q.z))
			if dq < best_d:
				best_d = dq
				best = q
		var parted := false
		for sp: Vector3 in splits:
			if p.distance_to(Vector2(sp.x, sp.y)) < sp.z:
				parted = true
		if parted:
			continue
		PAIR[i] = j
		JOIN[i] = ((best.x - X[i]) * NX[i] + (best.z - Z[i]) * NZ[i]) * 0.5
		other_y[i] = best.y
	# Metres to the nearest sample without a pass alongside, either way round.
	var reach := PackedFloat32Array()
	reach.resize(M)
	reach.fill(INF)
	for sweep in 2:
		var run := INF
		for n in M * 2:
			var i := n % M if sweep == 0 else M - 1 - (n % M)
			run = 0.0 if PAIR[i] < 0 else run + ds_h
			reach[i] = minf(reach[i], run)
	for i in M:
		if PAIR[i] < 0:
			continue
		var level := smoothstep(0.0, 50.0, reach[i])
		Y[i] += (other_y[i] - Y[i]) * 0.5 * level
		var far := half_w + 2.0 * absf(JOIN[i]) * smoothstep(0.0, JOIN_TAPER, reach[i])
		if JOIN[i] < 0.0:
			EDGE_L[i] = far
		else:
			EDGE_R[i] = far
	_frames()
	if data.has("median"):
		var ends: Array = data.median
		var entry: Array = ends[1 if reverse else 0]
		var exit: Array = ends[0 if reverse else 1]
		var start := locate_xz(float(entry[0]), float(entry[1])).x
		var length := mod_s(locate_xz(float(exit[0]), float(exit[1])).x - start)
		var steps := int(length / ds)
		for k in steps + 1:
			var x := k * ds
			var i := posmod(roundi((start + x) / ds), M)
			if PAIR[i] >= 0:
				MEDIAN[i] = smoothstep(0.0, MEDIAN_EASE, minf(x, length - x))
		for i in M:
			if PAIR[i] >= 0 and MEDIAN[i] <= 0.0:
				MEDIAN[i] = MEDIAN[PAIR[i]]


func _alongside_score(i: int, j: int) -> float:
	var gap := absi(j - i)
	if mini(gap, M - gap) * ds_h <= 60.0:
		return INF
	var dx := X[j] - X[i]
	var dz := Z[j] - Z[i]
	var d2 := dx * dx + dz * dz
	if d2 > JOIN_MAX_APART * JOIN_MAX_APART:
		return INF
	# Antiparallel within 25 degrees: the same street the other way, not a
	# junction or a merge coming in at an angle.
	var ti := Vector2(TX[i], TZ[i]).normalized()
	var tj := Vector2(TX[j], TZ[j]).normalized()
	return d2 if ti.dot(tj) < -0.9 else INF


## The alongside sample near last sample's (they move one sample a step).
func _alongside_near(i: int, hint: int) -> int:
	var best := -1
	var bd := INF
	for k in range(-6, 7):
		var j := posmod(hint + k, M)
		var score := _alongside_score(i, j)
		if score < bd:
			bd = score
			best = j
	return best


func _alongside_grid(i: int) -> int:
	var cx := int(floor(X[i] / CELL))
	var cz := int(floor(Z[i] / CELL))
	var best := -1
	var bd := INF
	for ix in range(cx - 1, cx + 2):
		for iz in range(cz - 1, cz + 2):
			var key := _gkey(ix, iz)
			if not _grid.has(key):
				continue
			for j in _grid[key]:
				var score := _alongside_score(i, j)
				if score < bd:
					bd = score
					best = j
	return best


func _island_build(data: Dictionary) -> void:
	ISLE.resize(M)
	ISLE.fill(0.0)
	islands.clear()
	for row: Array in data.get("islands", []):
		islands.append(Vector3(float(row[0]), float(row[1]), float(row[2])))
	if islands.is_empty() or EDGE_L.size() != M:
		return
	for i in M:
		var p := Vector2(X[i], Z[i])
		var n := Vector2(NX[i], NZ[i])
		for isle: Vector3 in islands:
			var c := Vector2(isle.x, isle.y)
			if p.distance_to(c) > isle.z + ISLAND_ZONE:
				continue
			var side := 1.0 if (c - p).dot(n) > 0.0 else -1.0
			ISLE[i] = side
			var reach := _reach_toward(i, n * side, c, isle.z)
			if side < 0.0:
				EDGE_L[i] = maxf(EDGE_L[i], reach)
			else:
				EDGE_R[i] = maxf(EDGE_R[i], reach)


## Farthest a gore reaches across to another pass: beyond it the ground
## between them is a city block (Vlorë's Muradie block at the square's
## island), not tarmac.
const GORE_MAX := 30.0

## How far the road reaches from sample i along `dir`: to the island kerb, or
## half way to the next pass of the lap within GORE_MAX, whichever comes first.
func _reach_toward(i: int, dir: Vector2, centre: Vector2, radius: float) -> float:
	var p := Vector2(X[i], Z[i])
	var t := half_w
	while t < 80.0:
		var q := p + dir * t
		if q.distance_to(centre) < radius + 0.3:
			# Back off to 0.3 m short of the kerb, finely.
			while t > half_w and (p + dir * t).distance_to(centre) < radius + 0.3:
				t -= 0.1
			return maxf(half_w, t)
		var k := nearest(q.x, q.y, half_w + 2.0)
		if k >= 0:
			var gap := absi(k - i)
			if mini(gap, M - gap) * ds_h > 60.0 and Vector2(X[k], Z[k]).distance_to(q) < half_w:
				return maxf(half_w, (t + half_w) * 0.5) if t <= GORE_MAX else half_w
		t += 1.0
	return half_w


## Signed offset of the joined road's middle at `s` (0: not joined).
func join_offset(s: float) -> float:
	if JOIN.size() != M:
		return 0.0
	locate(s)
	if _virt:
		return 0.0
	return lerpf(JOIN[_i0], JOIN[_i1], _t)


func joined(s: float) -> bool:
	if PAIR.size() != M:
		return false
	locate(s)
	if _virt:
		return false
	return PAIR[_i0] >= 0 and PAIR[_i1] >= 0


## Drivable reach on the driver's left / right at `s` (metres, positive).
func edge_left(s: float) -> float:
	if EDGE_L.size() != M:
		return half_w
	locate(s)
	if _virt:
		return lerpf(VEL[_i0], VEL[_i1], _t)
	return lerpf(EDGE_L[_i0], EDGE_L[_i1], _t)


func edge_right(s: float) -> float:
	if EDGE_R.size() != M:
		return half_w
	locate(s)
	if _virt:
		return lerpf(VER[_i0], VER[_i1], _t)
	return lerpf(EDGE_R[_i0], EDGE_R[_i1], _t)


## Height of Lungomare's median above the road at (s, d): 0 off it.
func median_lift(s: float, d: float) -> float:
	# Tracks built by hand (tests) have no join data.
	if MEDIAN.size() != M:
		return 0.0
	locate(s)
	if _virt:
		return 0.0
	var w := lerpf(MEDIAN[_i0], MEDIAN[_i1], _t)
	if w <= 0.0:
		return 0.0
	var x := absf(d - lerpf(JOIN[_i0], JOIN[_i1], _t))
	if x >= MEDIAN_HALF:
		return 0.0
	return MEDIAN_H * w * (1.0 - smoothstep(MEDIAN_TOP, MEDIAN_HALF, x))


## d(height)/d(d) of the median under (s, d): positive where it rises to the right.
func median_slope(s: float, d: float) -> float:
	return (median_lift(s, d + 0.05) - median_lift(s, d - 0.05)) / 0.1


func stats() -> Dictionary:
	var max_k := 0.0
	var miny := INF
	var maxy := -INF
	for i in M:
		max_k = maxf(max_k, absf(K[i]))
		miny = minf(miny, Y[i]); maxy = maxf(maxy, Y[i])
	return {"L": roundi(L), "M": M, "minR": roundi(1.0 / maxf(max_k, 1e-6)), "y": [miny, maxy]}


## Where `s` is drawn for a car going round crossing `via` (1-based; 0: its
## own pass): a virtual arc position inside the crossing, else `s` itself.
func geo(s: float, via: int) -> float:
	if via <= 0 or via > crossings.size():
		return s
	var cr: Dictionary = crossings[via - 1]
	var rel := fposmod(s - float(cr.first) * ds, L)
	if rel > (float(cr.count) - 1.0) * ds:
		return s
	return VIRT + (via - 1) * VIRT_SPAN + rel


## True while `s` lies between crossing `k`'s noses, where its car goes round.
func in_crossing(k: int, s: float) -> bool:
	if k < 0 or k >= crossings.size():
		return false
	var cr: Dictionary = crossings[k]
	var rel := fposmod(s - float(cr["in"]) * ds, L)
	return rel > 0.0 and rel < fposmod((float(cr.out) - float(cr["in"])) * ds, L)


## The crossing whose first nose a car passed going forward from s0 to s1
## on the side of the other pass (d beyond the joined road's middle), or -1.
func crossing_taken(s0: float, s1: float, d: float) -> int:
	for k in crossings.size():
		var cr: Dictionary = crossings[k]
		var nose := float(cr["in"]) * ds
		var a := fposmod(s0 - nose, L)
		var b := fposmod(s1 - nose, L)
		# Crossed when it was just behind the nose and is now just past it.
		if a > L * 0.5 and b < L * 0.5 and b < 30.0:
			var middle := float(cr.join)
			if (d - middle) * signf(middle) > 0.0:
				return k
	return -1


## The joined road's middle (signed, from the centreline) at the next
## crossing's nose within `reach` metres ahead of `s`, or 0.
func crossing_join_ahead(s: float, reach: float) -> float:
	for cr: Dictionary in crossings:
		if fposmod(float(cr["in"]) * ds - s, L) < reach:
			return float(cr.join)
	return 0.0


## Metres to the next crossing's first nose ahead of `s` (INF when none).
func to_crossing(s: float) -> float:
	var best := INF
	for cr: Dictionary in crossings:
		best = minf(best, fposmod(float(cr["in"]) * ds - s, L))
	return best


## Finds the crossings and builds their frames (see `crossings`).
func _crossing_build() -> void:
	crossings.clear()
	for arr in [VX, VY, VZ, VNX, VNZ, VTX, VTY, VTZ, VHD, VK, VEL, VER]:
		arr.resize(0)
	if islands.is_empty() or PAIR.size() != M:
		return
	for isle: Vector3 in islands:
		var c := Vector2(isle.x, isle.y)
		var ring := isle.z + half_w + CROSS_RING
		var near := PackedByteArray()
		near.resize(M)
		for i in M:
			near[i] = 1 if Vector2(X[i], Z[i]).distance_to(c) < ring else 0
		var found: Array[Dictionary] = []
		for i in M:
			# The start of each run of samples round the ring.
			if near[i] == 0 or near[posmod(i - 1, M)] == 1:
				continue
			# The noses: the last joined sample before the passes part and the
			# first where they meet again.
			var e_in := i
			var steps := 0
			if PAIR[e_in] < 0:
				while PAIR[e_in] < 0 and steps < 200:
					e_in = posmod(e_in - 1, M)
					steps += 1
			else:
				while PAIR[(e_in + 1) % M] >= 0 and near[(e_in + 1) % M] == 1 and steps < 200:
					e_in = (e_in + 1) % M
					steps += 1
			var e_out := (e_in + 1) % M
			while PAIR[e_out] < 0 and steps < 400:
				e_out = (e_out + 1) % M
				steps += 1
			if steps >= 400 or PAIR[e_in] < 0 or PAIR[e_out] < 0 or e_out == (e_in + 1) % M:
				continue
			var n := posmod(e_out - e_in, M)
			var j_in := PAIR[e_in]
			var j_out := PAIR[e_out]
			# The other pass goes round the island the other way, from j_out to
			# j_in, on samples of its own (a U-turn round an island has none).
			var nb := posmod(j_in - j_out, M)
			if n * ds > 400.0 or nb * ds > 400.0 or nb < 4:
				continue
			if posmod(j_out - e_in, M) <= n or posmod(e_in - j_out, M) <= nb:
				continue
			found.append({"in": e_in, "out": e_out, "j_in": j_in, "j_out": j_out, "n": n, "nb": nb})
		crossings.append_array(found)
	if crossings.is_empty():
		return
	_crossing_level()
	for cr: Dictionary in crossings:
		_crossing_frame(cr)
	# No taper before a crossing's noses: the joined road runs full width up
	# to the island, and the side a car is on there is the way it goes round.
	for cr: Dictionary in crossings:
		for sweep: Array in [[int(cr["in"]), -1], [int(cr.out), 1]]:
			var at: int = sweep[0]
			for k in int(JOIN_TAPER / ds_h) + 2:
				var i := posmod(at + k * int(sweep[1]), M)
				if PAIR[i] < 0:
					continue
				var far := half_w + 2.0 * absf(JOIN[i])
				if JOIN[i] < 0.0:
					EDGE_L[i] = maxf(EDGE_L[i], far)
				else:
					EDGE_R[i] = maxf(EDGE_R[i], far)


## Up to a crossing's noses a car may be on either half of the road, so
## both halves are level right up to them (not eased apart over the last
## 50 m as before other splits); each pass then eases back to its own
## height over its first CROSS_EASE metres round the island.
const CROSS_EASE := 25.0

func _crossing_level() -> void:
	var span := int(60.0 / ds_h)
	var ease := int(CROSS_EASE / ds_h)
	var shift := {}
	for cr: Dictionary in crossings:
		for sweep: Array in [[int(cr["in"]), -1], [int(cr.out), 1]]:
			var at: int = sweep[0]
			var before := Y[at]
			for k in span:
				var i := posmod(at + k * int(sweep[1]), M)
				if PAIR[i] < 0:
					break
				var mean := (Y[i] + Y[PAIR[i]]) * 0.5
				Y[i] = mean
				Y[PAIR[i]] = mean
			shift[at] = [Y[at] - before, -int(sweep[1])]
	for at: int in shift:
		var lift: float = shift[at][0]
		var dir: int = shift[at][1]
		for k in range(1, ease + 1):
			var i := posmod(at + k * dir, M)
			if PAIR[i] >= 0:
				break
			Y[i] += lift * (1.0 - smoothstep(0.0, float(ease), float(k)))
	_frames()


func _crossing_frame(cr: Dictionary) -> void:
	var e_in: int = cr["in"]
	var n: int = cr.n
	var j_in: float = float(cr.j_in)
	var nb: float = float(cr.nb)
	var j_in_join := JOIN[e_in]
	var j_out_join := JOIN[int(cr.out)]
	cr["join"] = (j_in_join + j_out_join) * 0.5
	cr["first"] = posmod(e_in - CROSS_PAD, M)
	cr["base"] = VX.size()
	var count := n + 2 * CROSS_PAD + 1
	cr["count"] = count
	var base: int = cr.base
	for arr in [VX, VY, VZ, VNX, VNZ, VTX, VTY, VTZ, VHD, VK, VEL, VER]:
		arr.resize(base + count)
	var blend := mini(CROSS_BLEND, n / 3)
	for v in count:
		var k := v - CROSS_PAD           # samples past the first nose
		var own := posmod(e_in + k, M)
		VX[base + v] = X[own]; VY[base + v] = Y[own]; VZ[base + v] = Z[own]
		VEL[base + v] = EDGE_L[own]; VER[base + v] = EDGE_R[own]
		if k < 0 or k > n:
			# Beyond the noses the frames are the same.
			continue
		var u := float(k) / float(n)
		# The other pass at the same fraction of its way round, backwards.
		var jf := j_in - u * nb
		var j0 := posmod(floori(jf), M)
		var j1 := (j0 + 1) % M
		var t := jf - floorf(jf)
		var bc := Vector3(lerpf(X[j0], X[j1], t), lerpf(Y[j0], Y[j1], t), lerpf(Z[j0], Z[j1], t))
		var bn := Vector2(lerpf(NX[j0], NX[j1], t), lerpf(NZ[j0], NZ[j1], t))
		var join := lerpf(j_in_join, j_out_join, u)
		# From the car's own frame at each nose to the other pass's over
		# CROSS_BLEND samples, so the car never jumps where it commits.
		var w := smoothstep(0.0, float(blend), float(k)) * smoothstep(0.0, float(blend), float(n - k))
		VX[base + v] = lerpf(X[own], bc.x + 2.0 * join * bn.x, w)
		VY[base + v] = lerpf(Y[own], bc.y, w)
		VZ[base + v] = lerpf(Z[own], bc.z + 2.0 * join * bn.y, w)
		# Its drivable span: the other carriageway's, seen from this frame
		# (d = 2 join - its d). At the noses both are the whole joined road.
		var el := lerpf(EDGE_L[j0], EDGE_L[j1], t)
		var er := lerpf(EDGE_R[j0], EDGE_R[j1], t)
		VEL[base + v] = er - 2.0 * join
		VER[base + v] = 2.0 * join + el
	# Frames of the virtual centreline, as _frames() does for the lap.
	for v in count:
		var a := base + maxi(v - 1, 0)
		var b := base + mini(v + 1, count - 1)
		var tx := VX[b] - VX[a]
		var ty := VY[b] - VY[a]
		var tz := VZ[b] - VZ[a]
		var l := Vector3(tx, ty, tz).length()
		if l < 1e-9:
			l = 1.0
		VTX[base + v] = tx / l; VTY[base + v] = ty / l; VTZ[base + v] = tz / l
		var lh := sqrt(tx * tx + tz * tz)
		if lh < 1e-9:
			lh = 1.0
		VNX[base + v] = -tz / lh; VNZ[base + v] = tx / lh
		VHD[base + v] = atan2(-tx, tz)
	var k0 := PackedFloat32Array()
	k0.resize(count)
	for v in count:
		var a := maxi(v - 1, 0)
		var b := mini(v + 1, count - 1)
		k0[v] = wrap_ang(VHD[base + b] - VHD[base + a]) / (float(b - a) * ds)
	for v in count:
		var sum := 0.0
		var w := 0
		for o in range(-3, 4):
			if v + o >= 0 and v + o < count:
				sum += k0[v + o]
				w += 1
		VK[base + v] = sum / w
