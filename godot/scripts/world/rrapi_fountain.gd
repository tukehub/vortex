class_name RrapiFountain
extends Node3D
## Rrapi, Vlorë: where Dhimitër Konomi comes down to the shore road, the
## two carriageways part (track.json "splits") with an island between them,
## and on it a lion fountain (an interpretation; the place is named for the
## great plane tree that stands there):
##   island    from where the carriageways part to where they are 36 m
##             apart: granite kerbs round a lawn, a paved ring round the
##             fountain
##   fountain  Luani, the city's own: the supplied lion sculpture, gilded,
##             standing on a worn slab on a rock in a low round basin of
##             mossy concrete, half as large again as life (SPRING) to read
##             from the road; its jet arcs from the mouth to the basin's
##             front rim (shaders/fountain_water.gdshader), where people fill
##             their bottles (PEOPLE), and two plane trees stand behind
## The great plane tree itself is the "rrapi_tree" anchor (plane_tree()).
## Local frame: the lion looks toward -Z, up the shore road at the traffic
## coming down from Lungomare.

## Luani: the supplied lion sculpture (tools/build_luani.py), life size,
## 1.45 m nose to rump; luani.json holds its transform and mouth.
const LION := "res://assets/landmarks/luani/luani.obj"
const LION_META := "res://assets/landmarks/luani/luani.json"
const LION_Z := 0.2
const BASIN_R := 1.75
const BASIN_H := 0.5
const RIM := 0.28
const GAP_MAX := 36.0
const KERB_H := 0.16
const RING_R := 6.2
const REACH := 1400.0
const TREE := "res://assets/foliage/tree_small_02_mobile.glb"
## The basin, rock, lion and jet, larger than life.
const SPRING := 1.5
## Renderpeople's rigged scans (CC BY 4.0; tools/build_spring_people.py),
## posed here: one bent over the rim filling a bottle in the jet, one
## waiting with hers, one drinking. Models face +Z, in centimetres.
const PEOPLE := "res://assets/models/people/%s.glb"
const PEOPLE_REACH := 320.0

var people := 0
var bottle_top := Vector3.ZERO

var island_area := 0.0
var island_points := 0
var mouth := Vector3.ZERO
var built_lion := false


## The island round the anchor, fitted between the two passes that part
## there, then the fountain on it. `xf`: the anchor's transform (world).
func build(track: RaceTrack, xf: Transform3D) -> void:
	name = "RrapiFountain"
	var top := 0.0
	var facing := 0.0
	if track != null:
		var ring := island_ring(track, Vector2(xf.origin.x, xf.origin.z))
		if ring.size() >= 3:
			top = _island(track, ring, xf)
		facing = _roomiest(track, xf)
	_fountain(top, facing)


## The bearing (local yaw) to turn the lion, its jet and its people from -Z
## toward the island's widest side, so nobody stands at the kerb; as near to
## facing the traffic (-Z) as the room allows.
func _roomiest(track: RaceTrack, xf: Transform3D) -> float:
	var best := 0.0
	var best_room := -INF
	for k in 24:
		var yaw := wrapf(k * TAU / 24.0, -PI, PI)
		var room := INF
		for r: float in [3.8, 5.2]:
			for spread: float in [-0.5, 0.0, 0.5]:
				var local := Basis(Vector3.UP, yaw + spread) * Vector3(0, 0, -r)
				var w := xf * local
				room = minf(room, track.dist_to(w.x, w.z) - track.half_w)
		# Keep facing the traffic unless that side is cramped.
		var score := minf(room, 3.0) - absf(yaw) * 0.15
		if score > best_room:
			best_room = score
			best = yaw
	return best


## The island's outline (world xz): the inner kerb line of each pass where
## the two have parted and are at most GAP_MAX apart, one along the lap and
## the other back, which closes the loop.
static func island_ring(track: RaceTrack, at: Vector2) -> PackedVector2Array:
	var runs := {}
	var near := PackedInt32Array()
	for k in track.M:
		if Vector2(track.X[k], track.Z[k]).distance_to(at) < 140.0 + GAP_MAX:
			near.append(k)
	for k in near:
		var p := Vector2(track.X[k], track.Z[k])
		if p.distance_to(at) > 140.0 or (track.PAIR.size() == track.M and track.PAIR[k] >= 0):
			continue
		# The other pass: the nearest sample far along the lap.
		var best := -1
		var bd := INF
		for j in near:
			var gap := absi(j - k)
			if mini(gap, track.M - gap) * track.ds < 80.0:
				continue
			var d := p.distance_squared_to(Vector2(track.X[j], track.Z[j]))
			if d < bd:
				bd = d
				best = j
		if best < 0 or sqrt(bd) > RoadMesh.ISLAND_GAP:
			continue
		var q := Vector2(track.X[best], track.Z[best])
		var n := Vector2(track.NX[k], track.NZ[k])
		var side := 1.0 if (q - p).dot(n) > 0.0 else -1.0
		var edge := p + n * side * (track.half_w + 0.02)
		# Group by pass: a run is consecutive samples.
		var key := -1
		for r: int in runs:
			var last: int = runs[r].last
			if posmod(k - last, track.M) <= 2:
				key = r
		if key < 0:
			key = k
			runs[key] = {"pts": PackedVector2Array(), "last": k}
		runs[key].pts.append(edge)
		runs[key].last = k
	var keys := runs.keys()
	if keys.size() != 2:
		return PackedVector2Array()
	var ring := PackedVector2Array()
	for r in keys:
		ring.append_array(runs[r].pts)
	if Geometry2D.is_polygon_clockwise(ring):
		ring.reverse()
	return ring


## Builds the island; returns the lawn's height (local) at the anchor.
func _island(track: RaceTrack, ring: PackedVector2Array, xf: Transform3D) -> float:
	var inv := xf.affine_inverse()
	var local := PackedVector2Array()
	var heights := PackedFloat32Array()
	for q in ring:
		var p := inv * Vector3(q.x, 0, q.y)
		local.append(Vector2(p.x, p.z))
		var k := track.nearest(q.x, q.y, 30.0)
		heights.append((track.Y[k] if k >= 0 else xf.origin.y) - xf.origin.y)
	island_points = local.size()
	var tris := Geometry2D.triangulate_polygon(local)
	var lawn := ArchKit.begin()
	var kerb := ArchKit.begin()
	var paving := ArchKit.begin()
	var h := func(i: int) -> float: return heights[i] + KERB_H
	for t in range(0, tris.size(), 3):
		var v: Array[Vector3] = []
		for o in 3:
			var i := tris[t + o]
			v.append(Vector3(local[i].x, h.call(i), local[i].y))
		ArchKit.wall_quad(lawn, v[0], v[1], v[2], v[2], Color.WHITE, Vector3.UP)
		island_area += absf((local[tris[t + 1]] - local[tris[t]]).cross(local[tris[t + 2]] - local[tris[t]])) * 0.5
	# Granite kerb round the edge: its face down to the road, a top band.
	for i in local.size():
		var j := (i + 1) % local.size()
		var a := Vector3(local[i].x, heights[i] - 0.05, local[i].y)
		var b := Vector3(local[j].x, heights[j] - 0.05, local[j].y)
		var e := Vector2(local[j] - local[i])
		if e.length() < 0.01:
			continue
		var out := Vector3(e.y, 0, -e.x).normalized()
		ArchKit.wall_quad(kerb, a, b, b + Vector3.UP * (KERB_H + 0.07), a + Vector3.UP * (KERB_H + 0.07), Color.WHITE, out)
		var a2 := a + Vector3.UP * (KERB_H + 0.07)
		var b2 := b + Vector3.UP * (KERB_H + 0.07)
		ArchKit.wall_quad(kerb, a2, b2, b2 - out * 0.35, a2 - out * 0.35, Color.WHITE, Vector3.UP)
	# A paved ring round the fountain, at the lawn's height there: the edge
	# heights weighted by nearness (the two roads beside it differ in level).
	var wsum := 0.0
	var y := 0.0
	for i in local.size():
		var w := 1.0 / maxf(local[i].length_squared(), 1.0)
		wsum += w
		y += float(h.call(i)) * w
	y /= wsum
	ArchKit.disc(paving, Vector3.ZERO, RING_R, y + 0.012, Color.WHITE, 48, (BASIN_R + RIM) * SPRING - 0.05)
	var granite := ArchKit.material(preload("res://assets/textures/square_granite_diff.jpg"),
		preload("res://assets/textures/square_granite_nor.jpg"), preload("res://assets/textures/square_granite_arm.jpg"), 1.2, Color(0.92, 0.92, 0.94), 0.6)
	add_child(_node(kerb, granite, "IslandKerb"))
	var paved := ArchKit.material(preload("res://assets/textures/promenade_paving_diff.jpg"),
		preload("res://assets/textures/promenade_paving_nor.jpg"), preload("res://assets/textures/promenade_paving_arm.jpg"), 2.0, Color(0.92, 0.9, 0.88), 0.8)
	add_child(_node(paving, paved, "FountainRing"))
	var grass := ArchKit.material(preload("res://assets/textures/grass_diff.jpg"),
		preload("res://assets/textures/grass_nor.jpg"), null, 2.2, Color(0.8, 0.92, 0.7), 0.7)
	grass.roughness = 0.95
	add_child(_node(lawn, grass, "IslandLawn"))
	return y


func _node(st: SurfaceTool, mat: Material, node_name: String) -> MeshInstance3D:
	st.generate_tangents()
	var n := ArchKit.node(st, mat, node_name, REACH)
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return n


## The basin, the rock and slab, the lion and the water, at local height
## y0, SPRING times life size and turned `facing` (yaw) on the island; the
## people at the rim in front of it, the plane trees behind.
func _fountain(y0: float, facing := 0.0) -> void:
	var spot := Node3D.new()
	spot.name = "Spring"
	spot.position = Vector3(0, y0, 0)
	spot.rotation.y = facing
	add_child(spot)
	var big := Node3D.new()
	big.name = "Luani"
	big.scale = Vector3.ONE * SPRING
	spot.add_child(big)
	var c := Vector3.ZERO
	# A low round basin of rough concrete, mossy where the water splashes.
	var basin := ArchKit.begin()
	ArchKit.ring_wall(basin, c, BASIN_R + RIM, -0.8, BASIN_H, Color(0.86, 0.86, 0.8), 48)
	ArchKit.disc(basin, c, BASIN_R + RIM, BASIN_H, Color(0.95, 0.95, 0.92), 48, BASIN_R)
	ArchKit.ring_wall(basin, c, BASIN_R, 0.1, BASIN_H, Color(0.62, 0.68, 0.58), 48, 0.0, TAU, true)
	var concrete := ArchKit.material(preload("res://assets/textures/concrete_diff.jpg"),
		preload("res://assets/textures/concrete_nor.jpg"), null,
		1.6, Color(0.92, 0.9, 0.84), 0.9)
	big.add_child(ArchKit.node(basin, concrete, "FountainBasin", REACH))
	# A rough rock in the water, a worn slab on it for the lion to stand on.
	var rock := LandmarkKit.begin()
	var rock_c := Vector3(0, 0.36, LION_Z + 0.05)
	_lumpy(rock, rock_c, Vector3(0.6, 0.42, 1.15), Color(0.9, 0.88, 0.82), 7)
	var slab_top := 0.86
	LandmarkKit.box(rock, Vector3(0, slab_top - 0.07, LION_Z), Vector3(0.7, 0.14, 1.6), Color(0.97, 0.95, 0.9))
	var rock_mat := LandmarkKit.material(0.92)
	rock_mat.albedo_texture = preload("res://assets/textures/concrete_diff.jpg")
	rock_mat.normal_enabled = true
	rock_mat.normal_texture = preload("res://assets/textures/concrete_nor.jpg")
	rock_mat.uv1_triplanar = true
	rock_mat.uv1_scale = Vector3.ONE * 0.8
	big.add_child(LandmarkKit.mesh_node(rock, rock_mat, "FountainRock", REACH))
	# Luani, standing on the slab, its mouth over the water.
	var lion := Node3D.new()
	lion.name = "Lion"
	lion.position = Vector3(0, slab_top, LION_Z)
	big.add_child(lion)
	if ResourceLoader.exists(LION) and FileAccess.file_exists(LION_META):
		var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(LION_META))
		var k := float(meta.scale)
		var off := Vector3(float(meta.offset[0]), float(meta.offset[1]), float(meta.offset[2]))
		var statue := MeshInstance3D.new()
		statue.name = "LionStatue"
		statue.mesh = load(LION)
		statue.material_override = lion_material()
		statue.scale = Vector3.ONE * k
		statue.position = off * k
		statue.visibility_range_end = 900.0
		lion.add_child(statue)
		var m := Vector3(float(meta.mouth[0]), float(meta.mouth[1]), float(meta.mouth[2]))
		mouth = lion.position + (m + off) * k
		built_lion = true
	else:
		mouth = lion.position + Vector3(0, 0.75, -0.8)
	var water_y := BASIN_H - 0.1
	# The people at the rim, in front; the jet arcs to the bottle being filled.
	var fill := _people(spot, mouth * SPRING)
	var end := fill / SPRING if fill != Vector3.INF else Vector3(mouth.x, water_y, mouth.z - 0.6)
	bottle_top = fill
	_water(big, water_y, Vector2(end.x, end.z))
	_stream(big, mouth, end, 0.22 if fill != Vector3.INF else 0.12)
	# The plane trees the fountain stands under.
	for at: Vector3 in [Vector3(-2.9, 0, 1.9), Vector3(2.6, 0, 2.6)]:
		var tree := plane_tree()
		tree.position = at * SPRING
		tree.rotation.y = at.x
		spot.add_child(tree)


## Three people round the front of the rim (local -Z of `spot`): returns the
## top of the bottle held in the jet (spot's frame), or INF without models.
func _people(spot: Node3D, lion_mouth: Vector3) -> Vector3:
	var rim := (BASIN_R + RIM) * SPRING
	var fill := Vector3.INF
	# Filling: bent over the rim, the bottle reached out under the jet.
	var filler := _person(spot, "eric", Vector3(lion_mouth.x + 0.35, 0, -rim - 0.42), 0.0, "fill")
	if filler != null:
		var hand := _palm(filler, "r")
		fill = hand + Vector3(0, 0.17, 0)
		_bottle(spot, hand, Vector3.UP, "BottleFilling")
	# Waiting her turn, a bottle in her hand.
	var waiting := _person(spot, "carla", Vector3(1.55, 0, -rim - 0.95), deg_to_rad(-25.0), "wait")
	if waiting != null:
		_bottle(spot, _palm(waiting, "r"), Vector3.UP, "BottleWaiting")
	# Drinking from a filled one, turned away from the basin.
	var drinking := _person(spot, "claudia", Vector3(-1.85, 0, -rim - 1.3), deg_to_rad(155.0), "drink")
	if drinking != null:
		var at := _palm(drinking, "r")
		var head := _bone_at(drinking, "head_07")
		_bottle(spot, at, (head - at).normalized().lerp(Vector3.UP, 0.2).normalized(), "BottleDrinking")
	return fill


## One of the people, posed, on the ground at `at` (spot's frame) facing
## `yaw` (0: +Z, toward the lion). Null when the model is missing.
func _person(spot: Node3D, who: String, at: Vector3, yaw: float, pose: String) -> Node3D:
	var path := PEOPLE % who
	if not ResourceLoader.exists(path):
		return null
	var root := (load(path) as PackedScene).instantiate() as Node3D
	root.name = "Person_" + who
	root.scale = Vector3.ONE * 0.01
	root.position = at
	root.rotation.y = yaw
	spot.add_child(root)
	var skel := root.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).visibility_range_end = PEOPLE_REACH
	_pose(skel, pose)
	people += 1
	return root


## Bends the A-posed rig (the model's frame, centimetres: +Z forward, +Y
## up, -X its right): the spine and legs by turning each bone so its child
## lies along a direction, the arms by reaching each palm for a point.
static func _pose(skel: Skeleton3D, pose: String) -> void:
	var chain := []
	var reach := []
	var head := func() -> Vector3: return skel.get_bone_global_pose(skel.find_bone("head_07")).origin
	match pose:
		"fill":
			# Bent at the hips over the rim; the bottle held out under the
			# jet, the other hand on the knee.
			chain = [["spine_01_03", "spine_02_04", Vector3(0, 0.88, 0.47)],
				["spine_02_04", "spine_03_05", Vector3(0, 0.78, 0.62)],
				["spine_03_05", "neck_06", Vector3(0, 0.72, 0.69)],
				["neck_06", "head_07", Vector3(0, 0.8, 0.6)],
				["upperleg_r_081", "lowerleg_r_082", Vector3(-0.04, -0.97, 0.22)],
				["upperleg_l_074", "lowerleg_l_075", Vector3(0.04, -0.97, 0.22)],
				["lowerleg_r_082", "foot_r_083", Vector3(-0.02, -0.99, -0.12)],
				["lowerleg_l_075", "foot_l_076", Vector3(0.02, -0.99, -0.12)]]
			reach = [["r", func() -> Vector3: return Vector3(-14, 96, 72), Vector3(-1, -0.6, 0)],
				["l", func() -> Vector3: return Vector3(16, 66, 30), Vector3(1, 0.2, -0.2)]]
		"wait":
			chain = [["neck_06", "head_07", Vector3(-0.25, 0.95, 0.15)]]
			reach = [["r", func() -> Vector3: return Vector3(-21, 92, 16), Vector3(-1, 0, -0.4)],
				["l", func() -> Vector3: return Vector3(24, 82, 4), Vector3(1, 0, -0.3)]]
		"drink":
			# Head back, the bottle at her lips.
			chain = [["neck_06", "head_07", Vector3(0, 0.97, -0.24)]]
			reach = [["r", func() -> Vector3: return head.call() + Vector3(-5, -4, 17), Vector3(-1, -1, 0)],
				["l", func() -> Vector3: return Vector3(24, 82, 4), Vector3(1, 0, -0.3)]]
	for link: Array in chain:
		_aim(skel, str(link[0]), str(link[1]), link[2])
	for arm: Array in reach:
		skel.force_update_all_bone_transforms()
		_reach(skel, str(arm[0]), (arm[1] as Callable).call(), arm[2])


## Two-bone reach: the upper arm and forearm of `side` turned so the palm
## comes to `target` (skeleton space), the elbow out toward `pole`.
static func _reach(skel: Skeleton3D, side: String, target: Vector3, pole: Vector3) -> void:
	var r := side == "r"
	var upper := "upperarm_r_049" if r else "upperarm_l_024"
	var lower := "lowerarm_r_050" if r else "lowerarm_l_025"
	var hand := "hand_r_051" if r else "hand_l_026"
	var knuckle := "middle_01_r_060" if r else "middle_01_l_035"
	var s := skel.get_bone_global_pose(skel.find_bone(upper)).origin
	var e := skel.get_bone_global_pose(skel.find_bone(lower)).origin
	var h := skel.get_bone_global_pose(skel.find_bone(hand)).origin
	var k := skel.get_bone_global_pose(skel.find_bone(knuckle)).origin
	# The palm sits 55 % of the way from the wrist to the knuckles: reach
	# with the wrist for the target less that.
	var palm := (k - h) * 0.55
	var a := e.distance_to(s)
	var b := h.distance_to(e)
	var to := target - palm - s
	var d := clampf(to.length(), absf(a - b) + 0.5, a + b - 0.5)
	var dir := to.normalized()
	var x := (a * a - b * b + d * d) / (2.0 * d)
	var up := sqrt(maxf(a * a - x * x, 0.0))
	var bend := (pole - dir * pole.dot(dir)).normalized()
	var elbow := s + dir * x + bend * up
	_aim(skel, upper, lower, elbow - s)
	_aim(skel, lower, hand, s + dir * d - elbow)


static func _aim(skel: Skeleton3D, bone: String, child: String, dir: Vector3) -> void:
	var b := skel.find_bone(bone)
	var c := skel.find_bone(child)
	if b < 0 or c < 0:
		return
	skel.force_update_all_bone_transforms()
	var g := skel.get_bone_global_pose(b)
	var now := (skel.get_bone_global_pose(c).origin - g.origin).normalized()
	var turn := Quaternion(now, dir.normalized())
	var want := Basis(turn) * g.basis
	var parent := skel.get_bone_parent(b)
	var pb := skel.get_bone_global_pose(parent).basis if parent >= 0 else Basis.IDENTITY
	skel.set_bone_pose_rotation(b, (pb.orthonormalized().inverse() * want.orthonormalized()).get_rotation_quaternion())
	skel.force_update_all_bone_transforms()


## A bone's position in the spring's frame (the person is its child).
static func _bone_at(person: Node3D, bone: String) -> Vector3:
	var skel := person.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var xf := skel.get_bone_global_pose(skel.find_bone(bone))
	var n: Node = skel
	while n != person.get_parent():
		xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf.origin


## Where a hand grips: the palm, between the wrist and the knuckles.
static func _palm(person: Node3D, side: String) -> Vector3:
	var wrist := _bone_at(person, "hand_%s_%s" % [side, "051" if side == "r" else "026"])
	var knuckle := _bone_at(person, "middle_01_%s_%s" % [side, "060" if side == "r" else "035"])
	return wrist.lerp(knuckle, 0.55)


## A 1.5 l bottle of clear plastic and a blue cap, gripped at `at`.
func _bottle(spot: Node3D, at: Vector3, up: Vector3, node_name: String) -> void:
	var body := CylinderMesh.new()
	body.top_radius = 0.038
	body.bottom_radius = 0.045
	body.height = 0.27
	body.radial_segments = 10
	var plastic := StandardMaterial3D.new()
	plastic.albedo_color = Color(0.78, 0.9, 0.96, 0.55)
	plastic.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	plastic.roughness = 0.12
	plastic.metallic_specular = 0.8
	body.material = plastic
	var cap := CylinderMesh.new()
	cap.top_radius = 0.015
	cap.bottom_radius = 0.015
	cap.height = 0.03
	cap.radial_segments = 8
	var blue := StandardMaterial3D.new()
	blue.albedo_color = Color(0.1, 0.32, 0.8)
	cap.material = blue
	var node := MeshInstance3D.new()
	node.name = node_name
	node.mesh = body
	# Cylinders run along their Y: turn Y onto `up`.
	var basis := Basis(Quaternion(Vector3.UP, up.normalized()))
	node.transform = Transform3D(basis, at + up.normalized() * 0.02)
	node.visibility_range_end = PEOPLE_REACH
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spot.add_child(node)
	var lid := MeshInstance3D.new()
	lid.mesh = cap
	lid.position = Vector3(0, 0.15, 0)
	node.add_child(lid)


## The statue's gilding: the baked gold over the sculpt's own normal and
## roughness maps (tools/build_luani.py).
static func lion_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load("res://assets/landmarks/luani/luani_gilt.jpg")
	m.normal_enabled = true
	m.normal_texture = load("res://assets/landmarks/luani/luani_nor.jpg")
	m.roughness_texture = load("res://assets/landmarks/luani/luani_rough.jpg")
	m.roughness = 1.0
	m.metallic = 0.85
	m.metallic_specular = 0.6
	return m


## An ellipsoid with a gently lumpy surface (`shag` > 0 makes it shaggier).
static func _lumpy(st: SurfaceTool, c: Vector3, r: Vector3, col: Color, shag: int) -> void:
	var rows := 10
	var cols := 16
	var pt := func(i: int, j: int) -> Vector3:
		var th := PI * i / rows
		var ph := TAU * j / cols
		var d := Vector3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph))
		var bump := 1.0 + 0.045 * shag * sin(ph * 5.0 + th * 3.0) * sin(th * 7.0 + ph * 2.0)
		return c + d * r * bump
	for i in rows:
		for j in cols:
			var a: Vector3 = pt.call(i, j)
			var b: Vector3 = pt.call(i + 1, j)
			var cc: Vector3 = pt.call(i + 1, j + 1)
			var d: Vector3 = pt.call(i, j + 1)
			for v: Vector3 in [a, d, cc, a, cc, b]:
				st.set_color(col)
				st.set_normal(((v - c) / (r * r)).normalized())
				st.add_vertex(v)


func _water(parent: Node3D, y: float, fall: Vector2) -> void:
	var disc := ArchKit.begin()
	ArchKit.disc(disc, Vector3.ZERO, BASIN_R, y, Color.WHITE, 48)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/fountain_water.gdshader")
	mat.set_shader_parameter("pool", true)
	mat.set_shader_parameter("fall", fall)
	var n := ArchKit.node(disc, mat, "BasinWater", 500.0)
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(n)


## The jet: a thin tube along the arc from the mouth to the water, its
## surface running toward the basin.
func _stream(parent: Node3D, from: Vector3, to: Vector3, arc := 0.12) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := 16
	var sides := 6
	var pts: Array[Vector3] = []
	for i in rows + 1:
		var t := float(i) / rows
		var p := from.lerp(to, t)
		# Out of the mouth and falling: a little rise, then the drop.
		p.y += arc * 4.0 * t * (1.0 - t)
		p.z += -0.15 * sin(t * PI) * (1.0 - t)
		pts.append(p)
	for i in rows:
		var a := pts[i]
		var b := pts[i + 1]
		var dir := (b - a).normalized()
		var side := dir.cross(Vector3.RIGHT).normalized()
		var up := side.cross(dir).normalized()
		var ra := lerpf(0.018, 0.03, float(i) / rows)
		var rb := lerpf(0.018, 0.03, float(i + 1) / rows)
		for k in sides:
			var a0 := TAU * k / sides
			var a1 := TAU * (k + 1) / sides
			var o0 := side * cos(a0) + up * sin(a0)
			var o1 := side * cos(a1) + up * sin(a1)
			var quad := [[a + o0 * ra, o0, Vector2(float(k) / sides, float(i) / rows)],
				[b + o0 * rb, o0, Vector2(float(k) / sides, float(i + 1) / rows)],
				[b + o1 * rb, o1, Vector2(float(k + 1) / sides, float(i + 1) / rows)],
				[a + o1 * ra, o1, Vector2(float(k + 1) / sides, float(i) / rows)]]
			for j in [0, 1, 2, 0, 2, 3]:
				st.set_normal(quad[j][1])
				st.set_uv(quad[j][2])
				st.add_vertex(quad[j][0])
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/fountain_water.gdshader")
	mat.set_shader_parameter("pool", false)
	var n := MeshInstance3D.new()
	n.name = "LionStream"
	n.mesh = st.commit()
	n.material_override = mat
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.visibility_range_end = 400.0
	parent.add_child(n)


## Rrapi itself: a great plane tree, the city's CC0 broadleaf (Tree Small 02)
## grown to plane-tree size.
static func plane_tree() -> Node3D:
	var root := Node3D.new()
	root.name = "RrapiTree"
	var scene: PackedScene = load(TREE)
	var tree := scene.instantiate() as Node3D
	tree.scale = Vector3.ONE * 2.4
	tree.rotation.y = 0.7
	root.add_child(tree)
	tree.add_child(_canopy())
	return root


## The model is a bare skeleton of branches: leaf clumps round its crown,
## crossed cut-outs from the city's photographic tree (its crown only).
static func _canopy() -> MeshInstance3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1912
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var centre := Vector3(0.45, 6.0, 1.3)
	var radii := Vector3(2.6, 2.1, 3.5)
	for n in 46:
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.7, 1), rng.randf_range(-1, 1))
		if dir.length() > 1.0:
			dir = dir.normalized()
		var at := centre + dir * radii * rng.randf_range(0.55, 1.0)
		var size := rng.randf_range(1.5, 2.2)
		# The whole crown, mirrored at random: a ragged outline every time.
		var uv := Rect2(0.1, 0.02, 0.8, 0.66)
		if rng.randf() < 0.5:
			uv = Rect2(0.9, 0.02, -0.8, 0.66)
		var yaw := rng.randf() * PI
		for turn: float in [0.0, PI * 0.5]:
			var ax := Vector3(cos(yaw + turn), 0, sin(yaw + turn)) * size
			var up := Vector3.UP * size * 0.85
			var quad := [at - ax - up, at + ax - up, at + ax + up, at - ax + up]
			var uvs := [Vector2(uv.position.x, uv.end.y), uv.end, Vector2(uv.end.x, uv.position.y), uv.position]
			var nrm := (at - centre + Vector3.UP * 0.8).normalized()
			for k in [0, 1, 2, 0, 2, 3]:
				st.set_normal(nrm)
				st.set_uv(uvs[k])
				st.add_vertex(quad[k])
	var m := StandardMaterial3D.new()
	m.albedo_texture = load("res://assets/foliage/photographic_tree.png")
	m.albedo_color = Color(0.86, 0.9, 0.8)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.35
	m.alpha_antialiasing_mode = BaseMaterial3D.ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 1.0
	var mi := MeshInstance3D.new()
	mi.name = "Canopy"
	mi.mesh = st.commit()
	mi.material_override = m
	return mi
