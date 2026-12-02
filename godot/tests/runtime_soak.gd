extends Node
## Runtime allocation and leak soak: races and points rounds back to back,
## each city in turn, through the real menu and loading transitions.
##
##   godot --path godot res://tests/runtime_soak.tscn -- --out=/abs/file.json [--seconds=12] [--rounds=2]
##   (headless works too: no draw calls, the same allocations and nodes)
##
## Per scene, over its racing frames: objects created per frame (Godot's
## ObjectDB hands every new Object a validator one higher than the last: the
## difference between two probes is how many were created in between, nodes,
## resources, tweens and RefCounted alike), frame and process time (median,
## p95, p99, max), static memory. After each return to the menu: live
## objects, nodes, resources, orphan nodes and static memory. A leak shows as
## menu numbers that keep rising round after round.

const CITIES := ["tirane", "vlore", "shkoder", "korce", "berat", "gjirokaster", "tetove", "prishtine"]
const PROGRESS_FILE := "user://progress_soak_test.cfg"

var out_path := ""
var seconds := 12.0
var rounds := 2
var report := {"scenes": [], "menu": []}
var cities: Array = CITIES
var arena_rounds := true


static func _validator() -> int:
	var probe := Object.new()
	var v := (probe.get_instance_id() >> 24) & ((1 << 39) - 1)
	probe.free()
	return v


func _wait_scene(want: String) -> bool:
	for i in 600:
		await get_tree().process_frame
		if Game.current == want and not Game._loading:
			return true
	push_error("CHECK FAILED: scene " + want)
	return false


func _menu_sample(label: String) -> void:
	# Let freed nodes go (queue_free lands at the end of a frame).
	for i in 4:
		await get_tree().process_frame
	var row := {"after": label,
		"objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"resources": int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
		"orphans": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		"static_mb": snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.01),
		# Static caches that outlive a race: they should stop growing once
		# every city and car has been seen.
		"caches": {"car_shared": CarVisual.shared.size(), "wheels": CarVisual._wheel_cache.size(),
			"lamp_bounds": CarVisual._lamp_bounds.size(), "tyre_mats": CarVisual._tyre_materials.size(),
			"fx_mats": FxVisual._mats.size(), "rock_scans": RockField._scans.size()}}
	report.menu.append(row)
	print("SOAK MENU ", JSON.stringify(row))


func _drive(kind: String, city: String) -> void:
	var scene: Node = Game._root.get_child(0)
	# Straight into racing: no intro sweep or countdown to wait out.
	if kind == "race":
		var rs := scene as RaceScene
		rs.player.autopilot = true
		rs.cam.intro = false
		rs.state = "race"
		rs.race.started = true
	else:
		scene.player.autopilot = true
		scene.state = "play"
		scene.arena.started = true
	var created := PackedInt32Array()
	var frame_us := PackedFloat64Array()
	var process_ms := PackedFloat64Array()
	var static_start := Performance.get_monitor(Performance.MEMORY_STATIC)
	var nodes_start := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var start := Time.get_ticks_msec()
	var last := Time.get_ticks_usec()
	var v0 := _validator()
	while Time.get_ticks_msec() - start < seconds * 1000.0:
		await get_tree().process_frame
		var v1 := _validator()
		# One of the difference is the probe itself.
		created.append(v1 - v0 - 1)
		v0 = v1
		var now := Time.get_ticks_usec()
		frame_us.append(float(now - last))
		last = now
		process_ms.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
	var row := {"kind": kind, "city": city, "frames": created.size(),
		"created_per_frame": WorldProfiler.stats(Array(created)),
		"created_total": _sum(created),
		"frame_ms": _ms(frame_us), "process_ms": WorldProfiler.stats(Array(process_ms)),
		"static_growth_mb": snappedf((Performance.get_monitor(Performance.MEMORY_STATIC) - static_start) / 1048576.0, 0.01),
		"node_growth": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) - nodes_start}
	report.scenes.append(row)
	if row.frames > 0:
		print("SOAK SCENE %s %s: %d frames, created/frame mean %.2f max %d, frame p95 %.1f ms, node growth %d" % [
			kind, city, row.frames, float(row.created_per_frame.mean), int(row.created_per_frame.max),
			float(row.frame_ms.p95), row.node_growth])


static func _sum(a: PackedInt32Array) -> int:
	var t := 0
	for v in a:
		t += v
	return t


static func _ms(us: PackedFloat64Array) -> Dictionary:
	var out := []
	for v in us:
		out.append(snappedf(v / 1000.0, 0.01))
	return WorldProfiler.stats(out)


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_path = a.substr(6)
		elif a.begins_with("--seconds="):
			seconds = float(a.substr(10))
		elif a.begins_with("--rounds="):
			rounds = int(a.substr(9))
		elif a.begins_with("--cities="):
			cities = Array(a.substr(9).split(","))
		elif a == "--no-arena":
			arena_rounds = false
	Sfx.enabled = false
	Quality.adaptive_enabled = false
	Quality.set_preset("medium")
	var real_progress: String = Progress.path
	Progress.path = PROGRESS_FILE
	Progress.load_progress()
	add_child(load("res://scenes/main.tscn").instantiate())
	await _wait_scene("menu")
	await _menu_sample("start")
	for r in rounds:
		for city: String in cities:
			Game.race_opts.city = city
			Game.race_opts.mode = "race"
			Game.race_opts.event = ""
			Game.race_opts.laps = 1
			Game.goto("race")
			if not await _wait_scene("race"):
				break
			await _drive("race", city)
			Game.goto("menu")
			await _wait_scene("menu")
			await _menu_sample("race %s round %d" % [city, r])
		if not arena_rounds:
			continue
		Game.race_opts.mode = "points"
		Game.race_opts.city = Data.points_city("tirane")
		Game.goto("arena")
		if await _wait_scene("arena"):
			await _drive("arena", str(Game.race_opts.city))
		Game.goto("menu")
		await _wait_scene("menu")
		await _menu_sample("arena round %d" % r)
	# Rising menu numbers from the second round on (the first warms caches).
	var per_round := cities.size() + (1 if arena_rounds else 0)
	var first: Dictionary = report.menu[per_round] if report.menu.size() > per_round else report.menu[0]
	var final: Dictionary = report.menu[-1]
	report["leak_check"] = {"objects": final.objects - first.objects, "nodes": final.nodes - first.nodes,
		"resources": final.resources - first.resources, "orphans": final.orphans,
		"static_mb": snappedf(final.static_mb - first.static_mb, 0.01)}
	print("SOAK LEAK CHECK ", JSON.stringify(report.leak_check))
	report["hardware"] = WorldProfiler.hardware()
	if out_path != "":
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		f.store_string(JSON.stringify(report, " "))
	Progress.path = real_progress
	print("SOAK: done")
	get_tree().quit()
