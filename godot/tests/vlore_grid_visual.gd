extends Node3D
## Vlorë's starting grid (needs Vulkan; lavapipe works). Not in run_tests.
##   SHOTS=/abs/dir godot --path godot --rendering-method mobile \
##       --resolution 1280x720 res://tests/vlore_grid_visual.tscn
## Writes vlore_grid_<n>.png: the view up the road from behind each car on
## the grid, the player's first, and prints what stands within 40 m ahead
## of a car (trees, palms, lamps) on its line; then vlore_home_<m>.png, the
## way home through Muradie, m metres before the finish on the Muradie street.

func _ready() -> void:
	Sfx.enabled = false
	Quality.adaptive_enabled = false
	Quality.set_preset("high")
	Game.race_opts.city = "vlore"
	Game.race_opts.env = "day"
	Game.race_opts.reverse = false
	var scene := RaceScene.new()
	add_child(scene)
	scene.set_process(false)
	scene._ui_layer.visible = false
	var out := OS.get_environment("SHOTS")
	var order: Array = [scene.race.player]
	for c in scene.race.cars:
		if c != scene.race.player:
			order.append(c)
	var k := 0
	for c in order:
		var s: float = c.s if "s" in c else 0.0
		var eye := scene.track.pos(s - 7.0, c.d) + Vector3.UP * 2.4
		var look := scene.track.pos(s + 40.0, c.d) + Vector3.UP * 1.2
		var cam := Camera3D.new()
		add_child(cam)
		cam.fov = 66.0
		cam.look_at_from_position(eye, look, Vector3.UP)
		cam.current = true
		scene.sky.follow(cam.global_position)
		scene.props.update_vegetation(cam.global_position, -cam.global_basis.z)
		for i in 12:
			await get_tree().process_frame
		if out != "":
			get_viewport().get_texture().get_image().save_png("%s/vlore_grid_%d.png" % [out, k])
		print("GRID car %d s=%.1f d=%.1f player=%s" % [k, s, c.d, str(c == scene.race.player)])
		cam.queue_free()
		k += 1
	var fin := scene.track.finish_s
	for before in [420.0, 300.0, 200.0, 120.0, 60.0, 15.0]:
		var at: float = fin - float(before)
		var cam2 := Camera3D.new()
		add_child(cam2)
		cam2.fov = 66.0
		cam2.look_at_from_position(scene.track.pos(at, 0.0) + Vector3.UP * 2.4, scene.track.pos(at + 40.0, 0.0) + Vector3.UP * 1.2, Vector3.UP)
		cam2.current = true
		scene.sky.follow(cam2.global_position)
		scene.props.update_vegetation(cam2.global_position, -cam2.global_basis.z)
		for i in 12:
			await get_tree().process_frame
		if out != "":
			get_viewport().get_texture().get_image().save_png("%s/vlore_home_%d.png" % [out, int(before)])
		cam2.queue_free()
	get_tree().quit()
