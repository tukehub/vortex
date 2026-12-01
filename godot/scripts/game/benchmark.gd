class_name RaceBenchmark
extends RefCounted
## Writes measured frame/process/GPU samples after world loading and warm-up.
## Hardware identity is included so desktop results cannot be mistaken for phone results.

static func _stats(samples: Array[float]) -> Dictionary:
	if samples.is_empty():
		return {}
	var values := samples.duplicate()
	values.sort()
	var sum := 0.0
	for value in values:
		sum += value
	return {"samples": values.size(), "mean_ms": sum / values.size(),
		"median_ms": values[values.size() / 2],
		"p95_ms": values[mini(values.size() - 1, int(values.size() * 0.95))],
		"max_ms": values[-1]}

## Frames over twice the median, and over 50 ms: hitches a player feels.
static func _spikes(samples: Array[float]) -> Dictionary:
	if samples.is_empty():
		return {}
	var sorted := samples.duplicate()
	sorted.sort()
	var median: float = sorted[sorted.size() / 2]
	var over_2x := 0
	var over_50 := 0
	for v in samples:
		if v > median * 2.0:
			over_2x += 1
		if v > 50.0:
			over_50 += 1
	return {"over_2x_median": over_2x, "over_50ms": over_50, "p99_ms": sorted[mini(sorted.size() - 1, int(sorted.size() * 0.99))]}


static func run(tree: SceneTree, seconds: float) -> void:
	while Game._loading or Game.current != "race":
		await tree.process_frame
	var vp := tree.root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	RaceScene.profile_sections = true
	var warmup := Time.get_ticks_msec()
	while Time.get_ticks_msec() - warmup < 3000:
		await tree.process_frame
	var frame: Array[float] = []
	var process: Array[float] = []
	var physics: Array[float] = []
	var gpu: Array[float] = []
	var render_cpu: Array[float] = []
	var counters := {"draw_calls": [], "primitives": [], "shadow_draw_calls": [], "shadow_primitives": [], "total_draw_calls": []}
	var start := Time.get_ticks_msec()
	var previous := Time.get_ticks_usec()
	while Time.get_ticks_msec() - start < seconds * 1000.0:
		await tree.process_frame
		var now := Time.get_ticks_usec()
		frame.append((now - previous) / 1000.0)
		previous = now
		process.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
		physics.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
		gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
		var r := WorldProfiler.render_sample(vp)
		render_cpu.append(float(r.cpu_render_ms))
		for key: String in counters:
			counters[key].append(float(r[key]))
	var report := {"engine": Engine.get_version_info().string, "os": OS.get_name(),
		"model": OS.get_model_name(), "gpu": RenderingServer.get_video_adapter_name(),
		"renderer": RenderingServer.get_current_rendering_method(), "quality": Quality.preset,
		"render_budget": Quality.snapshot(),
		"resolution": str(tree.root.size), "seconds": seconds,
		"frame": _stats(frame), "process": _stats(process), "physics": _stats(physics), "gpu_time": _stats(gpu),
		"render_cpu": _stats(render_cpu), "hardware": WorldProfiler.hardware(), "memory": WorldProfiler.memory(),
		"spikes": _spikes(frame)}
	var counted := {}
	for key: String in counters:
		counted[key] = WorldProfiler.stats(counters[key])
	report["render"] = counted
	if Game._root != null:
		for scene in Game._root.get_children():
			if scene is RaceScene:
				report["city"] = scene.city_id
				# Where _process spends its time, per frame (ms), warm-up included.
				var per_frame := {}
				for label: String in scene.section_us:
					per_frame[label] = snappedf(float(scene.section_us[label]) / 1000.0 / maxf(scene.section_frames, 1), 0.001)
				report["process_sections_ms"] = per_frame
				report["load_ms"] = scene.load_ms
				report["inventory"] = WorldProfiler.inventory(scene)
				report["processing"] = WorldProfiler.processing(scene)
				report["effects"] = scene.effects.snapshot()
				report["workload"] = {"weather": scene.sky.env_id, "wetness": scene.sky.wet,
					"night": scene.sky.night, "mirror": scene.views.enabled,
					"mirror_size": str(scene.views.viewport.size), "projectiles": scene.race.projs.size(),
					"mines": scene.race.mines.size(), "domes": scene.race.domes.size()}
				if scene.race.pickup_director != null:
					report["pickups"] = scene.race.pickup_director.snapshot()
				var combat: Array = []
				for c: CarState in scene.race.cars:
					combat.append({"car": c.id, "player": c.is_player, "followup_hits_softened": c.chain_hits,
						"earned_boosts_used": c.skill_boosts, "drift_charge": c.skill_charge})
				report["combat"] = combat
	var file := FileAccess.open("user://profile.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "  "))
	file.close()
	print("PROFILE: ", JSON.stringify(report))
	tree.quit()
