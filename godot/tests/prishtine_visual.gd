extends Node3D
## Prishtinë review captures (needs Vulkan; lavapipe works). Not in run_tests.
##   SHOTS=/abs/dir godot --path godot --rendering-method mobile \
##       --resolution 1280x720 res://tests/prishtine_visual.tscn
## Writes prishtine_<view>.png: the grid on Luan Haradinaj, NEWBORN, the
## Grand Hotel, the National Library from Agim Ramadani and close up, the
## cathedral from Eqrem Çabej, the old town's Clock Tower and mosques, and
## the centre from the air. VIEWS=a,b limits the run to views whose names
## start with those prefixes; ENV=night etc.

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Sfx.enabled = false
	Quality.adaptive_enabled = false
	Quality.set_preset(OS.get_environment("QUALITY") if OS.get_environment("QUALITY") != "" else "high")
	Game.race_opts.city = "prishtine"
	Game.race_opts.env = OS.get_environment("ENV") if OS.get_environment("ENV") != "" else "golden"
	Game.race_opts.laps = 1
	Game.race_opts.reverse = false
	var scene := RaceScene.new()
	add_child(scene)
	scene.set_process(false)
	scene._ui_layer.visible = false
	for c in scene.cars:
		c.visible = false
	var track := scene.track
	var marks := {}
	for lm: Dictionary in scene.props.landmarks:
		marks[lm.id] = Vector3(float(lm.x), float(lm.y), float(lm.z))
	var h := func(p: Vector3, up: float) -> Vector3: return Vector3(p.x, scene.terrain.height_at(p.x, p.z) + up, p.z)
	# The lap metre nearest each landmark (some stand 150 m off the road,
	# beyond RaceTrack.locate_xz's reach).
	var on_road := func(id: String) -> float:
		var best := 0.0
		var nearest := INF
		var at: Vector3 = marks[id]
		var probe := 0.0
		while probe < track.L:
			var p := track.pos(probe, 0.0)
			var gap := Vector2(p.x - at.x, p.z - at.z).length()
			if gap < nearest:
				nearest = gap
				best = probe
			probe += 4.0
		return best
	var views := []
	views.append(["grid", track.pos(2.0, 0.0) + Vector3.UP * 2.3, track.pos(80.0, 0.0) + Vector3.UP * 5.0])
	var newborn_s: float = on_road.call("newborn")
	views.append(["newborn_road", track.pos(newborn_s - 40.0, 0.0) + Vector3.UP * 2.3, marks.newborn + Vector3.UP * 1.5])
	views.append(["newborn_front", h.call(marks.newborn + (track.pos(newborn_s, 0.0) - marks.newborn).normalized() * 14.0, 1.7), marks.newborn + Vector3.UP * 1.5])
	views.append(["grand_hotel", track.pos(on_road.call("grand_hotel") - 70.0, 0.0) + Vector3.UP * 2.3, marks.grand_hotel + Vector3.UP * 30.0])
	var library_s: float = on_road.call("national_library")
	for before in [120.0, 20.0]:
		var s: float = library_s - float(before)
		views.append(["library_%d" % int(before), track.pos(s, 0.0) + Vector3.UP * 2.3, marks.national_library + Vector3.UP * 10.0])
	views.append(["library_side", track.pos(library_s, 0.0) + Vector3.UP * 2.3, marks.national_library + Vector3.UP * 10.0])
	views.append(["library_after", track.pos(library_s + 60.0, 0.0) + Vector3.UP * 2.3, marks.national_library + Vector3.UP * 10.0])
	views.append(["newborn_near", h.call(marks.newborn + (track.pos(newborn_s, 0.0) - marks.newborn).normalized() * 9.0, 2.2), marks.newborn + Vector3.UP * 2.0])
	views.append(["library_close", h.call(marks.national_library + Vector3(50, 0, 40), 3.0), marks.national_library + Vector3.UP * 12.0])
	views.append(["library_aerial", h.call(marks.national_library + Vector3(70, 0, 60), 55.0), marks.national_library])
	var cathedral_s: float = on_road.call("prishtine_cathedral")
	views.append(["cathedral_road", track.pos(cathedral_s - 110.0, 0.0) + Vector3.UP * 2.3, marks.prishtine_cathedral + Vector3.UP * 30.0])
	views.append(["cathedral_close", h.call(marks.prishtine_cathedral + Vector3(30, 0, 55), 2.0), marks.prishtine_cathedral + Vector3.UP * 20.0])
	views.append(["old_town", track.pos(on_road.call("carshi_mosque") + 60.0, 0.0) + Vector3.UP * 2.3, marks.sahat_kulla + Vector3.UP * 12.0])
	views.append(["mosques_close", h.call(marks.carshi_mosque + Vector3(-25, 0, 30), 2.0), marks.carshi_mosque + Vector3.UP * 8.0])
	views.append(["clock_tower", h.call(marks.sahat_kulla + Vector3(-25, 0, 20), 2.0), marks.sahat_kulla + Vector3.UP * 16.0])
	var man_s: float = on_road.call("sitting_man")
	var man_top := track.pos(man_s, 0.0).y + 2.0
	views.append(["sitting_man", track.pos(man_s + 6.0, 4.0) + Vector3.UP * 1.8, Vector3(marks.sitting_man.x, man_top, marks.sitting_man.z)])
	var man_at: Vector3 = marks.sitting_man
	var to_road := (track.pos(man_s, 0.0) - man_at) * Vector3(1, 0, 1)
	views.append(["sitting_man_close", Vector3(marks.sitting_man.x, man_top, marks.sitting_man.z) + to_road.normalized() * 3.6 + Vector3.UP * 0.2, Vector3(marks.sitting_man.x, man_top - 0.6, marks.sitting_man.z)])
	views.append(["sitting_man_road", track.pos(man_s - 35.0, 0.0) + Vector3.UP * 2.3, Vector3(marks.sitting_man.x, man_top, marks.sitting_man.z)])
	views.append(["sitting_man_road15", track.pos(man_s - 15.0, 0.0) + Vector3.UP * 2.3, Vector3(marks.sitting_man.x, man_top, marks.sitting_man.z)])
	views.append(["skanderbeg", h.call(marks.prishtine_skanderbeg + Vector3(0, 0, 22), 2.0), marks.prishtine_skanderbeg + Vector3.UP * 7.0])
	views.append(["centre_aerial", marks.grand_hotel + Vector3(-350, 280, 420), marks.national_library])
	var only := OS.get_environment("VIEWS").split(",", false)
	var out := OS.get_environment("SHOTS")
	print("PRISHTINE VISUAL: %d views" % views.size())
	for v in views:
		var wanted := only.is_empty()
		for prefix in only:
			wanted = wanted or str(v[0]).begins_with(prefix)
		if not wanted:
			continue
		var cam := Camera3D.new()
		add_child(cam)
		cam.fov = 66.0
		cam.far = 6000.0
		cam.look_at_from_position(v[1], v[2], Vector3.UP)
		cam.current = true
		scene.sky.follow(cam.global_position)
		scene.props.update_vegetation(cam.global_position, -cam.global_basis.z)
		for i in 12:
			await get_tree().process_frame
		if out != "":
			get_viewport().get_texture().get_image().save_png("%s/prishtine_%s.png" % [out, v[0]])
		cam.queue_free()
	print("PRISHTINE VISUAL: done")
	get_tree().quit()
