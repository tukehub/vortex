extends Node3D
## Review captures of the Vlorë changes (needs Vulkan; lavapipe works). Not
## in run_tests.
##   SHOTS=/abs/dir godot --path godot --rendering-method mobile \
##       --resolution 1280x720 res://tests/vlore_review_visual.tscn
## Views: the grid and the run-in to the line before Sheshi i Flamurit; the
## road past the Independence Museum and its signers; Sheshi Pavarsia gone
## round the other side; the larger stadium and theatre; the lion spring.
## VIEWS=a,b limits the run to views whose names start with those prefixes.

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Sfx.enabled = false
	Quality.adaptive_enabled = false
	Quality.set_preset("high")
	Game.race_opts.city = "vlore"
	Game.race_opts.env = OS.get_environment("ENV") if OS.get_environment("ENV") != "" else "day"
	Game.race_opts.laps = 1
	Game.race_opts.reverse = false
	var scene := RaceScene.new()
	add_child(scene)
	scene.set_process(false)
	scene._ui_layer.visible = false
	var track := scene.track
	var marks := {}
	for lm: Dictionary in scene.props.landmarks:
		marks[lm.id] = Vector3(float(lm.x), float(lm.y), float(lm.z))
	var views := []
	var eye := func(s: float, d: float, up := 2.4) -> Vector3: return track.pos(s, d) + Vector3.UP * up
	# The grid: from behind the back row, and from the player's slot.
	views.append(["grid_back", eye.call(-48.0, 0.0, 3.2), track.pos(30.0, 0.0) + Vector3.UP * 3.0])
	var player := scene.race.player
	views.append(["grid_player", eye.call(player.s - 7.0, player.d * 0.8, 2.6), track.pos(player.s + 30.0, player.d * 0.4) + Vector3.UP * 2.5])
	views.append(["finish_runin", eye.call(-70.0, 0.0), track.pos(-20.0, 0.0) + Vector3.UP * 2.0])
	views.append(["finish_line", eye.call(-25.0, 1.5), track.pos(20.0, 0.0) + Vector3.UP * 2.5])
	views.append(["after_finish", eye.call(30.0, 0.0), track.pos(70.0, 0.0) + Vector3.UP * 2.0])
	views.append(["square_aerial", marks.independence + Vector3(110, 85, 70), track.pos(10.0, 0.0)])
	# The museum, from the road and close up.
	var museum: Vector3 = marks.independence_museum
	var ms := track.locate_xz(museum.x, museum.z).x
	views.append(["museum_road", eye.call(ms - 80.0, 0.0), museum + Vector3.UP * 4.0])
	views.append(["museum_pass", eye.call(ms - 25.0, -2.0), museum + Vector3.UP * 3.0])
	var face := Vector3(-sin(deg_to_rad(-87.0)), 0, -cos(deg_to_rad(-87.0)))
	views.append(["museum_signers", museum + face * 24.0 + Vector3.UP * 3.5, museum + face * 10.0 + Vector3.UP * 1.8])
	views.append(["museum_aerial", museum + face * 60.0 + Vector3(0, 55, 40), museum])
	# Sheshi Pavarsia: on the outbound, round the other (return) side.
	var cr: Dictionary = track.crossings[0]
	var nose := float(cr["in"]) * track.ds
	var far := float(cr.join) * 2.0
	views.append(["pavarsia_choice", eye.call(nose - 50.0, far * 0.5, 2.6), track.pos(nose + 10.0, far * 0.5) + Vector3.UP * 1.5])
	var mid := nose + (float(cr.out) - float(cr["in"])) * track.ds * 0.35
	views.append(["pavarsia_wrong_way", track.pos(track.geo(mid - 8.0, 1), far) + Vector3.UP * 2.4, track.pos(track.geo(mid + 20.0, 1), far) + Vector3.UP * 1.5])
	var isle: Vector3 = track.islands[0]
	views.append(["pavarsia_aerial", Vector3(isle.x + 70, 60, isle.y + 50), Vector3(isle.x, 0, isle.y)])
	# The stadium and the theatre from the boulevard.
	for id: String in ["flamurtari", "petro_marko"]:
		var at: Vector3 = marks[id]
		var s := track.locate_xz(at.x, at.z).x
		views.append([id + "_road", eye.call(s - 110.0, 0.0), at + Vector3.UP * 8.0])
		views.append([id + "_near", eye.call(s - 20.0, 0.0), at + Vector3.UP * 6.0])
	# The lion spring and its people.
	var fountain: RrapiFountain = null
	for n in scene.props.find_children("RrapiFountain", "", true, false):
		fountain = n
	var spot := fountain.get_node("Spring") as Node3D
	var sx := spot.global_transform
	views.append(["spring_people", sx * Vector3(1.5, 1.7, -8.5), sx * Vector3(0, 1.2, -2.6)])
	views.append(["spring_filler", sx * Vector3(-2.6, 1.5, -4.6), sx * Vector3(0.0, 1.3, -2.8)])
	views.append(["spring_wide", sx * Vector3(6, 4.5, -16), sx * Vector3(0, 1.5, 0)])
	var ls := track.locate_xz(sx.origin.x, sx.origin.z).x
	views.append(["spring_road", eye.call(ls - 70.0, 0.0), sx.origin + Vector3.UP * 2.0])
	var only := OS.get_environment("VIEWS").split(",", false)
	var out := OS.get_environment("SHOTS")
	for v in views:
		var wanted := only.is_empty()
		for prefix in only:
			wanted = wanted or str(v[0]).begins_with(prefix)
		if not wanted:
			continue
		var cam := Camera3D.new()
		add_child(cam)
		cam.fov = 64.0
		cam.far = 4000.0
		cam.look_at_from_position(v[1], v[2], Vector3.UP)
		cam.current = true
		scene.sky.follow(cam.global_position)
		scene.props.update_vegetation(cam.global_position, -cam.global_basis.z)
		for i in 12:
			await get_tree().process_frame
		if out != "":
			get_viewport().get_texture().get_image().save_png("%s/vlore_%s.png" % [out, v[0]])
		cam.queue_free()
	print("VLORE REVIEW VISUAL: %d views" % views.size())
	get_tree().quit()
