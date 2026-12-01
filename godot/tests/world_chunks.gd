extends Node
## The road and the far terrain built in spatial chunks draw exactly what the
## single meshes did: the same triangles in every layer, both race directions,
## every lap segment in one chunk, coarser levels smaller than the full one and
## built from the same vertices, kerbs and barriers fading out only past the
## pixel, and the far terrain ring the same heights tile by tile.

var failures := 0
var checks := 0


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("CHECK FAILED: " + message)


func _ready() -> void:
	Quality.set_preset("medium")
	var chunk := RoadMesh.chunk_length
	check(chunk >= 50.0, "the road is built in chunks by default (%.0f m)" % chunk)
	for city in ["korce", "vlore", "tirane"]:
		for reverse in [false, true]:
			_road(city, reverse, chunk)
	RoadMesh.chunk_length = chunk
	_terrain("tirane")
	print("WORLD CHUNKS: checks=%d failures=%d" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


## The triangles of a layer as an order-free fingerprint: the count and two
## sums of each triangle's hash, its corners in a canonical order. Two builds
## are the same geometry when these are equal.
func _canonical(faces: PackedVector3Array) -> Array:
	var add := 0
	var xor := 0
	for i in range(0, faces.size(), 3):
		var corners := [faces[i].snapped(Vector3.ONE * 0.001), faces[i + 1].snapped(Vector3.ONE * 0.001), faces[i + 2].snapped(Vector3.ONE * 0.001)]
		corners.sort()
		var h := hash(corners)
		add += h
		xor = xor ^ (h * 2654435761)
	return [faces.size(), add, xor]


func _road(city: String, reverse: bool, chunk: float) -> void:
	# The build itself; the cache is checked below.
	RoadMesh.use_cache = false
	var track := RaceTrack.load_city(city, reverse)
	var built := {}
	for length: float in [0.0, chunk]:
		RoadMesh.chunk_length = length
		var road := RoadMesh.new()
		add_child(road)
		road.build(track, track.half_w, 0.0, Callable(), reverse)
		built[length] = road
	var whole: RoadMesh = built[0.0]
	var split: RoadMesh = built[chunk]
	var tag := "%s reverse=%s" % [city, reverse]
	for layer: String in ["RoadSurface", "RoadKerbs", "RoadsideBarriers", "RoadShoulders"]:
		check(whole.layers[layer].size() == 1, "%s: unchunked, %s is one mesh" % [tag, layer])
		check(_canonical(whole.layer_faces(layer)) == _canonical(split.layer_faces(layer)), "%s: %s chunks hold the same triangles" % [tag, layer])
	# Every lap segment in exactly one chunk; chunks about chunk_length long.
	var ranges := RoadMesh.chunk_ranges(track)
	var covered := 0
	for k in ranges.size():
		covered += ranges[k].y - ranges[k].x + 1
		if k > 0:
			check(ranges[k].x == ranges[k - 1].y + 1, "%s: chunks follow on" % tag)
		var metres := (ranges[k].y - ranges[k].x + 1) * track.ds
		check(metres <= chunk * 1.34 + track.ds, "%s: chunk %d is %.0f m" % [tag, k, metres])
	check(covered == track.M and ranges[0].x == 0, "%s: the chunks cover the lap once" % tag)
	# Each surface chunk: compact bounds, coarser levels, the same material.
	var with_lods := 0
	for mi: MeshInstance3D in split.layers.RoadSurface:
		var mesh := mi.mesh as ArrayMesh
		check(mi.get_aabb().size.length() < chunk * 1.5 + 60.0, "%s: a chunk's bounds stay near its length (%.0f m)" % [tag, mi.get_aabb().size.length()])
		check(mi.material_override == split.surface_mat, "%s: one road material for every chunk" % tag)
		check(mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "%s: the road casts no shadow" % tag)
		var arrays := mesh.surface_get_arrays(0)
		check(arrays[Mesh.ARRAY_TEX_UV] != null and arrays[Mesh.ARRAY_TEX_UV2] != null and arrays[Mesh.ARRAY_COLOR] != null and arrays[Mesh.ARRAY_TANGENT] != null,
			"%s: markings keep their UVs, side flags, edge fade and tangents" % tag)
		# (A level no smaller than the one before is refused with an engine
		# error, which fails the run.)
		var lods: Array = RenderingServer.mesh_get_surface(mesh.get_rid(), 0).get("lods", [])
		if not lods.is_empty():
			with_lods += 1
	check(with_lods == split.layers.RoadSurface.size(), "%s: every surface chunk has coarser levels" % tag)
	# The lap position the markings read (UV.y) runs on across chunk seams.
	var seams := 0
	var surfaces: Array = split.layers.RoadSurface
	for k in surfaces.size() - 1:
		var a: PackedVector2Array = (surfaces[k] as MeshInstance3D).mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
		var b: PackedVector2Array = (surfaces[k + 1] as MeshInstance3D).mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
		var a_max := -INF
		var b_min := INF
		for uv in a:
			a_max = maxf(a_max, uv.y)
		for uv in b:
			b_min = minf(b_min, uv.y)
		if absf(a_max - b_min) < 0.01:
			seams += 1
	check(seams == surfaces.size() - 1, "%s: each chunk starts where the last ended (%d of %d seams)" % [tag, seams, surfaces.size() - 1])
	# HLOD: groups of chunks drawn as one beyond their length, built from the
	# chunks' coarsest level; the chunks hand over to them.
	if RoadMesh.hlod_group > 1:
		for layer: String in ["RoadSurface", "RoadShoulders"]:
			var group_list: Array = split.groups[layer]
			check(group_list.size() == ceili(float(split.layers[layer].size()) / RoadMesh.hlod_group), "%s: %s groups of %d chunks" % [tag, layer, RoadMesh.hlod_group])
			var group: MeshInstance3D = group_list[0]
			check(is_equal_approx(group.visibility_range_begin, RoadMesh.hlod_group * chunk), "%s: a group takes over past its length" % tag)
			var first: MeshInstance3D = split.layers[layer][0]
			check(first.get_node_or_null(first.visibility_parent) == group, "%s: a chunk's visibility parent is its group" % tag)
			var chunk_tris := 0
			for k in RoadMesh.hlod_group:
				chunk_tris += WorldProfiler.mesh_triangles((split.layers[layer][k] as MeshInstance3D).mesh)
			check(WorldProfiler.mesh_triangles(group.mesh) < chunk_tris, "%s: a group is coarser than its chunks" % tag)
	# Kerbs and barriers stop past the pixel; the surface and shoulders never.
	for layer: String in ["RoadKerbs", "RoadsideBarriers"]:
		for mi: MeshInstance3D in split.layers[layer]:
			check(is_equal_approx(mi.visibility_range_end, RoadMesh.DETAIL_RANGE.medium), "%s: %s fade at the medium range" % [tag, layer])
	for mi: MeshInstance3D in split.layers.RoadSurface + split.layers.RoadShoulders:
		check(mi.visibility_range_end == 0.0, "%s: the road itself is drawn to the horizon" % tag)
	Quality.set_preset("high")
	check(is_equal_approx((split.layers.RoadKerbs[0] as MeshInstance3D).visibility_range_end, RoadMesh.DETAIL_RANGE.high), "%s: high reaches further" % tag)
	Quality.set_preset("medium")
	# The cache: built once, read back the same chunks and groups.
	RoadMesh.use_cache = true
	var cached: Array[RoadMesh] = []
	for pass_i in 2:
		var road := RoadMesh.new()
		add_child(road)
		road.build(track, track.half_w, 0.0, Callable(), reverse)
		cached.append(road)
	check(cached[1].from_cache, "%s: the second build reads the cache" % tag)
	for layer: String in RoadMesh.LAYERS:
		check(_canonical(cached[1].layer_faces(layer)) == _canonical(split.layer_faces(layer)), "%s: the cached %s is the built one" % [tag, layer])
		check(cached[1].layers[layer].size() == split.layers[layer].size(), "%s: as many %s chunks from the cache" % [tag, layer])
	for layer: String in cached[1].groups:
		var first: MeshInstance3D = cached[1].layers[layer][0]
		check(first.get_node_or_null(first.visibility_parent) == cached[1].groups[layer][0], "%s: cached chunks keep their group" % tag)
	check(is_equal_approx((cached[1].layers.RoadKerbs[0] as MeshInstance3D).visibility_range_end, RoadMesh.DETAIL_RANGE.medium), "%s: cached kerbs keep their range" % tag)
	for road: RoadMesh in [whole, split, cached[0], cached[1]]:
		road.free()


func _terrain(city: String) -> void:
	# The build itself, not the cache (tests/terrain_cache covers that).
	Terrain.use_cache = false
	var tile := Terrain.far_tile_cells
	check(tile > 0, "the far terrain ring is tiled by default (%d cells)" % tile)
	var counts := {}
	var probe := {}
	for cells: int in [0, tile]:
		Terrain.far_tile_cells = cells
		var t := Terrain.new()
		add_child(t)
		t.load_city(city, load("res://assets/cities/%s/splat.png" % city))
		var tris := 0
		var heights := []
		for mi in t.far_tiles:
			tris += WorldProfiler.mesh_triangles(mi.mesh)
			var verts: PackedVector3Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			# Each vertex where the far grid puts it (the tile's origin added back).
			for k in range(0, verts.size(), 97):
				var w := mi.position + verts[k]
				var n := int(t.far.n)
				var gx := roundi((w.x - float(t.far.x0)) / float(t.far.cell))
				var gz := roundi((w.z - float(t.far.z0)) / float(t.far.cell))
				heights.append(absf(w.y + 2.5 - t.far_h[clampi(gz, 0, n - 1) * n + clampi(gx, 0, n - 1)]))
			if cells > 0:
				check(mi.get_aabb().size.length() < tile * float(t.far.cell) * 1.6, "a far tile is a tile (%.0f m)" % mi.get_aabb().size.length())
		counts[cells] = tris
		probe[cells] = heights.max()
		t.free()
	check(counts[0] == counts[tile], "the tiles hold the whole ring (%d vs %d triangles)" % [counts[0], counts[tile]])
	# Near-grid HLOD blocks: 2x2 chunks, coarser than the four, every 15 m
	# vertex of their edge kept (no crack against a finer neighbour).
	var nt := Terrain.new()
	add_child(nt)
	nt.load_city(city, load("res://assets/cities/%s/splat.png" % city))
	check(nt.near_groups.size() >= 40, "near blocks built (%d)" % nt.near_groups.size())
	var block: MeshInstance3D = nt.near_groups[0]
	check(is_equal_approx(block.visibility_range_begin, Terrain.NEAR_HLOD_BEGIN), "a block takes over far away")
	var members := 0
	var member_tris := 0
	for mi in nt.chunks:
		if mi.get_node_or_null(mi.visibility_parent) == block:
			members += 1
			member_tris += WorldProfiler.mesh_triangles(mi.mesh)
	check(members == 4 and WorldProfiler.mesh_triangles(block.mesh) * 4 < member_tris, "a block stands for four chunks at a quarter of their triangles or less")
	var half := Terrain.CHUNK * float(nt.near.cell)
	var edge := {}
	for v: Vector3 in block.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		if absf(absf(v.x) - half) < 0.01 or absf(absf(v.z) - half) < 0.01:
			edge[Vector2(v.x, v.z).snapped(Vector2.ONE)] = true
	check(edge.size() == Terrain.CHUNK * 2 * 4, "the block's edge keeps every 15 m vertex (%d)" % edge.size())
	nt.free()
	check(probe[tile] < 0.01, "every tile vertex stands on the far grid (%.3f m off)" % probe[tile])
	Terrain.far_tile_cells = tile
	Terrain.use_cache = true
	# The cache: a second load reads the meshes back, the same terrain.
	var sig := []
	for pass_i in 2:
		var ct := Terrain.new()
		add_child(ct)
		ct.load_city(city, load("res://assets/cities/%s/splat.png" % city))
		var tris := 0
		var at := Vector3.ZERO
		for mi in ct.chunks + ct.far_tiles + ct.detail_chunks:
			tris += WorldProfiler.mesh_triangles(mi.mesh)
			at += mi.position
		sig.append([ct.from_cache, tris, ct.chunks.size(), ct.far_tiles.size(), at.snapped(Vector3.ONE), ct.height_at(100, -200)])
		ct.free()
	check(sig[1][0] and sig[1].slice(1) == sig[0].slice(1), "the cached terrain is the built one (%s / %s)" % [sig[0], sig[1]])
	check(DirAccess.get_files_at(Terrain.CACHE_DIR).size() <= Terrain.CACHE_KEEP, "the cache keeps at most %d cities" % Terrain.CACHE_KEEP)
