extends Node3D
## Gjirokastër review captures (needs Vulkan; lavapipe works). Not in run_tests.
##   SHOTS=/abs/dir godot --path godot --rendering-method mobile \
##       --resolution 1280x720 res://tests/gjirokaster_visual.tscn
## Writes gjirokaster_<view>.png: the grid on Rruga 18 Shtatori with the
## castle on its ridge, the climb, the bazaar crossroads and the Bazaar
## Mosque, Çerçiz Topulli's square, the clock tower and the castle walls
## over Rruga Muzafer Asqeri, the descent down the setts, the stone houses
## close up, Zekate House and the castle from the air. VIEWS=a,b limits the
## run to views whose names start with those prefixes; ENV=night etc.

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Sfx.enabled = false
	Quality.adaptive_enabled = false
	Quality.set_preset(OS.get_environment("QUALITY") if OS.get_environment("QUALITY") != "" else "high")
	Game.race_opts.city = "gjirokaster"
	Game.race_opts.env = OS.get_environment("ENV") if OS.get_environment("ENV") != "" else "day"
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
	var castle: Vector3 = marks.castle_gjirokaster
	var mosque: Vector3 = marks.bazaar_mosque
	var topulli: Vector3 = marks.cerciz_topulli
	var zekate: Vector3 = marks.zekate_house
	var castle_node := scene.find_child("GjirokasterCastle", true, false) as GjirokasterCastle
	var clock: Vector3 = castle_node.global_transform * castle_node.clock_top if castle_node != null else castle
	var h := func(p: Vector3, up: float) -> Vector3: return Vector3(p.x, scene.terrain.height_at(p.x, p.z) + up, p.z)
	var mosque_s := track.locate_xz(mosque.x, mosque.z).x
	var clock_s := track.locate_xz(clock.x, clock.z).x
	var views := []
	views.append(["grid", track.pos(2.0, 0.0) + Vector3.UP * 2.3, track.pos(80.0, 0.0) + Vector3.UP * 8.0])
	views.append(["grid_castle", track.pos(2.0, -3.0) + Vector3.UP * 2.3, castle + Vector3.UP * 20.0])
	for before in [400.0, 200.0, 90.0, 40.0]:
		var s: float = mosque_s - float(before)
		views.append(["climb_%d" % int(before), track.pos(s, 0.0) + Vector3.UP * 2.3, track.pos(s + 45.0, 0.0) + Vector3.UP * 3.0])
	views.append(["bazaar", track.pos(mosque_s + 10.0, 0.0) + Vector3.UP * 2.3, track.pos(mosque_s + 60.0, 0.0) + Vector3.UP * 4.0])
	views.append(["mosque", track.pos(mosque_s - 25.0, -4.0) + Vector3.UP * 2.0, mosque + Vector3.UP * 12.0])
	views.append(["mosque_front", h.call(mosque + (track.pos(mosque_s, 0.0) - mosque).normalized() * 26.0, 3.0), mosque + Vector3.UP * 10.0])
	views.append(["topulli", h.call(topulli + Vector3(-12, 0, -10), 2.0), topulli + Vector3.UP * 4.0])
	views.append(["clock_approach", track.pos(clock_s - 90.0, 0.0) + Vector3.UP * 2.3, clock + Vector3.DOWN * 6.0])
	views.append(["clock", track.pos(clock_s - 25.0, -3.0) + Vector3.UP * 2.0, clock + Vector3.DOWN * 4.0])
	views.append(["castle_walls", track.pos(clock_s - 150.0, 3.0) + Vector3.UP * 2.3, castle + Vector3(0, 20, 40)])
	for after in [60.0, 200.0, 420.0]:
		var s2: float = clock_s + float(after)
		views.append(["descent_%d" % int(after), track.pos(s2, 0.0) + Vector3.UP * 2.3, track.pos(s2 + 45.0, 0.0) + Vector3.UP * 1.0])
	views.append(["houses_close", track.pos(mosque_s - 120.0, 4.0) + Vector3.UP * 2.0, track.pos(mosque_s - 110.0, 30.0) + Vector3.UP * 8.0])
	# One house, close and level, for the stone, the whitewash and the roof.
	var houses: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OldQuarter.path_for("gjirokaster")))
	var pick: Dictionary = houses.houses[0]
	for house: Dictionary in houses.houses:
		if int(house.floors) == 3 and track.dist_to(float(house.ring[0][0]), float(house.ring[0][1])) < 40.0:
			pick = house
			break
	var hc := Vector2.ZERO
	for p: Array in pick.ring:
		hc += Vector2(float(p[0]), float(p[1]))
	hc /= pick.ring.size()
	var hp := h.call(Vector3(hc.x, 0, hc.y), 0.0) as Vector3
	views.append(["house", hp + Vector3(22, 9, 16), hp + Vector3(0, 7, 0)])
	views.append(["house_low", hp + Vector3(14, 2, 10), hp + Vector3(0, 9, 0)])
	views.append(["zekate", h.call(zekate + Vector3(40, 0, -35), 10.0), zekate + Vector3.UP * 8.0])
	views.append(["panorama", h.call(castle + Vector3(450, 0, -650), 60.0), castle + Vector3(0, 10, 0)])
	views.append(["castle_aerial", castle + Vector3(-260, 240, -360), castle])
	views.append(["old_town_aerial", castle + Vector3(-200, 200, 120), castle + Vector3(-200, -40, -150)])
	var only := OS.get_environment("VIEWS").split(",", false)
	var out := OS.get_environment("SHOTS")
	print("GJIROKASTER VISUAL: %d views; %d houses, %d windows; castle %d towers, %d halls, %d clock faces" % [
		views.size(), scene.quarters.houses, scene.quarters.windows, castle_node.towers if castle_node else 0,
		castle_node.halls if castle_node else 0, castle_node.clock_faces if castle_node else 0])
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
			get_viewport().get_texture().get_image().save_png("%s/gjirokaster_%s.png" % [out, v[0]])
		cam.queue_free()
	print("GJIROKASTER VISUAL: done")
	get_tree().quit()
