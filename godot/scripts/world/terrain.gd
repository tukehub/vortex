class_name Terrain
extends Node3D
## Heightmap terrain from the pipeline's near/far float32 grids.
## Near grid (15 m cells, 9 km) is split into chunks with 2 LODs; the far
## grid (90 m cells, 48 km, every other vertex) rings it for the horizon, in
## tiles of far_tile_cells cells, each with coarser levels, so the renderer
## culls what is behind the camera or past its far plane (6 km) and draws the
## rest at the detail its distance needs. As one mesh it was drawn whole, at
## full detail, in every pass (reflection probe faces included).
## Shading is a 4-channel splat (R road, G vegetation, B water, A urban).

signal wetness_changed(wet: float)

const CHUNK := 40                 # near-grid cells per chunk edge (600 m)
const SHADER := preload("res://shaders/terrain.gdshader")
const DETAIL := preload("res://scripts/world/terrain_detail.gd")

var detail := DETAIL.new()
var detail_chunks: Array[MeshInstance3D] = []

var near := {}
var far := {}
var near_h: PackedFloat32Array
var far_h: PackedFloat32Array
var sea_level := -50.0
var mat: ShaderMaterial
var chunks: Array[MeshInstance3D] = []
var chunk_pos: PackedVector2Array = []
var far_mesh: MeshInstance3D
## The far ring's tiles (far_mesh is the first; all of it when untiled).
var far_tiles: Array[MeshInstance3D] = []
## Far-grid cells per tile edge (90 m each; 0: one mesh, as before).
## tests/world_benchmark sweeps it (FAR_TILE).
static var far_tile_cells := 48
## The built meshes (near chunks, hillside patches, far tiles) are saved under
## CACHE_DIR after a city's first load and read back on the next: building
## them in script is most of the terrain's load time, reading them a few
## hundredths of it. Keyed on the city's terrain data, these settings, the
## engine and this script; the CACHE_KEEP most recently raced cities kept.
static var use_cache := true
const CACHE_DIR := "user://cache/terrain"
const CACHE_VERSION := 1
const CACHE_KEEP := 3
## Whether this load came from the cache (load time reports).
var from_cache := false
## HLOD for the near grid: each 2x2 block of chunks is also one mesh of their
## coarse level (every 4th vertex, the 15 m perimeter kept so no crack opens
## against a finer neighbour), drawn in the four's place beyond
## NEAR_HLOD_BEGIN metres from its centre, where all four would draw that
## level anyway (LOD1 switches by 900 m on every preset). A quarter of the
## distant terrain's draw calls. Chunks a river runs through stay as they are.
static var near_hlod := true
const NEAR_HLOD_BEGIN := 1800.0
var near_groups: Array[MeshInstance3D] = []
var lana_enabled := false
## A sea or lake (tools/pipeline/water.py baked water_near.bin): open water is
## a separate surface (Sea) at water_surface, never above any land or road.
var has_water := false
var water_surface := -50.0
var water_span := 320.0
var beach_span := 60.0
## Per near cell, a signed shore distance (see water.py): 128..255 water,
## 0..127 land. Also handed to the terrain and sea shaders as `shore_tex`.
var water_mask := PackedByteArray()
var shore_tex: ImageTexture
## Seabed depth under the surface, and the least height land keeps above it.
const SEABED_DROP := 3.0
const LAND_CLEARANCE := 0.25


func load_city(city_id: String, splat: Texture2D) -> void:
	var dir := "res://assets/cities/%s/" % city_id
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "terrain.json"))
	near = meta.near
	far = meta.far
	sea_level = float(meta.get("sea_level", -50.0))
	lana_enabled = city_id == "tirane"
	near_h = FileAccess.get_file_as_bytes(dir + "terrain_near.bin").to_float32_array()
	far_h = FileAccess.get_file_as_bytes(dir + "terrain_far.bin").to_float32_array()
	var water: Dictionary = meta.get("water", {})
	if not water.is_empty() and FileAccess.file_exists(dir + "water_near.bin"):
		water_mask = FileAccess.get_file_as_bytes(dir + "water_near.bin")
		has_water = water_mask.size() == int(near.n) * int(near.n)
	if has_water:
		water_surface = float(water.surface)
		water_span = float(water.get("span", water_span))
		beach_span = float(water.get("beach", beach_span))
		_carve_water()
		var n := int(near.n)
		shore_tex = ImageTexture.create_from_image(Image.create_from_data(n, n, false, Image.FORMAT_R8, water_mask))
	_full_detail_chunks(dir)
	mat = ShaderMaterial.new()
	mat.shader = SHADER
	if city_id == "vlore":
		mat.set_shader_parameter("coastal_ground", true)
		mat.set_shader_parameter("ground_macro", load(dir + "ground_macro.png"))
		detail.load_bake(dir, near, near_h)
		mat.set_shader_parameter("ground_layers", load(dir + "ground_layers.jpg"))
		mat.set_shader_parameter("ground_layers_pbr", load(dir + "ground_layers_pbr.webp"))
		mat.set_shader_parameter("tex_limestone_arm", load("res://assets/textures/limestone_arm.jpg"))
	mat.set_shader_parameter("splat", splat)
	mat.set_shader_parameter("two_scale", Quality.preset != "low" and Quality.pressure_stage < 2)
	Quality.budget_changed.connect(_apply_budget)
	mat.set_shader_parameter("splat_span", float(meta.splat.span))
	if city_id == "vlore":
		mat.set_shader_parameter("tex_rock", load("res://assets/textures/limestone_diff.jpg"))
		mat.set_shader_parameter("tex_rock_n", load("res://assets/textures/limestone_nor.jpg"))
	else:
		mat.set_shader_parameter("tex_grass", load("res://assets/textures/grass_diff.jpg"))
		mat.set_shader_parameter("tex_grass_n", load("res://assets/textures/grass_nor.jpg"))
		mat.set_shader_parameter("tex_rock", load("res://assets/textures/rock_diff.jpg"))
		mat.set_shader_parameter("tex_rock_n", load("res://assets/textures/rock_nor.jpg"))
	mat.set_shader_parameter("tex_urban", load("res://assets/textures/concrete_diff.jpg"))
	if city_id != "vlore":
		mat.set_shader_parameter("tex_urban_n", load("res://assets/textures/concrete_nor.jpg"))
	mat.set_shader_parameter("tex_road", load("res://assets/textures/asphalt_diff.jpg"))
	if has_water:
		mat.set_shader_parameter("tex_sand", load("res://assets/textures/sand_diff.jpg"))
		mat.set_shader_parameter("tex_sand_n", load("res://assets/textures/sand_nor.jpg"))
		mat.set_shader_parameter("tex_sand_arm", load("res://assets/textures/sand_arm.jpg"))
	if city_id == "tirane":
		# The central square is a paved public space.  Blend it into the terrain
		# rather than placing another mesh above the race road.
		mat.set_shader_parameter("skanderbeg_square", true)
	mat.set_shader_parameter("sea_level", sea_level)
	mat.set_shader_parameter("sea_surface", has_water)
	mat.set_shader_parameter("water_surface", water_surface)
	if has_water:
		mat.set_shader_parameter("shore_tex", shore_tex)
		mat.set_shader_parameter("shore_origin", Vector2(float(near.x0), float(near.z0)))
		mat.set_shader_parameter("shore_size", float(near.cell) * (int(near.n) - 1))
		mat.set_shader_parameter("beach_span", beach_span)
	if not _load_cache(dir, city_id):
		_build_near()
		for g: Array in _build_near_groups():
			_add_near_group(g[0], g[1], g[2])
		_build_detail()
		_build_far()
		_save_cache(dir, city_id)
	if lana_enabled:
		var river := LanaRiver.new()
		add_child(river)
		river.build(self)


## Open water drops to a seabed under the surface; land (a rare DEM pit
## included) stays at least LAND_CLEARANCE above it. The far grid only needs
## its open sea below the surface: it is drawn 2.5 m lower already.
func _carve_water() -> void:
	var bed := water_surface - SEABED_DROP
	var floor_h := water_surface + LAND_CLEARANCE
	for i in near_h.size():
		near_h[i] = minf(near_h[i], bed) if water_mask[i] >= 128 else maxf(near_h[i], floor_h)
	var far_wet := sea_level - 0.1
	for i in far_h.size():
		if far_h[i] < far_wet:
			far_h[i] = minf(far_h[i], bed)


## True over open water of the near grid.
func is_water(x: float, z: float) -> bool:
	if not has_water:
		return false
	var n := int(near.n)
	var ix := roundi((x - float(near.x0)) / float(near.cell))
	var iz := roundi((z - float(near.z0)) / float(near.cell))
	return ix >= 0 and iz >= 0 and ix < n and iz < n and water_mask[iz * n + ix] >= 128


func set_env(wet: float, snow: float, night: float) -> void:
	mat.set_shader_parameter("wetness", wet)
	wetness_changed.emit(wet)
	mat.set_shader_parameter("snow", snow)
	mat.set_shader_parameter("night", night)


func _terrain_lod_bias() -> float:
	return 2.0 if Quality.preset == "high" else (1.0 if Quality.preset == "medium" else 0.55)


func _apply_budget() -> void:
	for chunk in chunks:
		chunk.lod_bias = _terrain_lod_bias()
	if far_tile_cells > 0:
		for tile in far_tiles:
			tile.lod_bias = _terrain_lod_bias()
	for chunk in detail_chunks:
		chunk.lod_bias = _detail_lod_bias()
	mat.set_shader_parameter("two_scale", Quality.preset != "low" and Quality.pressure_stage < 2)


func _detail_lod_bias() -> float:
	return _terrain_lod_bias() / (1.0 + .32 * Quality.pressure_stage)


## Props on a detailed hill sample the exact full-resolution mesh triangles.
func height_at(x: float, z: float) -> float:
	var refined := detail.height_at(x, z)
	return base_height_at(x, z) if is_nan(refined) else refined


## Match the fine or base triangles, for objects that must contact the
## rendered ground even where adjacent corners have different heights.
func surface_height_at(x: float, z: float) -> float:
	var refined := detail.height_at(x, z)
	if not is_nan(refined):
		return refined
	var h := _sample(near, near_h, x, z, true)
	return base_height_at(x, z) if is_nan(h) else h


## Keep the original bilinear sample for road shoulders and track-side geometry.
func base_height_at(x: float, z: float) -> float:
	var h := _sample(near, near_h, x, z)
	if is_nan(h):
		h = _sample(far, far_h, x, z)
	return h if not is_nan(h) else 0.0


func _sample(g: Dictionary, h: PackedFloat32Array, x: float, z: float, triangular := false) -> float:
	var n := int(g.n)
	var cell := float(g.cell)
	var fx := (x - float(g.x0)) / cell
	var fz := (z - float(g.z0)) / cell
	if fx < 0.0 or fz < 0.0 or fx >= n - 1 or fz >= n - 1:
		return NAN
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var h00 := h[iz * n + ix]
	var h10 := h[iz * n + ix + 1]
	var h01 := h[(iz + 1) * n + ix]
	var h11 := h[(iz + 1) * n + ix + 1]
	if triangular:
		return h00 + tx*(h10-h00) + tz*(h01-h00) + maxf(tx+tz-1.0, 0.0)*(h11-h10-h01+h00)
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)


## `cells` across (x) and `cells_z` down (z; -1: square), every `step`th vertex.
func _grid_mesh(g: Dictionary, h: PackedFloat32Array, cx0: int, cz0: int, cells: int, step: int, hole := Rect2(), origin := Vector3.ZERO, chunk_lods := {}, cuts := {}, cells_z := -1) -> ArrayMesh:
	var n := int(g.n)
	var cell := float(g.cell)
	var x0 := float(g.x0)
	var z0 := float(g.z0)
	var m := cells / step + 1
	var mz := (cells if cells_z < 0 else cells_z) / step + 1
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	verts.resize(m * mz)
	norms.resize(m * mz)
	uvs.resize(m * mz)
	for j in mz:
		var gz := mini(cz0 + j * step, n - 1)
		for i in m:
			var gx := mini(cx0 + i * step, n - 1)
			var y := h[gz * n + gx]
			var px := x0 + gx * cell
			var pz := z0 + gz * cell
			if lana_enabled and px >= 270.0 and px <= 680.0 and pz >= 105.0 and pz <= 390.0 and g == near:
				y -= LanaRiver.channel_depth(px, pz)
			verts[j * m + i] = Vector3(px, y, pz) - origin
			# central differences for the normal
			var xl := h[gz * n + maxi(gx - step, 0)]
			var xr := h[gz * n + mini(gx + step, n - 1)]
			var zu := h[maxi(gz - step, 0) * n + gx]
			var zd := h[mini(gz + step, n - 1) * n + gx]
			var d := 2.0 * cell * step
			norms[j * m + i] = Vector3(-(xr - xl) / d, 1.0, -(zd - zu) / d).normalized()
			uvs[j * m + i] = Vector2(px, pz)
	var idx := PackedInt32Array()
	idx.resize((m - 1) * (mz - 1) * 6)
	var k := 0
	for j in mz - 1:
		for i in m - 1:
			var a := j * m + i
			if not cuts.is_empty() and _cut_cell(cuts, i, j):
				continue
			if hole.has_area():
				# skip quads fully inside `hole` (xz); straddling quads stay as overlap
				var lo := verts[a] + origin
				var hi := verts[a + m + 1] + origin
				if hole.has_point(Vector2(lo.x, lo.z)) and hole.has_point(Vector2(hi.x, hi.z)):
					continue
			# Godot front faces are clockwise
			idx[k] = a; idx[k + 1] = a + 1; idx[k + 2] = a + m
			idx[k + 3] = a + 1; idx[k + 4] = a + m + 1; idx[k + 5] = a + m
			k += 6
	idx.resize(k)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], chunk_lods)
	return mesh


## Largest height difference (metres) between the far grid and its coarser
## level of `stride` far cells across tile (tx, tz) of `cells` cells: the
## level's geometric error.
func _far_lod_error(tx: int, tz: int, cells: int, stride: int) -> float:
	var n := int(far.n)
	var worst := 0.0
	for z0 in range(tz, tz + cells, stride):
		for x0 in range(tx, tx + cells, stride):
			var x1 := mini(x0 + stride, n - 1)
			var z1 := mini(z0 + stride, n - 1)
			var h00 := far_h[z0 * n + x0]
			var h10 := far_h[z0 * n + x1]
			var h01 := far_h[z1 * n + x0]
			var h11 := far_h[z1 * n + x1]
			for z in range(z0, z1 + 1, 2):
				for x in range(x0, x1 + 1, 2):
					var u := float(x - x0) / maxf(x1 - x0, 1)
					var v := float(z - z0) / maxf(z1 - z0, 1)
					var flat := lerpf(lerpf(h00, h10, u), lerpf(h01, h11, u), v)
					worst = maxf(worst, absf(far_h[mini(z, n - 1) * n + mini(x, n - 1)] - flat))
	return worst


## A cut occupies whole groups of eight base cells within a 600 m chunk.
static func _cut_cell(cuts: Dictionary, x: int, z: int) -> bool:
	return cuts.has(Vector2i(x / DETAIL.BASE_CELLS, z / DETAIL.BASE_CELLS)) and x >= 0 and z >= 0


## Preserve the fine perimeter at each LOD. For a hole in the base terrain,
## also keep every 15 m edge vertex along the adjacent coarse block.
static func _lod_indices(cells: int, step: int, cuts := {}) -> PackedInt32Array:
	var indices := PackedInt32Array()
	var stride := cells + 1
	for z in range(0, cells, step):
		for x in range(0, cells, step):
			if not cuts.is_empty() and _cut_cell(cuts, x, z):
				continue
			var a := z * stride + x
			var b := a + step
			var c := b + step * stride
			var d := a + step * stride
			var top := z == 0 or _cut_cell(cuts, x, z-step)
			var right := x + step == cells or _cut_cell(cuts, x+step, z)
			var bottom := z + step == cells or _cut_cell(cuts, x, z+step)
			var left := x == 0 or _cut_cell(cuts, x-step, z)
			if step == 1 or not (top or right or bottom or left):
				indices.append_array(PackedInt32Array([a, b, d, b, c, d]))
				continue
			var rim := PackedInt32Array()
			for i in range(0, step, 1 if top else step):
				rim.append(a + i)
			for i in range(0, step, 1 if right else step):
				rim.append(b + i * stride)
			for i in range(0, step, 1 if bottom else step):
				rim.append(c - i)
			for i in range(0, step, 1 if left else step):
				rim.append(d - i * stride)
			for i in rim.size():
				indices.append_array(PackedInt32Array([a + (step / 2) * (stride + 1), rim[i], rim[(i + 1) % rim.size()]]))
	return indices


## Near-grid chunks a river (river.json) runs through keep their full
## 15 m detail at every distance.
var _full_detail := {}


func _full_detail_chunks(dir: String) -> void:
	_full_detail.clear()
	if not FileAccess.file_exists(dir + "river.json"):
		return
	var r: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "river.json"))
	var span := CHUNK * float(near.cell)
	for i in range(0, r.x.size(), 4):
		for dx: float in [-60.0, 0.0, 60.0]:
			for dz: float in [-60.0, 0.0, 60.0]:
				var px := float(r.x[i]) + dx - float(near.x0)
				var pz := float(r.z[i]) + dz - float(near.z0)
				_full_detail[Vector2i(floori(px / span), floori(pz / span))] = true


## Each near chunk's (cx, cz), parallel to `chunks`.
var chunk_cells: Array[Vector2i] = []


func _build_near() -> void:
	var n := int(near.n)
	var cell := float(near.cell)
	var nc := (n - 1) / CHUNK
	var lods := {1.5: _lod_indices(CHUNK, 4)}
	var chunk_cuts := {}
	var per_chunk := CHUNK / DETAIL.BASE_CELLS
	for tile: Vector2i in detail.tiles:
		var block := tile / Vector2i(per_chunk, per_chunk)
		if not chunk_cuts.has(block):
			chunk_cuts[block] = {}
		chunk_cuts[block][tile % Vector2i(per_chunk, per_chunk)] = true
	for cz in nc:
		for cx in nc:
			var center := Vector3(float(near.x0) + (cx + 0.5) * CHUNK * cell, 0, float(near.z0) + (cz + 0.5) * CHUNK * cell)
			var cuts: Dictionary = chunk_cuts.get(Vector2i(cx, cz), {})
			chunk_cells.append(Vector2i(cx, cz))
			var chunk_lods := lods if cuts.is_empty() else {1.5: _lod_indices(CHUNK, 4, cuts)}
			if _full_detail.has(Vector2i(cx, cz)):
				# A river's channel is a few cells wide: no coarse LOD may fill it.
				chunk_lods = {}
			_add_near(_grid_mesh(near, near_h, cx * CHUNK, cz * CHUNK, CHUNK, 1, Rect2(), center, chunk_lods, cuts), center)


## The 2x2 block meshes (see near_hlod), from the heights, compacted to the
## vertices their coarse level uses. Returns [mesh, centre, member chunk
## indices] per block.
func _build_near_groups() -> Array:
	var out := []
	if not near_hlod:
		return out
	var n := int(near.n)
	var cell := float(near.cell)
	var nc := (n - 1) / CHUNK
	var per_chunk := CHUNK / DETAIL.BASE_CELLS
	var cut_of := {}
	for tile: Vector2i in detail.tiles:
		cut_of[tile] = true
	var by_cell := {}
	for i in chunk_cells.size():
		by_cell[chunk_cells[i]] = i
	for bz in range(0, nc - 1, 2):
		for bx in range(0, nc - 1, 2):
			var cuts := {}
			var members := PackedInt32Array()
			for dz in 2:
				for dx in 2:
					var key := Vector2i(bx + dx, bz + dz)
					var river := _full_detail.has(key)
					if not river:
						members.append(by_cell[key])
					for tz in per_chunk:
						for tx in per_chunk:
							var t := Vector2i(key.x * per_chunk + tx, key.y * per_chunk + tz)
							if river or cut_of.has(t):
								cuts[Vector2i(dx * per_chunk + tx, dz * per_chunk + tz)] = true
			if members.is_empty():
				continue
			var centre := Vector3(float(near.x0) + (bx + 1) * CHUNK * cell, 0, float(near.z0) + (bz + 1) * CHUNK * cell)
			var full := _grid_mesh(near, near_h, bx * CHUNK, bz * CHUNK, CHUNK * 2, 1, Rect2(), centre)
			var arrays := full.surface_get_arrays(0)
			var idx := _lod_indices(CHUNK * 2, 4, cuts)
			# Keep only the vertices the coarse level uses.
			var remap := {}
			var verts := PackedVector3Array()
			var norms := PackedVector3Array()
			var uvs := PackedVector2Array()
			var src_v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var src_n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var src_uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
			var local := PackedInt32Array()
			local.resize(idx.size())
			for k in idx.size():
				var v := idx[k]
				if not remap.has(v):
					remap[v] = verts.size()
					verts.append(src_v[v])
					norms.append(src_n[v])
					uvs.append(src_uv[v])
				local[k] = remap[v]
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = verts
			arr[Mesh.ARRAY_NORMAL] = norms
			arr[Mesh.ARRAY_TEX_UV] = uvs
			arr[Mesh.ARRAY_INDEX] = local
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			out.append([mesh, centre, members])
	return out


func _add_near_group(mesh: Mesh, centre: Vector3, members: PackedInt32Array) -> void:
	var group := MeshInstance3D.new()
	group.name = "NearBlock%d" % near_groups.size()
	group.mesh = mesh
	group.position = centre
	group.material_override = mat
	group.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	group.visibility_range_begin = NEAR_HLOD_BEGIN
	add_child(group)
	near_groups.append(group)
	for i in members:
		chunks[i].visibility_parent = chunks[i].get_path_to(group)


func _build_detail() -> void:
	if detail.tiles.is_empty():
		return
	var indices := _lod_indices(DETAIL.CELLS, 1)
	# Godot selects these index buffers by projected size. Keeping the
	# coarse patch visible preserves the surface when the fine LOD drops out.
	var lods := {0.70: _lod_indices(DETAIL.CELLS, 4), 2.0: _lod_indices(DETAIL.CELLS, 8)}
	for key: Vector2i in detail.tiles:
		var c := detail.tile_origin(key) + Vector2.ONE * float(near.cell) * DETAIL.BASE_CELLS * .5
		_add_detail(detail.make_mesh(key, indices, lods), Vector3(c.x, 0.0, c.y), "TerrainPatch_%d_%d" % [key.x, key.y])
	detail.release_mesh_data()


func _add_near(mesh: Mesh, center: Vector3) -> void:
	var mi := MeshInstance3D.new()
	mi.position = center
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.lod_bias = _terrain_lod_bias()
	add_child(mi)
	chunks.append(mi)
	chunk_pos.append(Vector2(center.x, center.z))


func _add_detail(mesh: Mesh, at: Vector3, node_name: String) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.position = at
	mi.mesh = mesh
	mi.material_override = mat
	mi.set_instance_shader_parameter("detailed_hillside", true)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.lod_bias = _detail_lod_bias()
	# Each 120 m patch has its own bounds for renderer frustum culling.
	add_child(mi)
	detail_chunks.append(mi)


func _add_far(mesh: Mesh, at: Vector3, node_name: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	if node_name != "":
		mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = at
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if far_tile_cells > 0:
		mi.lod_bias = _terrain_lod_bias()
	add_child(mi)
	far_tiles.append(mi)
	far_mesh = far_tiles[0]
	return mi


## Where this city's built terrain is cached, keyed on everything it is built from.
func _cache_path(dir: String, city_id: String) -> String:
	var parts := [CACHE_VERSION, CHUNK, far_tile_cells, near_hlod, NEAR_HLOD_BEGIN, Engine.get_version_info().string]
	var source := (get_script() as Script).source_code
	parts.append(source.md5_text() if source != "" else FileAccess.get_md5("res://scripts/world/terrain.gdc"))
	for f in ["terrain.json", "terrain_near.bin", "terrain_far.bin", "water_near.bin", "terrain_detail.bin", "terrain_detail.json", "river.json"]:
		if FileAccess.file_exists(dir + f):
			parts.append(FileAccess.get_md5(dir + f))
	return "%s/%s_%s.res" % [CACHE_DIR, city_id, str(parts).md5_text().substr(0, 16)]


func _load_cache(dir: String, city_id: String) -> bool:
	from_cache = false
	if not use_cache:
		return false
	var path := _cache_path(dir, city_id)
	if not FileAccess.file_exists(path):
		return false
	var res := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	if res == null or not res.has_meta("near") or not res.has_meta("far"):
		return false
	var near_meshes: Array = res.get_meta("near")
	var near_at: PackedVector3Array = res.get_meta("near_at")
	for i in near_meshes.size():
		_add_near(near_meshes[i], near_at[i])
	var group_meshes: Array = res.get_meta("groups", [])
	var group_at: PackedVector3Array = res.get_meta("groups_at", PackedVector3Array())
	var group_members: Array = res.get_meta("groups_members", [])
	for i in group_meshes.size():
		_add_near_group(group_meshes[i], group_at[i], group_members[i])
	var detail_meshes: Array = res.get_meta("detail")
	var detail_at: PackedVector3Array = res.get_meta("detail_at")
	var detail_names: PackedStringArray = res.get_meta("detail_names")
	for i in detail_meshes.size():
		_add_detail(detail_meshes[i], detail_at[i], detail_names[i])
	detail.release_mesh_data()
	var far_meshes: Array = res.get_meta("far")
	var far_at: PackedVector3Array = res.get_meta("far_at")
	var far_names: PackedStringArray = res.get_meta("far_names")
	for i in far_meshes.size():
		_add_far(far_meshes[i], far_at[i], far_names[i])
	from_cache = true
	# Touch it: the most recently raced cities are the ones kept.
	var f := FileAccess.open(path, FileAccess.READ_WRITE)
	if f != null:
		f.close()
	return true


func _save_cache(dir: String, city_id: String) -> void:
	if not use_cache:
		return
	DirAccess.make_dir_recursive_absolute(CACHE_DIR)
	var res := Resource.new()
	var near_meshes: Array[Mesh] = []
	var near_at := PackedVector3Array()
	for mi in chunks:
		near_meshes.append(mi.mesh)
		near_at.append(mi.position)
	var detail_meshes: Array[Mesh] = []
	var detail_at := PackedVector3Array()
	var detail_names := PackedStringArray()
	for mi in detail_chunks:
		detail_meshes.append(mi.mesh)
		detail_at.append(mi.position)
		detail_names.append(mi.name)
	var far_meshes: Array[Mesh] = []
	var far_at := PackedVector3Array()
	var far_names := PackedStringArray()
	for mi in far_tiles:
		far_meshes.append(mi.mesh)
		far_at.append(mi.position)
		far_names.append(mi.name if far_tile_cells > 0 else "")
	var group_meshes: Array[Mesh] = []
	var group_at := PackedVector3Array()
	var group_members := []
	for g in near_groups:
		group_meshes.append(g.mesh)
		group_at.append(g.position)
		var members := PackedInt32Array()
		for i in chunks.size():
			if chunks[i].get_node_or_null(chunks[i].visibility_parent) == g:
				members.append(i)
		group_members.append(members)
	res.set_meta("groups", group_meshes)
	res.set_meta("groups_at", group_at)
	res.set_meta("groups_members", group_members)
	for pair: Array in [["near", near_meshes], ["near_at", near_at], ["detail", detail_meshes], ["detail_at", detail_at],
			["detail_names", detail_names], ["far", far_meshes], ["far_at", far_at], ["far_names", far_names]]:
		res.set_meta(pair[0], pair[1])
	var path := _cache_path(dir, city_id)
	# This city's older builds go; then the least recently raced cities.
	var kept := []
	for name in DirAccess.get_files_at(CACHE_DIR):
		var full := CACHE_DIR + "/" + name
		if name.begins_with(city_id + "_"):
			DirAccess.remove_absolute(full)
		else:
			kept.append([FileAccess.get_modified_time(full), full])
	kept.sort()
	while kept.size() >= CACHE_KEEP:
		DirAccess.remove_absolute(kept.pop_front()[1])
	ResourceSaver.save(res, path)


func _build_far() -> void:
	# far grid, decimated 2x, only outside the near grid: the far DSM is not
	# carved to the road and would poke through it (measured up to +5 m in Tirana)
	var n := int(far.n)
	var step := 2
	var span := float(near.cell) * (int(near.n) - 1)
	var hole := Rect2(float(near.x0), float(near.z0), span, span)
	far_tiles.clear()
	var total := (n - 1) / step * step
	if far_tile_cells <= 0:
		_add_far(_grid_mesh(far, far_h, 0, 0, total, step, hole), Vector3(0, -2.5, 0), "")
		return
	var tile := maxi(far_tile_cells / (step * 4) * step * 4, step * 4)
	var cell := float(far.cell)
	# Levels in the tile mesh's own vertex steps (every other far vertex).
	# The perimeter stays at full detail (as the near chunks' do): no cracks
	# between tiles at different levels.
	var coarse := {2: _lod_indices(tile / step, 2), 4: _lod_indices(tile / step, 4)}
	for tz in range(0, total, tile):
		for tx in range(0, total, tile):
			var cells := mini(tile, total - tx)
			var cells_z := mini(tile, total - tz)
			var r := Rect2(float(far.x0) + tx * cell, float(far.z0) + tz * cell, cells * cell, cells_z * cell)
			# Wholly inside the near grid: nothing of the ring there.
			if hole.encloses(r.grow(-cell * 0.5)):
				continue
			var centre := Vector3(r.get_center().x, 0.0, r.get_center().y)
			var full := cells == tile and cells_z == tile and not r.intersects(hole)
			# Each level's key is its true height error here: the renderer
			# switches only once that error is under its pixel threshold.
			var lods := {}
			if full:
				var floor_err := 0.0
				for k: int in coarse:
					var err := maxf(_far_lod_error(tx, tz, cells, step * k), floor_err + 0.01)
					floor_err = err
					lods[err] = coarse[k]
			var mesh := _grid_mesh(far, far_h, tx, tz, cells, step, hole, centre, lods, {}, cells_z)
			if mesh.get_surface_count() == 0 or mesh.surface_get_array_index_len(0) == 0:
				continue
			_add_far(mesh, centre + Vector3(0, -2.5, 0), "FarTile_%d_%d" % [tx / tile, tz / tile])
