extends Node
## World rendering benchmark: one city at one quality preset, the camera at
## POSITIONS evenly spaced chase-camera poses round the lap (the same poses
## every run), with the world updates the race makes each frame (sky, tree
## LODs, lights, reflection focus, rocks). Needs a renderer (a GPU, or
## lavapipe under Xvfb); headless runs read zero draw calls.
##   CITY=vlore PRESET=medium OUT=/abs/out.json godot --path godot \
##       --rendering-method mobile --resolution 1280x720 res://tests/world_benchmark.tscn
## Options (environment):
##   POSITIONS  camera poses round the lap (32)
##   WARM       frames drawn at a pose before measuring (3)
##   MEASURE    frames measured at each pose (5)
##   DISABLE    comma list: shadows, reflections, rain, particles, mirror, buildings, props (none)
##   ROAD_CHUNK road chunk length in metres (RoadMesh.chunk_length; 0 = one mesh)
##   FAR_TILE   far terrain tile edge in far-grid cells (Terrain.far_tile_cells; 0 = one mesh)
##   HLOD       road chunks per HLOD group (RoadMesh.hlod_group; 0 = none)
##   ENV        day | rain | night ... (day)
##   REVERSE    1 for the reverse route
##   OCCLUSION  1: buildings become occluders (their own triangles) and the
##              viewport's raycast occlusion culling is on (an evaluation)
##   ATTRIBUTE  1: at every other pose, hide each world group in turn and
##              record what it drew (draw calls, primitives, shadow ones)
## tools/world_benchmark.py runs it for every city and preset and tabulates.

var out_path := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Sfx.enabled = false
	var env := func(key: String, fallback: String) -> String:
		var v := OS.get_environment(key)
		return v if v != "" else fallback
	var city := str(env.call("CITY", "vlore"))
	var preset := str(env.call("PRESET", "medium"))
	var positions := int(env.call("POSITIONS", "32"))
	var warm := int(env.call("WARM", "3"))
	var measure := int(env.call("MEASURE", "5"))
	var disable := str(env.call("DISABLE", "")).split(",", false)
	out_path = str(env.call("OUT", ""))
	if OS.get_environment("ROAD_CHUNK") != "":
		RoadMesh.chunk_length = float(OS.get_environment("ROAD_CHUNK"))
	if OS.get_environment("HLOD") != "":
		RoadMesh.hlod_group = int(OS.get_environment("HLOD"))
	if OS.get_environment("FAR_TILE") != "":
		Terrain.far_tile_cells = int(OS.get_environment("FAR_TILE"))
	Quality.adaptive_enabled = false
	Settings.adaptive_quality = false
	Settings.mirror = not disable.has("mirror")
	Quality.set_preset(preset)
	Game.race_opts.city = city
	Game.race_opts.env = str(env.call("ENV", "day"))
	Game.race_opts.laps = 1
	Game.race_opts.reverse = env.call("REVERSE", "0") == "1"
	var vp := get_viewport().get_viewport_rid()
	WorldProfiler.measure(vp)
	await get_tree().process_frame
	var mem_before := WorldProfiler.memory()
	var t0 := Time.get_ticks_usec()
	var scene := RaceScene.new()
	add_child(scene)
	var load_wall := (Time.get_ticks_usec() - t0) / 1000.0
	var mem_loaded := WorldProfiler.memory()
	scene.set_process(false)
	scene._ui_layer.visible = false
	_disable(scene, disable)
	var occluders := {}
	if env.call("OCCLUSION", "0") == "1":
		occluders = _occluders(scene)
		get_viewport().use_occlusion_culling = true
	var cam := Camera3D.new()
	cam.fov = 64.0
	cam.far = scene.cam.far
	scene.add_child(cam)
	cam.current = true
	var track := scene.track
	var poses := []
	for k in positions:
		var s := (k + 0.5) * track.L / positions
		poses.append(s)
	# Warm-up pass: every pose once, so shaders, pipelines and LODs are ready.
	var tw := Time.get_ticks_usec()
	var first_frames: Array[float] = []
	for s: float in poses:
		var f0 := Time.get_ticks_usec()
		_place(scene, cam, s, 1.0 / 60.0)
		await RenderingServer.frame_post_draw
		first_frames.append((Time.get_ticks_usec() - f0) / 1000.0)
	var warmup_ms := (Time.get_ticks_usec() - tw) / 1000.0
	var mem_warm := WorldProfiler.memory()
	# Measured pass.
	var rows := []
	var frames: Array[float] = []
	var update_ms: Array[float] = []
	var keys := ["draw_calls", "primitives", "objects", "shadow_draw_calls", "shadow_primitives", "shadow_objects",
		"total_draw_calls", "total_primitives", "cpu_render_ms", "gpu_render_ms"]
	var series := {}
	for key: String in keys:
		series[key] = []
	for i in poses.size():
		var s: float = poses[i]
		for w in warm:
			_place(scene, cam, s, 1.0 / 60.0)
			await RenderingServer.frame_post_draw
		var acc := {}
		for key: String in keys:
			acc[key] = 0.0
		var prev := Time.get_ticks_usec()
		for m in measure:
			var u0 := Time.get_ticks_usec()
			_place(scene, cam, s, 1.0 / 60.0)
			update_ms.append((Time.get_ticks_usec() - u0) / 1000.0)
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			frames.append((now - prev) / 1000.0)
			prev = now
			var r := WorldProfiler.render_sample(vp)
			for key: String in keys:
				acc[key] += float(r[key]) / measure
		var row := {"s": snappedf(s, 1.0)}
		for key: String in keys:
			row[key] = snappedf(acc[key], 0.01)
			series[key].append(acc[key])
		rows.append(row)
	var summary := {}
	for key: String in keys:
		summary[key] = WorldProfiler.stats(series[key])
	var attribution := {}
	if env.call("ATTRIBUTE", "0") == "1":
		attribution = await _attribute(scene, cam, vp, poses)
	var report := {
		"kind": "world_benchmark",
		"config": {"city": city, "preset": preset, "positions": positions, "warm": warm, "measure": measure,
			"disable": Array(disable), "env": Game.race_opts.env, "reverse": Game.race_opts.reverse,
			"road_chunk_m": RoadMesh.chunk_length, "far_tile_cells": Terrain.far_tile_cells, "hlod_group": RoadMesh.hlod_group, "resolution": str(get_viewport().get_visible_rect().size),
			"scale_3d": get_viewport().scaling_3d_scale, "lap_m": snappedf(track.L, 1.0)},
		"hardware": WorldProfiler.hardware(),
		"render_budget": Quality.snapshot(),
		"load": {"scene_ms": snappedf(load_wall, 0.1), "parts_ms": scene.load_ms,
			"warmup_pass_ms": snappedf(warmup_ms, 0.1), "first_frame_ms": WorldProfiler.stats(first_frames)},
		"memory": {"before": mem_before, "loaded": mem_loaded, "warm": mem_warm},
		"inventory": WorldProfiler.inventory(scene),
		"processing": WorldProfiler.processing(scene),
		"frame_ms": WorldProfiler.stats(frames),
		"world_update_ms": WorldProfiler.stats(update_ms),
		"summary": summary,
		"occlusion": occluders,
		"attribution": attribution,
		"poses": rows,
	}
	var text := JSON.stringify(report, "  ")
	if out_path != "":
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		f.store_string(text)
		f.close()
	print("WORLD BENCHMARK: %s %s draw calls %.0f (shadow %.0f), primitives %.0f, frame p95 %.1f ms" % [city, preset,
		float(summary.draw_calls.mean), float(summary.shadow_draw_calls.mean), float(summary.primitives.mean), float(report.frame_ms.p95)])
	get_tree().quit()


## The camera where the chase camera would be with the car at `s`, and the
## world updates the race makes for that camera each frame.
func _place(scene: RaceScene, cam: Camera3D, s: float, dt: float) -> void:
	var track := scene.track
	var eye := track.pos(s - 7.5, 0.0) + Vector3.UP * 3.0
	var at := track.pos(s + 12.0, 0.0) + Vector3.UP * 1.0
	cam.look_at_from_position(eye, at, Vector3.UP)
	var fwd := -cam.global_basis.z
	scene.sky.follow(eye)
	scene.props.update_vegetation(eye, fwd)
	if scene.sea_rocks != null:
		scene.sea_rocks.update(eye, dt)
	var road := track.pos(s, 0.0)
	scene.reflections.update_focus(road, track.tangent(s))
	scene.props.update_lights(road, track.tangent(s))
	CarVisual.update_headlight_budget(scene.cars, eye)


## What each world group draws: at every other pose, the counters with all
## of it shown less those with the group hidden, averaged over the poses.
func _attribute(scene: RaceScene, cam: Camera3D, vp: RID, poses: Array) -> Dictionary:
	var groups := {"terrain": [scene.terrain], "road": [scene.road], "buildings": [scene.buildings],
		"side_roads": [scene.side_roads], "props_landmarks": [scene.props], "sea": [scene.sea, scene.sea_rocks],
		"city_extras": [scene.infill, scene.boulevard, scene.quarters, scene.river], "cars": scene.cars}
	var keys := ["draw_calls", "primitives", "shadow_draw_calls", "shadow_primitives", "gpu_render_ms"]
	var out := {}
	for g: String in groups:
		out[g] = {}
		for key: String in keys:
			out[g][key] = 0.0
	var used := 0
	for i in range(0, poses.size(), 2):
		var s: float = poses[i]
		for w in 3:
			_place(scene, cam, s, 1.0 / 60.0)
			await RenderingServer.frame_post_draw
		var full := WorldProfiler.render_sample(vp)
		used += 1
		for g: String in groups:
			var nodes: Array = groups[g].filter(func(n): return n != null and n is Node3D and (n as Node3D).visible)
			for n: Node3D in nodes:
				n.visible = false
			for w in 2:
				_place(scene, cam, s, 1.0 / 60.0)
				await RenderingServer.frame_post_draw
			var without := WorldProfiler.render_sample(vp)
			for n: Node3D in nodes:
				n.visible = true
			for key: String in keys:
				out[g][key] += float(full[key]) - float(without[key])
	for g: String in out:
		for key: String in keys:
			out[g][key] = snappedf(out[g][key] / maxf(used, 1), 0.1)
	return out


## One occluder per building chunk from its own mesh: what the dense blocks
## could hide behind them.
func _occluders(scene: RaceScene) -> Dictionary:
	var count := 0
	var tris := 0
	var t0 := Time.get_ticks_usec()
	for mi: MeshInstance3D in scene.buildings.chunk_nodes:
		var verts := PackedVector3Array()
		var idx := PackedInt32Array()
		for surface in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(surface)
			var base := verts.size()
			verts.append_array(arrays[Mesh.ARRAY_VERTEX])
			for i: int in (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array):
				idx.append(base + i)
		if idx.is_empty():
			continue
		var shape := ArrayOccluder3D.new()
		shape.set_arrays(verts, idx)
		var occ := OccluderInstance3D.new()
		occ.occluder = shape
		mi.add_child(occ)
		count += 1
		tris += idx.size() / 3
	return {"occluders": count, "triangles": tris, "build_ms": snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1)}


func _disable(scene: RaceScene, what: PackedStringArray) -> void:
	for item in what:
		match item:
			"shadows":
				for light in scene.find_children("*", "Light3D", true, false):
					(light as Light3D).shadow_enabled = false
			"reflections":
				scene.reflections.visible = false
				for probe in scene.find_children("*", "ReflectionProbe", true, false):
					(probe as ReflectionProbe).visible = false
			"rain", "particles":
				for p in scene.find_children("*", "GPUParticles3D", true, false):
					(p as GPUParticles3D).emitting = false
					(p as GPUParticles3D).visible = false
				for p in scene.find_children("*", "CPUParticles3D", true, false):
					(p as CPUParticles3D).visible = false
			"buildings":
				scene.buildings.visible = false
			"props":
				scene.props.visible = false
			"mirror":
				scene.views.enabled = false
