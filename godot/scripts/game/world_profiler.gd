class_name WorldProfiler
extends RefCounted
## Measurement helpers for the world benchmarks (tests/world_benchmark,
## RaceBenchmark): what a city puts in the scene, what each frame draws, what
## it holds in memory and which nodes run every frame.
##
## Render counters come from the renderer itself, per pass: "visible" is the
## camera's own pass, "shadow" the directional/omni shadow maps. Headless runs
## use a dummy renderer and read zero; draw calls and primitives need a real
## (or software) GPU. Hardware identity is always reported alongside, so a
## desktop number is never mistaken for a phone's.

## World categories, the first ancestor of each class names it.
const CATEGORIES := [["RoadMesh", "road"], ["Terrain", "terrain"], ["Buildings", "buildings"],
	["Landmarks", "landmarks"], ["Props", "props"], ["Sea", "sea"], ["SeaRocks", "sea_rocks"],
	["CityRiver", "river"], ["OldQuarter", "old_quarter"], ["VloreInfill", "infill"],
	["VloreBoulevard", "boulevard"], ["CarVisual", "cars"], ["SkyEnv", "sky"],
	["RaceReflections", "reflections"], ["FxVisual", "fx"], ["PickupVisual", "pickups"]]


static func category_of(n: Node) -> String:
	var at := n
	while at != null:
		for pair: Array in CATEGORIES:
			if at.is_class(pair[0]) or (at.get_script() != null and (at.get_script() as Script).get_global_name() == pair[0]):
				return pair[1]
		if at.name == "SideRoads" or str(at.name).begins_with("roads"):
			return "side_roads"
		at = at.get_parent()
	return "other"


## Triangles of a mesh's first LOD, all surfaces.
static func mesh_triangles(mesh: Mesh) -> int:
	if mesh == null:
		return 0
	var tris := 0
	for i in mesh.get_surface_count():
		if mesh is ArrayMesh:
			var am := mesh as ArrayMesh
			var count := am.surface_get_array_index_len(i)
			if count <= 0:
				count = am.surface_get_array_len(i)
			tris += count / 3
		else:
			var arrays := mesh.surface_get_arrays(i)
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			tris += (idx.size() if not idx.is_empty() else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	return tris


## Every drawable in the tree under `root`, summed by world category:
## instances, surfaces (a draw call each when drawn), LOD0 triangles, shadow
## casters, instances with no visibility range whose bounds exceed 1 km (never
## culled by distance, rarely by the frustum), and the largest bounds.
static func inventory(root: Node) -> Dictionary:
	var out := {}
	for g in root.find_children("*", "GeometryInstance3D", true, false):
		var gi := g as GeometryInstance3D
		if not gi.is_visible_in_tree():
			continue
		var cat := category_of(gi)
		if not out.has(cat):
			out[cat] = {"instances": 0, "surfaces": 0, "triangles": 0, "shadow_casters": 0,
				"shadow_triangles": 0, "unbounded": 0, "largest_aabb_m": 0.0, "multimesh_instances": 0}
		var row: Dictionary = out[cat]
		var tris := 0
		var surfaces := 0
		if gi is MeshInstance3D:
			var mi := gi as MeshInstance3D
			if mi.mesh == null:
				continue
			tris = mesh_triangles(mi.mesh)
			surfaces = mi.mesh.get_surface_count()
		elif gi is MultiMeshInstance3D:
			var mm := (gi as MultiMeshInstance3D).multimesh
			if mm == null or mm.mesh == null:
				continue
			var count := mm.instance_count if mm.visible_instance_count < 0 else mm.visible_instance_count
			tris = mesh_triangles(mm.mesh) * count
			surfaces = mm.mesh.get_surface_count()
			row.multimesh_instances += count
		else:
			continue
		var size := gi.get_aabb().size.length() * gi.global_basis.get_scale().x
		row.instances += 1
		row.surfaces += surfaces
		row.triangles += tris
		if gi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			row.shadow_casters += 1
			row.shadow_triangles += tris
		if gi.visibility_range_end <= 0.0 and size > 1000.0:
			row.unbounded += 1
		row.largest_aabb_m = maxf(float(row.largest_aabb_m), snappedf(size, 1.0))
	var total := {"instances": 0, "surfaces": 0, "triangles": 0, "shadow_casters": 0, "shadow_triangles": 0, "unbounded": 0}
	for cat: String in out:
		for key: String in total:
			total[key] += out[cat][key]
	out["total"] = total
	return out


## Nodes that run every frame, counted by script (or class).
static func processing(root: Node) -> Dictionary:
	var counts := {}
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		var proc := n.is_processing()
		var phys := n.is_physics_processing()
		if not proc and not phys:
			continue
		var script := n.get_script() as Script
		var key := n.get_class()
		if script != null:
			key = script.get_global_name() if script.get_global_name() != "" else script.resource_path.get_file()
		if not counts.has(key):
			counts[key] = {"process": 0, "physics": 0}
		if proc:
			counts[key].process += 1
		if phys:
			counts[key].physics += 1
	return counts


## Turn on the viewport's render timers (call once, a few frames before reading).
static func measure(vp: RID) -> void:
	RenderingServer.viewport_set_measure_render_time(vp, true)


## The renderer's own counters for the last drawn frame of viewport `vp`, and
## the engine-wide totals (all viewports, the rear mirror included).
static func render_sample(vp: RID) -> Dictionary:
	var info := func(kind: int, what: int) -> int: return RenderingServer.viewport_get_render_info(vp, kind, what)
	var V := RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE
	var S := RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW
	return {
		"draw_calls": info.call(V, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
		"primitives": info.call(V, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME),
		"objects": info.call(V, RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME),
		"shadow_draw_calls": info.call(S, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
		"shadow_primitives": info.call(S, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME),
		"shadow_objects": info.call(S, RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME),
		"total_draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"total_primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"cpu_render_ms": RenderingServer.viewport_get_measured_render_time_cpu(vp),
		"gpu_render_ms": RenderingServer.viewport_get_measured_render_time_gpu(vp),
		"process_ms": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
	}


static func memory() -> Dictionary:
	return {"static_mb": snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.1),
		"static_peak_mb": snappedf(Performance.get_monitor(Performance.MEMORY_STATIC_MAX) / 1048576.0, 0.1),
		"video_mb": snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 0.1),
		"texture_mb": snappedf(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0, 0.1),
		"buffer_mb": snappedf(Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0, 0.1),
		"objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"resources": int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))}


## Summary statistics of a series (ms or counts).
static func stats(samples: Array) -> Dictionary:
	if samples.is_empty():
		return {}
	var values := samples.duplicate()
	values.sort()
	var sum := 0.0
	for v in values:
		sum += float(v)
	var n := values.size()
	return {"n": n, "mean": snappedf(sum / n, 0.01), "median": values[n / 2],
		"p95": values[mini(n - 1, int(n * 0.95))], "p99": values[mini(n - 1, int(n * 0.99))],
		"max": values[-1], "min": values[0]}


static func hardware() -> Dictionary:
	return {"engine": Engine.get_version_info().string, "os": OS.get_name(), "model": OS.get_model_name(),
		"gpu": RenderingServer.get_video_adapter_name(), "gpu_vendor": RenderingServer.get_video_adapter_vendor(),
		"renderer": RenderingServer.get_current_rendering_method(), "cpu": OS.get_processor_name(),
		"cores": OS.get_processor_count(),
		# A software rasteriser (lavapipe/llvmpipe/SwiftShader) times the CPU, not a GPU.
		"software_gpu": RenderingServer.get_video_adapter_name().to_lower().contains("llvmpipe") \
			or RenderingServer.get_video_adapter_name().to_lower().contains("swiftshader") \
			or OS.has_feature("headless") or DisplayServer.get_name() == "headless",
		"android": OS.get_name() == "Android"}
