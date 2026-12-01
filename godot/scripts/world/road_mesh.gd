class_name RoadMesh
extends Node3D
## Builds the race road from a RaceTrack: asphalt surface with UV (u across,
## v along), kerbs, a skirt down to the terrain, and start/finish line.
##
## Each layer (surface, kerbs, barriers, shoulders) is built for the whole lap
## as before, then split into chunk_length-metre sections of lap, one mesh
## each, with the same vertices: the renderer culls the sections out of view
## and picks a coarser level of detail for distant ones (LOD index buffers:
## fewer cross sections, merged kerb, barrier and shoulder segments). Kerbs
## and barriers stop drawing where they would be under a pixel tall
## (DETAIL_RANGE). A lap-long mesh was always drawn whole, at full detail,
## since the camera is always inside its bounds.

const Showcase := preload("res://scripts/world/tirana_showcase.gd")
const ROAD_SHADER := preload("res://shaders/road.gdshader")
const KERB_H := 0.14
const KERB_W := 0.5
const BARRIER_H := 0.5
const SKIRT := 6.0
const KERB_RED := Color(0.58, 0.075, 0.055)
const KERB_WHITE := Color(0.72, 0.72, 0.68)

## Length of the road's spatial chunks in metres (0: one mesh per layer for
## the lap, as before). tests/world_benchmark sweeps it (ROAD_CHUNK).
static var chunk_length := 150.0
## Beyond these distances (metres, by preset) kerbs and barriers are under a
## pixel tall at the phone's 3D resolution and are not drawn.
const DETAIL_RANGE := {"low": 260.0, "medium": 400.0, "high": 600.0}
## LOD "edge lengths": the geometric error each coarser level allows, in
## metres. The renderer switches when that error projects under
## mesh_lod/lod_change/threshold_pixels (2 px).
const SURFACE_LODS := {3: 0.15, 6: 0.45}
const QUAD_LODS := {3: 0.12, 6: 0.35}
## Chunked layers, by name: [MeshInstance3D, ...] in lap order.
var layers := {}
## HLOD: every hlod_group consecutive chunks of the surface and shoulders
## also form one mesh of their coarsest level, drawn in their place beyond
## hlod_group * chunk_length metres (visibility_parent), where the chunks
## would draw that level anyway: one draw call instead of hlod_group. 0: off.
static var hlod_group := 4
## The groups, by layer: [MeshInstance3D, ...].
var groups := {}
## The four layers' meshes are saved under CACHE_DIR after a road's first
## build and read back on the next (same city, direction, data, settings and
## scripts): building and splitting them in script is the road's load time.
static var use_cache := true
const CACHE_DIR := "user://cache/road"
const CACHE_VERSION := 1
const CACHE_KEEP := 6
const LAYERS := ["RoadSurface", "RoadKerbs", "RoadsideBarriers", "RoadShoulders"]
var from_cache := false

var surface_mat: ShaderMaterial
var kerb_mat: StandardMaterial3D
var skirt_mat: StandardMaterial3D
var surface: MeshInstance3D
var pavement_mat: StandardMaterial3D
var _showcase := false
var _reverse := false
var length := 0.0
var barrier_mat: StandardMaterial3D
var _terrain_height := Callable()
## Samples on a city street (VloreBoulevard.street_samples; set before
## build): 1 where the street's own granite kerbs and sidewalks replace the
## race kerbs, barriers and shoulder.
var street := PackedByteArray()
## Per sample: the side (-1, 1) facing the island where the passes part at a
## split (RaceTrack.splits); 0 elsewhere. The island has its own kerb there.
var split_side := PackedFloat32Array()


func build(track: RaceTrack, hw: float, wet: float, terrain_height := Callable(), reverse := false) -> void:
	length = track.L
	_showcase = track.id == "tirane"
	_reverse = reverse
	_terrain_height = terrain_height
	surface_mat = ShaderMaterial.new()
	surface_mat.shader = ROAD_SHADER
	surface_mat.set_shader_parameter("tex_asphalt", load("res://assets/textures/asphalt_diff.jpg"))
	surface_mat.set_shader_parameter("tex_asphalt_n", load("res://assets/textures/asphalt_nor.jpg"))
	surface_mat.set_shader_parameter("tex_asphalt_r", load("res://assets/textures/asphalt_arm.jpg"))
	surface_mat.set_shader_parameter("half_w", hw)
	surface_mat.set_shader_parameter("track_len", track.L)
	# A sprint finishes beside the start: the chequer across the other carriageway too.
	surface_mat.set_shader_parameter("finish_s", track.finish_s if track.sprint else -1.0)
	surface_mat.set_shader_parameter("wetness", wet)
	if _showcase:
		surface_mat.set_shader_parameter("showcase_length", Showcase.LENGTH)
		surface_mat.set_shader_parameter("showcase_direction", -1.0 if _reverse else 1.0)

	kerb_mat = StandardMaterial3D.new()
	kerb_mat.vertex_color_use_as_albedo = true
	kerb_mat.roughness = 0.86
	skirt_mat = StandardMaterial3D.new()
	skirt_mat.albedo_color = Color(0.46, 0.44, 0.40)
	skirt_mat.albedo_texture = load("res://assets/textures/concrete_diff.jpg")
	skirt_mat.roughness = 0.95

	split_side = split_sides(track)
	barrier_mat = _make_barrier_mat()
	if not _load_cache(track, hw, reverse):
		_build_surface(track, hw)
		_build_kerbs(track, hw)
		_build_edge_barriers(track, hw)
		_build_skirt(track, hw)
		_save_cache(track, hw, reverse)
	surface = layers.RoadSurface[0]
	if _showcase:
		_build_showcase_pavement(track, hw)
	set_wet(wet)
	surface_mat.set_shader_parameter("crossing_map", ImageTexture.create_from_image(crossing_lookup(PackedVector2Array(), track.L)))
	apply_quality()
	if not Quality.budget_changed.is_connected(apply_quality):
		Quality.budget_changed.connect(apply_quality)


## Lungomare's mountable median down the middle of the joined road: 2 m
## across, rounded shoulders up to a 10 cm crown (RaceTrack.median_lift, the
## same profile the cars ride over). Off a joined road it follows the
## centreline.
func add_paved_median(track: RaceTrack, start: float, length_m: float) -> void:
	var mesh := LandmarkKit.begin()
	var steps := maxi(1, ceili(length_m / 2.0))
	var across := [-1.0, -0.84, -0.68, -0.54, -0.45, 0.45, 0.54, 0.68, 0.84, 1.0]
	var curb := Color("#cec5ac")
	var brick := Color("#b1a18a")
	var previous: Array[Vector3] = []
	for i in steps + 1:
		var a := length_m * i / steps
		var at := start + a
		var ease := smoothstep(0.0, RaceTrack.MEDIAN_EASE, minf(a, length_m - a))
		var middle := track.join_offset(at) if track.joined(at) else 0.0
		var lift_y := pair_rise(track, at)
		var row: Array[Vector3] = []
		for x: float in across:
			var profile := RaceTrack.MEDIAN_H * ease * (1.0 - smoothstep(RaceTrack.MEDIAN_TOP, RaceTrack.MEDIAN_HALF, absf(x)))
			row.append(track.pos(at, middle + x) + Vector3.UP * (lift_y + maxf(0.006, profile)))
		if not previous.is_empty():
			for j in across.size() - 1:
				var top := absf(across[j]) < RaceTrack.MEDIAN_TOP + 0.01 and absf(across[j + 1]) < RaceTrack.MEDIAN_TOP + 0.01
				var color := brick.lerp(brick.darkened(0.08), 0.5 + 0.5 * sin(i * 2.1)) if top else curb.darkened(0.05 * absf(across[j]))
				LandmarkKit.quad_facing(mesh, previous[j], row[j], row[j + 1], previous[j + 1], color, Vector3.UP)
		previous = row
	var mat := LandmarkKit.material(0.89)
	mat.albedo_texture = preload("res://assets/textures/cobble_diff.jpg")
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3.ONE * 1.6
	var median := LandmarkKit.mesh_node(mesh, mat, "LungomarePavedMedian", 1400.0)
	median.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(median)


## Rise from this pass's centreline to the middle of the joined road at `s`
## (half the height step to the other pass; ~0 once the passes are levelled).
static func pair_rise(track: RaceTrack, s: float) -> float:
	var k := posmod(roundi(s / track.ds), track.M)
	return (track.Y[track.PAIR[k]] - track.Y[k]) * 0.5 if track.PAIR[k] >= 0 else 0.0


## Zebra crossings (plan 3.5) from props.json "road_marks": world [x, z,
## width, inferred] rows, projected onto this lap (either direction). Where
## the two passes are one road (Vlorë), a crossing is painted on both halves.
## At most MAX_CROSSINGS, nearest the start first; returns the (s, width)
## pairs used.
const MAX_CROSSINGS := 48

func set_crossings(track: RaceTrack, rows: Array, include_showcase := false) -> PackedVector2Array:
	var marks := PackedVector2Array()
	var mirrors := PackedVector2Array()
	for row in rows:
		if marks.size() >= MAX_CROSSINGS:
			break
		var x := float(row[0])
		var z := float(row[1])
		if track.dist_to(x, z) > track.half_w + 1.0:
			continue
		var at := track.locate_xz(x, z)
		if track.hidden(at.x):
			continue
		marks.append(Vector2(at.x, float(row[2])))
		var k := posmod(roundi(at.x / track.ds), track.M)
		if track.PAIR.size() == track.M and track.PAIR[k] >= 0:
			# Antiparallel: forward along this pass is back along the other.
			mirrors.append(Vector2(track.mod_s(track.PAIR[k] * track.ds - (at.x - k * track.ds)), float(row[2])))
	for mirror in mirrors:
		if marks.size() >= MAX_CROSSINGS:
			break
		# The other half may have its own mapped node for the same crossing.
		var clear := true
		for mark in marks:
			if absf(track.wrap_s(mark.x - mirror.x)) <= 55.0:
				clear = false
				break
		if clear:
			marks.append(mirror)
	if include_showcase and _showcase:
		var direction := -1.0 if _reverse else 1.0
		for distance: float in [Showcase.CROSSINGS.x, Showcase.CROSSINGS.y, Showcase.CROSSINGS.z]:
			if marks.size() >= MAX_CROSSINGS:
				break
			var at := track.mod_s(distance * direction)
			var clear := true
			for mark in marks:
				if absf(track.wrap_s(mark.x - at)) <= 55.0:
					clear = false
					break
			if clear:
				marks.append(Vector2(at, 3.4))
	var padded := marks.duplicate()
	padded.resize(MAX_CROSSINGS)
	surface_mat.set_shader_parameter("crossings", padded)
	surface_mat.set_shader_parameter("crossing_count", marks.size())
	crossing_map = crossing_lookup(marks, track.L)
	surface_mat.set_shader_parameter("crossing_map", ImageTexture.create_from_image(crossing_map))
	return marks


## The shader's per-pixel crossing lookup: one R8 texel per CROSSING_CELL
## metres of lap holding the index + 1 of the crossing whose paint (and the
## stop lines 2.2 m beyond it) reaches that cell, or 0. Crossings are at
## least 55 m apart, so no cell needs two.
const CROSSING_CELL := 8.0
var crossing_map: Image

static func crossing_lookup(marks: PackedVector2Array, lap: float) -> Image:
	var cells := maxi(1, ceili(lap / CROSSING_CELL))
	var data := PackedByteArray()
	data.resize(cells)
	data.fill(0)
	for i in marks.size():
		var reach := marks[i].y * 0.5 + 3.0
		var c0 := floori((marks[i].x - reach) / CROSSING_CELL)
		var c1 := floori((marks[i].x + reach) / CROSSING_CELL)
		for c in range(c0, c1 + 1):
			data[posmod(c, cells)] = i + 1
	return Image.create_from_data(cells, 1, false, Image.FORMAT_R8, data)


## Lanes per carriageway and whether traffic is one-way (track.json
## "lanes" / "one_way"): an out-and-back circuit races each direction on its
## own two-lane carriageway, marked with a dashed white centre.
var lane_count := 4

func set_layout(lanes: int, one_way: bool) -> void:
	lane_count = maxi(1, lanes)
	surface_mat.set_shader_parameter("lane_count", float(lane_count))
	surface_mat.set_shader_parameter("one_way", one_way)


## The shader's sin-free cell hash (road.gdshader cell_hash).
static func cell_hash(c: float, salt: float) -> float:
	var p3 := Vector3(fposmod(c * 0.1031, 1.0), fposmod(salt * 0.1031, 1.0), fposmod(c * 0.1031, 1.0))
	var d := p3.dot(Vector3(p3.y, p3.z, p3.x) + Vector3.ONE * 33.33)
	p3 += Vector3.ONE * d
	return fposmod((p3.x + p3.y) * p3.z, 1.0)


## Where road.gdshader sets hardware between lap positions s0 and s1:
## [{"kind": "manhole" | "gully", "s": metres, "d": metres across}].
## Mirrors the shader's cell rules; lane_count is the shader default (4).
static func hardware_near(s0: float, s1: float, hw: float, lane_count := 4.0) -> Array:
	var out := []
	var lane_w := 2.0 * hw / lane_count
	for c in range(floori(s0 / 22.0), floori(s1 / 22.0) + 1):
		if cell_hash(c, 6.1) < 0.5:
			var lane := floorf(cell_hash(c, 3.7) * lane_count)
			out.append({"kind": "manhole", "s": (c + 0.2 + 0.6 * cell_hash(c, 2.2)) * 22.0, "d": -hw + lane_w * (lane + 0.5)})
	for c in range(floori(s0 / 24.0), floori(s1 / 24.0) + 1):
		if cell_hash(c, 7.3) < 0.85:
			var side := -1.0 if cell_hash(c, 1.9) < 0.5 else 1.0
			out.append({"kind": "gully", "s": (c + 0.5) * 24.0, "d": side * (hw - 0.86)})
	return out.filter(func(h): return float(h.s) >= s0 and float(h.s) <= s1)


## Manholes and gullies cost a few ALU ops a pixel; low skips them.
func apply_quality() -> void:
	surface_mat.set_shader_parameter("detail", 1.0 if bool(Quality.p.get("road_detail", true)) else 0.0)
	if chunk_length <= 0.0:
		return
	var reach := float(DETAIL_RANGE.get(Quality.preset, DETAIL_RANGE.medium))
	for layer_name: String in ["RoadKerbs", "RoadsideBarriers"]:
		for mi: MeshInstance3D in layers.get(layer_name, []):
			mi.visibility_range_end = reach
			mi.visibility_range_end_margin = 0.0


## Every triangle of a layer (all its chunks), as Mesh.get_faces() gives them.
func layer_faces(layer_name: String) -> PackedVector3Array:
	var out := PackedVector3Array()
	for mi: MeshInstance3D in layers.get(layer_name, []):
		out.append_array(mi.mesh.get_faces())
	return out


func set_wet(w: float) -> void:
	surface_mat.set_shader_parameter("wetness", w)
	var wet := clampf(w, 0.0, 1.0)
	kerb_mat.roughness = lerpf(0.86, 0.67, wet)
	kerb_mat.albedo_color = Color.WHITE.darkened(wet * 0.12)
	skirt_mat.albedo_color = Color(0.46, 0.44, 0.40).darkened(wet * 0.16)
	skirt_mat.roughness = lerpf(0.95, 0.82, wet)
	if pavement_mat != null:
		pavement_mat.roughness = lerpf(0.91, 0.69, wet)
		pavement_mat.albedo_color = Color.WHITE.darkened(wet * 0.24)
	if barrier_mat != null:
		barrier_mat.roughness = lerpf(0.88, 0.7, wet)
		barrier_mat.albedo_color = Color.WHITE.darkened(wet * 0.1)


func _build_surface(track: RaceTrack, hw: float) -> void:
	var M := track.M
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Cross sections of 7 verts: shoulder, its middle, -hw, 0, hw, middle,
	# shoulder. Where the other pass runs alongside (Vlorë), that side runs on
	# to the middle of the joined road instead, and tucks 15 cm past it, 3 cm
	# down, under the other pass's half: one surface, no seam to see through.
	# UV2 tells the shader: x = side joined (-1 left, 1 right, 0), y = metres
	# from the centreline to the road's middle.
	var shoulder := KERB_W + 0.6
	var ring := 7
	for i in M + 1:
		var k := i % M
		var s := i * track.ds
		var p := Vector3(track.X[k], track.Y[k], track.Z[k])
		var nx := track.NX[k]
		var nz := track.NZ[k]
		var up := Vector3(track.TX[k], track.TY[k], track.TZ[k]).cross(Vector3(nx, 0.0, nz)).normalized()
		if up.y < 0.0:
			up = -up
		var side_joined := joined_side(track, k)
		var side_isle := isle_side(track, k) if side_joined == 0.0 else 0.0
		var mid := absf(track.JOIN[k]) if side_joined != 0.0 else hw + shoulder
		# The two passes meet half way between their centres' heights.
		var mid_dy := pair_rise(track, k * track.ds)
		var cols: Array[Vector3] = []   # across, rise, alpha
		for side: float in [-1.0, 1.0]:
			var pair: Array[Vector3]
			if side == side_joined:
				pair = [Vector3(side * (mid + 0.15), mid_dy - 0.03, 1.0), Vector3(side * mid, mid_dy, 1.0)]
			elif side == side_isle:
				# Toward a roundabout island: level asphalt, then the apron.
				pair = [Vector3(side * (hw + 0.8), -0.01, 1.0), Vector3(side * (hw + 0.4), 0.0, 1.0)]
			else:
				pair = [Vector3(side * (hw + shoulder), -0.02, 0.0), Vector3(side * (hw + shoulder * 0.5), -0.01, 0.5)]
			if side > 0.0:
				pair.reverse()
				cols.append_array([Vector3(-hw, 0.0, 1.0), Vector3(0.0, 0.0, 1.0), Vector3(hw, 0.0, 1.0)])
			cols.append_array(pair)
		for col in cols:
			st.set_normal(up)
			st.set_uv(Vector2(col.x, s))
			# Island side: no edge line or gutter, and no centre line (far y).
			st.set_uv2(Vector2(side_joined, mid) if side_isle == 0.0 else Vector2(side_isle, 1000.0))
			st.set_color(Color(1, 1, 1, col.z))
			st.add_vertex(p + Vector3(nx, 0.0, nz) * col.x + Vector3(0, col.y, 0))
	var tri_seg := PackedInt32Array()
	for i in M:
		if hidden_segment(track, i):
			continue
		var a := i * ring
		var b := (i + 1) * ring
		for xi in ring - 1:
			# clockwise = front face in Godot
			st.add_index(a + xi)
			st.add_index(b + xi)
			st.add_index(a + xi + 1)
			st.add_index(a + xi + 1)
			st.add_index(b + xi)
			st.add_index(b + xi + 1)
			tri_seg.append(i)
			tri_seg.append(i)
	st.generate_tangents()
	var lods := func(i0: int, i1: int) -> Dictionary: return _ring_lods(track, i0, i1, ring)
	_emit(track, "RoadSurface", st, tri_seg, surface_mat, lods)


## The lap's segments [i0, i1] of each chunk (all of it in one when unchunked).
static func chunk_ranges(track: RaceTrack) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if chunk_length <= 0.0:
		out.append(Vector2i(0, track.M - 1))
		return out
	var per := maxi(1, roundi(chunk_length / track.ds))
	var start := 0
	while start < track.M:
		var end := mini(start + per - 1, track.M - 1)
		# No sliver at the lap's end: fold a short remainder into the last chunk.
		if track.M - 1 - end < per / 3:
			end = track.M - 1
		out.append(Vector2i(start, end))
		start = end + 1
	return out


## One layer's lap-long geometry (`st`, indexed; `tri_seg`: each triangle's
## segment) as one mesh per chunk, children of a node named `layer_name`
## (unchunked: one MeshInstance3D of that name, as before). `lods` makes a
## chunk's coarser index buffers from the lap-long vertex numbering:
## func(i0, i1) -> {edge_length: PackedInt32Array}. Returns the meshes.
func _emit(track: RaceTrack, layer_name: String, st: SurfaceTool, tri_seg: PackedInt32Array, material: Material, lods := Callable()) -> Array[MeshInstance3D]:
	if chunk_length <= 0.0:
		return _instantiate(layer_name, [st.commit()], PackedStringArray([layer_name]), [], PackedInt32Array())
	var arrays := st.commit_to_arrays()
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var ranges := chunk_ranges(track)
	var chunk_of := PackedInt32Array()
	chunk_of.resize(track.M)
	for c in ranges.size():
		for i in range(ranges[c].x, ranges[c].y + 1):
			chunk_of[i] = c
	var tris: Array[PackedInt32Array] = []
	tris.resize(ranges.size())
	for c in ranges.size():
		tris[c] = PackedInt32Array()
	for t in tri_seg.size():
		var c := chunk_of[tri_seg[t]]
		tris[c].append(index[t * 3])
		tris[c].append(index[t * 3 + 1])
		tris[c].append(index[t * 3 + 2])
	var vertex_count := (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var remap := PackedInt32Array()
	remap.resize(vertex_count)
	remap.fill(-1)
	# Each chunk's coarsest level (lap-long numbering), for its group.
	var coarsest: Array[PackedInt32Array] = []
	var meshes: Array = []
	var names := PackedStringArray()
	var chunk_index := PackedInt32Array()
	for c in ranges.size():
		if tris[c].is_empty():
			continue
		var low := tris[c]
		var used := _used_sorted(tris[c], remap)
		var chunk_lods := {}
		if lods.is_valid():
			var full: Dictionary = lods.call(ranges[c].x, ranges[c].y)
			# Each level must be smaller than the one before (the renderer
			# requires it); a short chunk may not gain from merging.
			var smaller_than := tris[c].size()
			var keys := full.keys()
			keys.sort()
			for key: float in keys:
				if (full[key] as PackedInt32Array).size() >= smaller_than:
					continue
				smaller_than = (full[key] as PackedInt32Array).size()
				low = full[key]
				var mapped := PackedInt32Array()
				var ok := true
				for v in (full[key] as PackedInt32Array):
					if remap[v] < 0:
						ok = false
						break
					mapped.append(remap[v])
				if ok and not mapped.is_empty():
					chunk_lods[key] = mapped
		var sub := _sub_arrays(arrays, used)
		var local := PackedInt32Array()
		local.resize(tris[c].size())
		for k in tris[c].size():
			local[k] = remap[tris[c][k]]
		sub[Mesh.ARRAY_INDEX] = local
		for v in used:
			remap[v] = -1
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, sub, [], chunk_lods)
		meshes.append(mesh)
		names.append("Chunk%d" % c)
		chunk_index.append(c)
		coarsest.append(low)
	var group_meshes: Array = []
	var group_of := PackedInt32Array()
	group_of.resize(meshes.size())
	group_of.fill(-1)
	if hlod_group > 1 and layer_name in ["RoadSurface", "RoadShoulders"]:
		# hlod_group consecutive chunks' coarsest levels in one mesh.
		var g := 0
		while g * hlod_group < ranges.size():
			var tri := PackedInt32Array()
			var members := PackedInt32Array()
			for k in meshes.size():
				if chunk_index[k] / hlod_group == g:
					tri.append_array(coarsest[k])
					members.append(k)
			if not tri.is_empty():
				var used := _used_sorted(tri, remap)
				var sub := _sub_arrays(arrays, used)
				var local := PackedInt32Array()
				local.resize(tri.size())
				for k in tri.size():
					local[k] = remap[tri[k]]
				sub[Mesh.ARRAY_INDEX] = local
				for v in used:
					remap[v] = -1
				var mesh := ArrayMesh.new()
				mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, sub)
				for k in members:
					group_of[k] = group_meshes.size()
				group_meshes.append(mesh)
			g += 1
	return _instantiate(layer_name, meshes, names, group_meshes, group_of)


## The distinct vertices `tri` uses, ascending, numbered in `remap` by their
## place in that list (reset to -1 by the caller after use).
static func _used_sorted(tri: PackedInt32Array, remap: PackedInt32Array) -> PackedInt32Array:
	var used := PackedInt32Array()
	for v in tri:
		if remap[v] < 0:
			remap[v] = 0
			used.append(v)
	used.sort()
	for i in used.size():
		remap[used[i]] = i
	return used


## The vertex attributes of `arrays` at the `used` vertices, in that order.
## A chunk's vertices are a few contiguous runs of the lap's (one ring run
## for the surface, one per side for the others): copied a run at a time.
static func _sub_arrays(arrays: Array, used: PackedInt32Array) -> Array:
	var sub := []
	sub.resize(Mesh.ARRAY_MAX)
	var runs: Array[Vector2i] = []
	var k := 0
	while k < used.size():
		var j := k
		while j + 1 < used.size() and used[j + 1] == used[j] + 1:
			j += 1
		runs.append(Vector2i(used[k], used[j] + 1))
		k = j + 1
	for slot in Mesh.ARRAY_MAX:
		if slot == Mesh.ARRAY_INDEX or arrays[slot] == null:
			continue
		var src = arrays[slot]
		var width := 4 if slot == Mesh.ARRAY_TANGENT else 1
		var dst = src.slice(0, 0)
		for r in runs:
			dst.append_array(src.slice(r.x * width, r.y * width))
		sub[slot] = dst
	return sub


## The road surface's coarser levels for segments [i0, i1]: every `step`th
## cross section of the 7-vertex rings (the last one always kept), so the
## same vertices serve; groups holding a hidden segment keep full detail.
static func _ring_lods(track: RaceTrack, i0: int, i1: int, ring: int) -> Dictionary:
	var out := {}
	for step: int in SURFACE_LODS:
		var idx := PackedInt32Array()
		var a := i0
		while a <= i1:
			var b := mini(a + step, i1 + 1)
			var hidden := false
			for i in range(a, b):
				hidden = hidden or hidden_segment(track, i)
			var spans: Array[Vector2i] = []
			if hidden:
				for i in range(a, b):
					if not hidden_segment(track, i):
						spans.append(Vector2i(i, i + 1))
			else:
				spans.append(Vector2i(a, b))
			for span in spans:
				var ra := span.x * ring
				var rb := span.y * ring
				for xi in ring - 1:
					idx.append_array(PackedInt32Array([ra + xi, rb + xi, ra + xi + 1, ra + xi + 1, rb + xi, rb + xi + 1]))
			a = b
		out[float(SURFACE_LODS[step])] = idx
	return out


## A layer built of one quad per segment and slot (kerb faces, barrier
## panels, shoulder strips): records each quad so coarser levels can merge
## `step` consecutive segments into one quad from the first segment's start
## vertices to the last one's end vertices.
class QuadLayer:
	var st := SurfaceTool.new()
	var tri_seg := PackedInt32Array()
	var align := 1
	## Vector2i(side, slot) -> {segment: [v0, v1, v2, v3]} (lap-long numbering)
	var runs := {}
	## Per quad: which of its four vertices lie at the segment's start.
	var starts: Array[bool] = []
	var pattern := PackedInt32Array()

	func _init(p_starts: Array[bool], p_pattern_left: PackedInt32Array, p_align := 1) -> void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		starts = p_starts
		pattern = p_pattern_left
		align = p_align

	## Indices for the quad whose four vertices start at `base`; `flip` mirrors
	## the winding (the right-hand side).
	func add(seg: int, side: float, slot: int, base: int, flip: bool) -> void:
		var order := _order(flip)
		for k in order:
			st.add_index(base + k)
		tri_seg.append(seg)
		tri_seg.append(seg)
		var key := Vector2i(int(side), slot)
		if not runs.has(key):
			runs[key] = {}
		runs[key][seg] = PackedInt32Array([base, base + 1, base + 2, base + 3])

	func _order(flip: bool) -> PackedInt32Array:
		if not flip:
			return pattern
		return PackedInt32Array([pattern[0], pattern[2], pattern[1], pattern[3], pattern[5], pattern[4]])

	## Coarser levels for segments [i0, i1].
	func lods(i0: int, i1: int, levels: Dictionary) -> Dictionary:
		var out := {}
		for step: int in levels:
			var idx := PackedInt32Array()
			for key: Vector2i in runs:
				var segs: Dictionary = runs[key]
				var flip := key.x > 0
				var i := i0
				while i <= i1:
					if not segs.has(i):
						i += 1
						continue
					# A run of present segments, cut at multiples of `align`.
					var j := i
					while j + 1 <= i1 and segs.has(j + 1) and j + 1 - i < step and (align <= 1 or (j + 1) % align != 0):
						j += 1
					var first: PackedInt32Array = segs[i]
					var last: PackedInt32Array = segs[j]
					var quad := PackedInt32Array()
					for v in 4:
						quad.append(first[v] if starts[v] else last[v])
					for k in _order(flip):
						idx.append(quad[k])
					i = j + 1
			out[float(levels[step])] = idx
		return out


## -1 or 1: the side of sample k on which the other pass runs alongside as
## one road (no kerb, barrier or shoulder there); 0: none.
static func joined_side(track: RaceTrack, k: int) -> float:
	if track.PAIR.size() != track.M or track.PAIR[k] < 0:
		return 0.0
	return -1.0 if track.JOIN[k] < 0.0 else 1.0


## -1 or 1: the side of sample k facing a roundabout island; 0: none.
static func isle_side(track: RaceTrack, k: int) -> float:
	return track.ISLE[k] if track.ISLE.size() == track.M else 0.0


## Which side of each sample faces a split's island: within reach of a
## split, unpaired, with the other pass within ISLAND_GAP (far along the lap).
const ISLAND_GAP := 36.0

static func split_sides(track: RaceTrack) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(track.M)
	if track.splits.is_empty():
		return out
	for sp: Vector3 in track.splits:
		var near := PackedInt32Array()
		for k in track.M:
			if Vector2(track.X[k], track.Z[k]).distance_to(Vector2(sp.x, sp.y)) < sp.z + 140.0:
				near.append(k)
		for k in near:
			if track.PAIR.size() == track.M and track.PAIR[k] >= 0:
				continue
			var p := Vector2(track.X[k], track.Z[k])
			var best := -1
			var bd := ISLAND_GAP * ISLAND_GAP
			for j in near:
				var gap := absi(j - k)
				if mini(gap, track.M - gap) * track.ds < 80.0:
					continue
				var d := p.distance_squared_to(Vector2(track.X[j], track.Z[j]))
				if d < bd:
					bd = d
					best = j
			if best >= 0:
				var q := Vector2(track.X[best], track.Z[best])
				out[k] = 1.0 if (q - p).dot(Vector2(track.NX[k], track.NZ[k])) > 0.0 else -1.0
	return out


## True when the segment from sample i to the next is on a sprint's hidden
## turn (RaceTrack.HIDE): nothing of the road is drawn there.
static func hidden_segment(track: RaceTrack, i: int) -> bool:
	return track.HIDE.size() == track.M and (track.HIDE[i] == 1 or track.HIDE[(i + 1) % track.M] == 1)


## True when the segment from sample i to the next runs along a city street.
func on_street(track: RaceTrack, i: int) -> bool:
	return street.size() == track.M and street[i] == 1 and street[(i + 1) % track.M] == 1


## True when the segment from sample i to the next is open on `side`: the
## other pass joins there, or it faces a roundabout island.
static func open_side(track: RaceTrack, i: int, side: float) -> bool:
	for k: int in [i, (i + 1) % track.M]:
		if joined_side(track, k) == side or isle_side(track, k) == side:
			return true
	return false


## Asphalt from each roundabout island's kerb out under the road around it,
## so the road runs round a circle with nothing but the kerb at its edge.
## Built with the road's own material, 2.5 cm under its surface.
func add_island_aprons(track: RaceTrack) -> void:
	if track.islands.is_empty():
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bins := 240
	for isle: Vector3 in track.islands:
		var c := Vector2(isle.x, isle.y)
		var r := isle.z
		var reach := PackedFloat32Array()
		for k in bins + 1:
			reach.append(apron_reach(track, c, r, TAU * k / bins))
		# Far from the road's frame: no lane marks, no edge or centre line.
		var off := Vector2(4000.0 - c.x, track.L * 0.5 - c.y)
		for k in bins:
			var a := TAU * k / bins
			var b := TAU * (k + 1) / bins
			var ua := Vector2(cos(a), sin(a))
			var ub := Vector2(cos(b), sin(b))
			var rings := [r, (r + minf(reach[k], reach[k + 1])) * 0.5]
			for ring_i in 2:
				var r0: float = rings[ring_i]
				var a1: float = rings[1] if ring_i == 0 else reach[k]
				var b1: float = rings[1] if ring_i == 0 else reach[k + 1]
				var quad := [c + ua * r0, c + ua * a1, c + ub * b1, c + ub * r0]
				for index in [0, 1, 2, 0, 2, 3]:
					var q: Vector2 = quad[index]
					st.set_normal(Vector3.UP)
					st.set_uv(q + off)
					st.set_uv2(Vector2(1.0, 0.0))
					st.set_color(Color(1, 1, 1, 1))
					st.add_vertex(Vector3(q.x, _apron_height(track, q, isle) - 0.025, q.y))
	st.generate_tangents()
	var apron := MeshInstance3D.new()
	apron.name = "RoundaboutAprons"
	apron.mesh = st.commit()
	apron.material_override = surface_mat
	apron.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(apron)


## Metres from an island's centre, along `angle`, to just under the road
## around it: a carriageway, or the joined middle where the passes meet (the
## gores between them). The island's radius (no apron) where nothing is hit.
static func apron_reach(track: RaceTrack, centre: Vector2, radius: float, angle: float) -> float:
	var u := Vector2(cos(angle), sin(angle))
	var t := radius
	while t < 85.0:
		var q := centre + u * t
		var n := track.nearest(q.x, q.y, track.half_w + 8.0)
		if n >= 0:
			var off := (q - Vector2(track.X[n], track.Z[n])).dot(Vector2(track.NX[n], track.NZ[n]))
			var along := absf((q - Vector2(track.X[n], track.Z[n])).dot(Vector2(-track.NZ[n], track.NX[n])))
			if along < track.ds * 1.5:
				if absf(off) < track.half_w:
					return t + 0.6
				if track.PAIR.size() == track.M and track.PAIR[n] >= 0 and absf(off - track.JOIN[n]) < absf(track.JOIN[n]) - track.half_w + 0.2:
					return t + 0.6
		t += 0.75
	return radius


static func _apron_height(track: RaceTrack, q: Vector2, isle: Vector3) -> float:
	var n := track.nearest(q.x, q.y, 40.0)
	if n < 0:
		n = track.nearest(isle.x, isle.y, 120.0)
	return track.Y[n] if n >= 0 else 0.0


func _build_kerbs(track: RaceTrack, hw: float) -> void:
	var M := track.M
	# Quad vertices a, b (segment start), c, d (end); kerb colours change
	# every three segments, so merged levels stay within a colour block.
	var layer := QuadLayer.new([true, true, false, false] as Array[bool], PackedInt32Array([0, 1, 2, 0, 2, 3]), 3)
	var st := layer.st
	var idx := 0
	for side: float in [-1.0, 1.0]:
		for i in M:
			if open_side(track, i, side) or on_street(track, i) or hidden_segment(track, i) or split_side[i] == side or split_side[(i + 1) % track.M] == side:
				continue
			var k0 := i
			var k1 := (i + 1) % M
			var seg_col := KERB_RED if (i / 3) % 2 == 0 else KERB_WHITE
			if _showcase:
				var at := Showcase.forward_s(track, (i + 0.5) * track.ds, _reverse)
				var blend := smoothstep(0.0, 7.0, minf(at, Showcase.LENGTH - at))
				seg_col = seg_col.lerp(Color(0.66, 0.64, 0.60), blend)
			seg_col = seg_col.darkened(0.04 + 0.035 * (1.0 + sin(i * 0.37)))
			var pts: Array[Vector3] = []
			for k: int in [k0, k1]:
				var p := Vector3(track.X[k], track.Y[k], track.Z[k])
				var n := Vector3(track.NX[k], 0.0, track.NZ[k]) * side
				pts.append(p + n * hw)                                  # inner bottom
				pts.append(p + n * hw + Vector3(0, KERB_H, 0))         # inner top
				pts.append(p + n * (hw + KERB_W) + Vector3(0, KERB_H, 0))  # outer top
				pts.append(p + n * (hw + KERB_W) + Vector3(0, -0.05, 0))   # outer bottom
			# quads between cross sections 0..3 and 4..7
			for q in 3:
				var a := pts[q]
				var b := pts[q + 1]
				var c := pts[q + 5]
				var d := pts[q + 4]
				var nrm := (b - a).cross(d - a).normalized()
				if side > 0.0:
					nrm = -nrm
				for v in [a, b, c, d]:
					st.set_normal(nrm)
					st.set_color(seg_col)
					st.add_vertex(v)
				layer.add(i, side, q, idx, side > 0.0)
				idx += 4
	_emit(track, "RoadKerbs", st, layer.tri_seg, kerb_mat, func(i0: int, i1: int) -> Dictionary: return layer.lods(i0, i1, QUAD_LODS))


func _build_edge_barriers(track: RaceTrack, hw: float) -> void:
	# Low solid panels follow the existing road edge. They are visual only: the
	# simulation retains its existing collision boundary and handling.
	# Panel corners: bottom start, bottom end, top end, top start.
	var layer := QuadLayer.new([true, false, false, true] as Array[bool], PackedInt32Array([0, 1, 2, 0, 2, 3]))
	var st := layer.st
	var idx := 0
	for side: float in [-1.0, 1.0]:
		for i in track.M:
			if open_side(track, i, side) or on_street(track, i) or hidden_segment(track, i) or split_side[i] == side or split_side[(i + 1) % track.M] == side:
				continue
			var j := (i + 1) % track.M
			var color := KERB_RED if int(i * track.ds / 8.0) % 2 == 0 else KERB_WHITE
			if _showcase:
				var at := Showcase.forward_s(track, (i + 0.5) * track.ds, _reverse)
				var blend := smoothstep(0.0, 7.0, minf(at, Showcase.LENGTH - at))
				var guard := Color(0.59, 0.54, 0.49) if int(at / 8.0) % 2 == 0 else Color(0.76, 0.73, 0.67)
				color = color.lerp(guard, blend * 0.90)
			var a := Vector3(track.X[i], track.Y[i], track.Z[i]) + Vector3(track.NX[i], 0.0, track.NZ[i]) * side * (hw + KERB_W)
			var b := Vector3(track.X[j], track.Y[j], track.Z[j]) + Vector3(track.NX[j], 0.0, track.NZ[j]) * side * (hw + KERB_W)
			var normal := Vector3(track.NX[i], 0.0, track.NZ[i]) * -side
			for corner: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]:
				var point := a.lerp(b, corner.x) + Vector3.UP * (corner.y * BARRIER_H)
				st.set_uv(Vector2((i + corner.x) * track.ds / 4.0, corner.y))
				st.set_color(color.darkened(0.18 if point.y < a.y + BARRIER_H * 0.5 else 0.0))
				st.set_normal(normal)
				st.add_vertex(point)
			# Double-sided material: one winding for both sides.
			layer.add(i, side, 0, idx, false)
			idx += 4
	_emit(track, "RoadsideBarriers", st, layer.tri_seg, barrier_mat, func(i0: int, i1: int) -> Dictionary: return layer.lods(i0, i1, QUAD_LODS))


static func _make_barrier_mat() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.8
	mat.albedo_texture = preload("res://assets/textures/barrier_concrete.png")
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


func _layer_material(layer_name: String) -> Material:
	match layer_name:
		"RoadSurface":
			return surface_mat
		"RoadKerbs":
			return kerb_mat
		"RoadsideBarriers":
			return barrier_mat
	return skirt_mat


## Where this road's built layers are cached: keyed on its track (data,
## direction, script), the terrain its shoulders reach down to, the street
## stretches, these settings and this script.
func _cache_path(track: RaceTrack, hw: float, reverse: bool) -> String:
	var dir := "res://assets/cities/%s/" % track.id
	var parts := [CACHE_VERSION, chunk_length, hlod_group, hw, reverse, track.M, snappedf(track.L, 0.001),
		Engine.get_version_info().string, _source_md5(get_script()), _source_md5(track.get_script()),
		street.hex_encode().md5_text(), _terrain_height.is_valid()]
	if _terrain_height.is_valid():
		var owner_obj := _terrain_height.get_object()
		parts.append(_terrain_height.get_method())
		parts.append(_source_md5(owner_obj.get_script()) if owner_obj != null else "")
	for f in ["track.json", "terrain.json", "terrain_near.bin", "water_near.bin", "boulevard.json"]:
		if FileAccess.file_exists(dir + f):
			parts.append(FileAccess.get_md5(dir + f))
	return "%s/%s_%s.res" % [CACHE_DIR, track.id, str(parts).md5_text().substr(0, 16)]


static func _source_md5(script: Script) -> String:
	if script == null:
		return ""
	if script.source_code != "":
		return script.source_code.md5_text()
	return FileAccess.get_md5(script.resource_path.get_basename() + ".gdc")


func _load_cache(track: RaceTrack, hw: float, reverse: bool) -> bool:
	from_cache = false
	if not use_cache or track.id == "":
		return false
	var path := _cache_path(track, hw, reverse)
	if not FileAccess.file_exists(path):
		return false
	var res := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	if res == null or not res.has_meta("layers"):
		return false
	var saved: Dictionary = res.get_meta("layers")
	for layer_name: String in LAYERS:
		if not saved.has(layer_name):
			return false
	for layer_name: String in LAYERS:
		var entry: Dictionary = saved[layer_name]
		_instantiate(layer_name, entry.chunks, entry.names, entry.groups, entry.group_of)
	from_cache = true
	var f := FileAccess.open(path, FileAccess.READ_WRITE)
	if f != null:
		f.close()
	return true


func _save_cache(track: RaceTrack, hw: float, reverse: bool) -> void:
	if not use_cache or track.id == "":
		return
	DirAccess.make_dir_recursive_absolute(CACHE_DIR)
	var saved := {}
	for layer_name: String in LAYERS:
		var meshes: Array[Mesh] = []
		var names := PackedStringArray()
		var group_of := PackedInt32Array()
		var group_list: Array = groups.get(layer_name, [])
		var group_meshes: Array[Mesh] = []
		for g: MeshInstance3D in group_list:
			group_meshes.append(g.mesh)
		for mi: MeshInstance3D in layers[layer_name]:
			meshes.append(mi.mesh)
			names.append(mi.name)
			var parent := mi.get_node_or_null(mi.visibility_parent) if mi.visibility_parent != NodePath() else null
			group_of.append(group_list.find(parent) if parent != null else -1)
		saved[layer_name] = {"chunks": meshes, "names": names, "groups": group_meshes, "group_of": group_of}
	var res := Resource.new()
	res.set_meta("layers", saved)
	var path := _cache_path(track, hw, reverse)
	# Both directions of a few cities: the least recently raced go first.
	var kept := []
	for name in DirAccess.get_files_at(CACHE_DIR):
		var full := CACHE_DIR + "/" + name
		if full != path:
			kept.append([FileAccess.get_modified_time(full), full])
	kept.sort()
	while kept.size() >= CACHE_KEEP:
		DirAccess.remove_absolute(kept.pop_front()[1])
	ResourceSaver.save(res, path)


## One layer's nodes from its meshes: a MeshInstance3D named `layer_name`
## when unchunked, else a node of that name holding Chunk<i> (and Group<j>,
## drawn in their place beyond hlod_group * chunk_length metres).
func _instantiate(layer_name: String, meshes: Array, names: PackedStringArray, group_meshes: Array, group_of: PackedInt32Array) -> Array[MeshInstance3D]:
	var material := _layer_material(layer_name)
	var out: Array[MeshInstance3D] = []
	if chunk_length <= 0.0:
		var mi := MeshInstance3D.new()
		mi.name = layer_name
		mi.mesh = meshes[0]
		mi.material_override = material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		out.append(mi)
		layers[layer_name] = out
		return out
	var holder := Node3D.new()
	holder.name = layer_name
	add_child(holder)
	for i in meshes.size():
		var mi := MeshInstance3D.new()
		mi.name = names[i]
		mi.mesh = meshes[i]
		mi.material_override = material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(mi)
		out.append(mi)
	var group_nodes: Array[MeshInstance3D] = []
	for j in group_meshes.size():
		var group := MeshInstance3D.new()
		group.name = "Group%d" % j
		group.mesh = group_meshes[j]
		group.material_override = material
		group.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		group.visibility_range_begin = hlod_group * chunk_length
		holder.add_child(group)
		group_nodes.append(group)
	for i in out.size():
		if i < group_of.size() and group_of[i] >= 0:
			out[i].visibility_parent = out[i].get_path_to(group_nodes[group_of[i]])
	layers[layer_name] = out
	if not group_nodes.is_empty():
		groups[layer_name] = group_nodes
	return out


func _build_skirt(track: RaceTrack, hw: float) -> void:
	# a sloped shoulder that drops to terrain level so the road never floats
	var M := track.M
	var outer := hw + KERB_W + 0.6
	# Strip vertices: inner and outer at the segment's start, outer and inner at its end.
	var layer := QuadLayer.new([true, true, false, false] as Array[bool], PackedInt32Array([0, 1, 2, 0, 2, 3]))
	var st := layer.st
	var idx := 0
	for side: float in [-1.0, 1.0]:
		for i in M:
			if open_side(track, i, side) or on_street(track, i) or hidden_segment(track, i) or split_side[i] == side or split_side[(i + 1) % track.M] == side:
				continue
			var k0 := i
			var k1 := (i + 1) % M
			var pts: Array[Vector3] = []
			for k: int in [k0, k1]:
				var p := Vector3(track.X[k], track.Y[k], track.Z[k])
				var n := Vector3(track.NX[k], 0.0, track.NZ[k]) * side
				pts.append(p + n * outer + Vector3(0, -0.02, 0))
				var edge := p + n * (outer + SKIRT)
				edge.y = float(_terrain_height.call(edge.x, edge.z)) + 0.015 if _terrain_height.is_valid() else p.y - 2.2
				pts.append(edge)
			var a := pts[0]
			var b := pts[1]
			var c := pts[3]
			var d := pts[2]
			var nrm := (b - a).cross(d - a).normalized()
			if side > 0.0:
				nrm = -nrm
			if nrm.y < 0.0:
				nrm = -nrm
			for v in [a, b, c, d]:
				st.set_normal(nrm)
				st.set_uv(Vector2(v.x, v.z) * 0.25)
				st.add_vertex(v)
			layer.add(i, side, 0, idx, side > 0.0)
			idx += 4
	_emit(track, "RoadShoulders", st, layer.tri_seg, skirt_mat, func(i0: int, i1: int) -> Dictionary: return layer.lods(i0, i1, QUAD_LODS))


func _build_showcase_pavement(track: RaceTrack, hw: float) -> void:
	var st := LandmarkKit.begin()
	var steps := ceili(Showcase.LENGTH / track.ds)
	var direction := -1.0 if _reverse else 1.0
	var outer := hw + KERB_W
	for side: float in [-1.0, 1.0]:
		var previous: Array[Vector3] = []
		for i in steps + 1:
			var at := Showcase.LENGTH * i / steps
			var progress := smoothstep(0.0, 10.0, minf(at, Showcase.LENGTH - at))
			var ramp := smoothstep(1.0, 4.7, Showcase.crossing_distance(at))
			var s := at * direction
			var outer_point := track.pos(s, side * (outer + 0.55 + 2.25 * progress))
			var ground := float(_terrain_height.call(outer_point.x, outer_point.z)) if _terrain_height.is_valid() else outer_point.y - 0.06
			var edge := track.pos(s, side * (outer + 0.04)) + Vector3.UP * lerpf(0.04, KERB_H - 0.015, ramp)
			# Bury the outside edge into the existing shoulder, allowing the
			# sidewalk to follow its crossfall without moving terrain or the road.
			outer_point.y = lerpf(edge.y, maxf(outer_point.y + 0.035, ground - 0.03), progress)
			var seam := edge.lerp(outer_point, 0.80)
			var row: Array[Vector3] = [edge, seam, outer_point]
			if not previous.is_empty():
				var slab := Color(0.76, 0.73, 0.66).darkened(0.065 * (0.5 + 0.5 * sin(i * 7.01)))
				LandmarkKit.quad_facing(st, previous[0], row[0], row[1], previous[1], slab, Vector3.UP)
				LandmarkKit.quad_facing(st, previous[1], row[1], row[2], previous[2], slab.darkened(0.12), Vector3.UP)
			previous = row
	pavement_mat = LandmarkKit.material(0.91)
	pavement_mat.albedo_texture = preload("res://assets/textures/cobble_diff.jpg")
	pavement_mat.uv1_triplanar = true
	pavement_mat.uv1_scale = Vector3.ONE * 0.89
	var pavement := LandmarkKit.mesh_node(st, pavement_mat, "TiranaShowcasePavement", 650.0)
	pavement.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(pavement)
