extends Node3D
## Tetovë review captures (needs Vulkan; lavapipe works). Not in run_tests.
##   SHOTS=/abs/dir godot --path godot --rendering-method mobile \
##       --resolution 1280x720 res://tests/tetove_visual.tscn
## Writes tetove_<view>.png: the grid on Ilindenska, the bridge over the
## Pena by the Painted Mosque and the Bey's hammam, the mosque's portico and
## painted walls close up, Arabati Baba Tekke's wall and gate along
## Ljubotenska, the Charshija, Tetovo Kale on Baltepe and the town from the
## air. VIEWS=a,b limits the run to views whose names start with those
## prefixes; ENV=night etc.

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Sfx.enabled = false
	Quality.adaptive_enabled = false
	Quality.set_preset(OS.get_environment("QUALITY") if OS.get_environment("QUALITY") != "" else "high")
	Game.race_opts.city = "tetove"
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
	var mosque: Vector3 = marks.painted_mosque
	var hamam: Vector3 = marks.bey_hamam
	var tekke: Vector3 = marks.arabati_tekke
	var kale: Vector3 = marks.tetove_kale
	var mosque_node := scene.find_child("painted_mosque", true, false) as Node3D
	var fwd := -mosque_node.global_basis.z if mosque_node else Vector3.FORWARD
	var right := mosque_node.global_basis.x if mosque_node else Vector3.RIGHT
	var h := func(p: Vector3, up: float) -> Vector3: return Vector3(p.x, scene.terrain.height_at(p.x, p.z) + up, p.z)
	var mosque_s := track.locate_xz(mosque.x, mosque.z).x
	var tekke_s := track.locate_xz(tekke.x, tekke.z).x
	var views := []
	views.append(["grid", track.pos(2.0, 0.0) + Vector3.UP * 2.3, track.pos(80.0, 0.0) + Vector3.UP * 5.0])
	for before in [160.0, 70.0, 25.0]:
		var s: float = mosque_s - float(before)
		views.append(["bridge_%d" % int(before), track.pos(s, 0.0) + Vector3.UP * 2.3, track.pos(s + 45.0, 0.0) + Vector3.UP * 3.0])
	views.append(["mosque_road", track.pos(mosque_s - 30.0, -4.0) + Vector3.UP * 2.0, mosque + Vector3.UP * 8.0])
	views.append(["mosque_front", h.call(mosque + fwd * 24.0 + right * 6.0, 2.0), mosque + Vector3.UP * 6.0])
	views.append(["mosque_corner", h.call(mosque + fwd * 14.0 - right * 16.0, 1.8), mosque + Vector3.UP * 5.0])
	views.append(["mosque_wall", h.call(mosque + right * 14.0 + fwd * 2.0, 1.8), mosque + right * 6.6 + Vector3.UP * 4.0])
	views.append(["minaret", h.call(mosque + fwd * 20.0 - right * 4.0, 1.8), mosque - right * 8.0 + Vector3.UP * 26.0])
	var hamam_s := track.locate_xz(hamam.x, hamam.z).x
	views.append(["hamam", track.pos(hamam_s, 0.0) + Vector3.UP * 3.0, hamam + Vector3.UP * 3.0])
	views.append(["hamam_high", h.call(hamam + (track.pos(hamam_s, 0.0) - hamam).normalized() * 30.0, 18.0), hamam])
	views.append(["mosque_aerial", h.call(mosque + fwd * 40.0 + right * 30.0, 35.0), mosque])
	for before in [120.0, 40.0]:
		var s3: float = tekke_s - float(before)
		views.append(["tekke_%d" % int(before), track.pos(s3, 0.0) + Vector3.UP * 2.3, track.pos(s3 + 45.0, 0.0) + Vector3.UP * 3.0])
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TetoveHeritage.DATA_PATH))
	var gate := tekke + Vector3(float(data.tekke.gate[0]), 0, float(data.tekke.gate[1]))
	var gate_s := track.locate_xz(gate.x, gate.z).x
	views.append(["tekke_gate", track.pos(gate_s - 30.0, 0.0) + Vector3.UP * 2.3, h.call(gate, 3.0)])
	views.append(["tekke_aerial", h.call(tekke + Vector3(-90, 0, -70), 70.0), tekke])
	views.append(["kale", h.call(kale + Vector3(-160, 0, 140), 50.0), kale + Vector3.UP * 10.0])
	views.append(["town_aerial", mosque + Vector3(300, 260, 350), mosque + Vector3(-200, 0, -300)])
	var only := OS.get_environment("VIEWS").split(",", false)
	var out := OS.get_environment("SHOTS")
	print("TETOVE VISUAL: %d views; %d houses" % [views.size(), scene.quarters.houses])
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
			get_viewport().get_texture().get_image().save_png("%s/tetove_%s.png" % [out, v[0]])
		cam.queue_free()
	print("TETOVE VISUAL: done")
	get_tree().quit()
