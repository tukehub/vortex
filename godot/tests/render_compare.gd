extends Node3D
## Fixed-camera render captures for before/after graphics comparisons.
## Rendered only (needs Vulkan; lavapipe works):
##   SHOTS=/abs/dir godot --path godot --rendering-method mobile \
##       --resolution 1280x720 res://tests/render_compare.tscn -- --env=day
## Writes <env>_<quality>_<view>.png. The race is built but never stepped, so
## every run frames the same cars, road and sky.

const VIEWS := ["chase", "road_far", "car"]
## Vehicle close-ups (--views=car,car_rear,wheel,car_front): the player's car
## from the front three-quarter, the rear while braking, the front-right
## wheel, and low in front at headlight height.
const CAR_VIEWS := ["car", "car_rear", "wheel", "car_front"]

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Sfx.enabled = false
	Quality.adaptive_enabled = false
	var env := "day"
	var qualities := ["medium", "high"]
	var views: Array = VIEWS
	var city := "tirane"
	# --eye=x,y,z --look=x,y,z for the "custom" view; y is metres above ground.
	var hide := ""   # --hide=NodeName: that child of the race scene hidden, for A/B costs
	var eye_at := Vector3.ZERO
	var look_at := Vector3.ZERO
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--env="):
			env = a.substr(6)
		elif a.begins_with("--views="):
			views = Array(a.substr(8).split(","))
		elif a.begins_with("--hide="):
			hide = a.substr(7)
		elif a.begins_with("--eye="):
			var v := a.substr(6).split_floats(",")
			eye_at = Vector3(v[0], v[1], v[2])
		elif a.begins_with("--look="):
			var v := a.substr(7).split_floats(",")
			look_at = Vector3(v[0], v[1], v[2])
		elif a.begins_with("--city="):
			city = a.substr(7)
		elif a.begins_with("--qualities="):
			qualities = Array(a.substr(12).split(","))
	if "--sea-first" in OS.get_cmdline_user_args():
		Sea.draw_after_ground = false
	Quality.set_preset(qualities[0])
	Game.race_opts.city = city
	Game.race_opts.env = env
	Game.race_opts.laps = 1
	Game.race_opts.reverse = false
	var scene := RaceScene.new()
	add_child(scene)
	scene.set_process(false)
	scene._ui_layer.visible = false
	var track := scene.track
	if hide != "" and scene.get_node_or_null(hide) != null:
		(scene.get_node(hide) as Node3D).visible = false
	var player := scene.player
	var player_visual: CarVisual = scene.cars[scene.race.cars.find(player)]
	# The longest gentle straight ahead of the grid, for distant markings.
	var straight := _straight(track)
	var out := OS.get_environment("SHOTS")
	for q in qualities:
		Quality.set_preset(q)
		for view in views:
			var cam := Camera3D.new()
			add_child(cam)
			cam.fov = 60.0
			match view:
				"chase":
					scene.cam.intro = false
					scene.cam._snap = true
					for i in 30:
						scene.cam.follow(player, 1.0 / 60.0)
					cam.global_transform = scene.cam.global_transform
					cam.fov = scene.cam.fov
				"street_side":
					# Facades across the pavement, the camera at the kerb.
					var at := track.pos(straight + 60.0, 0.0)
					var right := track.tangent(straight + 60.0).cross(Vector3.UP).normalized()
					cam.look_at_from_position(at + Vector3(0, 1.6, 0) + right * 4.0, at + right * 40.0 + track.tangent(straight + 60.0) * 25.0 + Vector3(0, 7.0, 0), Vector3.UP)
					cam.fov = 60.0
				"road_far":
					var eye := track.pos(straight, 2.5) + Vector3(0, 1.2, 0)
					cam.look_at_from_position(eye, track.pos(straight + 120.0, 2.5) + Vector3(0, 1.0, 0), Vector3.UP)
				"car":
					var c := player_visual.global_position
					var fwd := -player_visual.global_basis.z
					var side := player_visual.global_basis.x
					cam.look_at_from_position(c + fwd * 4.2 + side * 3.0 + Vector3(0, 1.3, 0), c + Vector3(0, 0.55, 0), Vector3.UP)
					cam.fov = 45.0
				"car_rear":
					player.braking = true
					player_visual.apply_state(player, track, 1.0 / 60.0)
					var c := player_visual.global_position
					var fwd := -player_visual.global_basis.z
					var side := player_visual.global_basis.x
					cam.look_at_from_position(c - fwd * 5.0 - side * 2.6 + Vector3(0, 1.35, 0), c + Vector3(0, 0.6, 0), Vector3.UP)
					cam.fov = 45.0
				"wheel":
					var w: Node3D = player_visual.wheels.get("wheel_fr", player_visual)
					var at := w.global_position
					var side := player_visual.global_basis.x
					var fwd := -player_visual.global_basis.z
					cam.look_at_from_position(at + side * 1.5 + fwd * 0.55 + Vector3(0, 0.25, 0), at, Vector3.UP)
					cam.fov = 40.0
				"car_front":
					# The grid puts a rival right ahead: only the player's car here.
					for other in scene.cars:
						other.visible = other == player_visual
					var c := player_visual.global_position
					var fwd := -player_visual.global_basis.z
					cam.look_at_from_position(c + fwd * 9.0 + player_visual.global_basis.x * 1.2 + Vector3(0, 0.9, 0), c + Vector3(0, 0.5, 0), Vector3.UP)
					cam.fov = 50.0
				"custom":
					var e := eye_at + Vector3(0, scene.terrain.height_at(eye_at.x, eye_at.z), 0)
					var l := look_at + Vector3(0, scene.terrain.height_at(look_at.x, look_at.z), 0)
					cam.look_at_from_position(e, l, Vector3.UP)
					cam.far = 4000.0
				"seafront", "bay", "bay_race":
					# Vlorë: from the kerb by the waterfront courts, out over
					# the rock armour, with a wave breaking on it.
					var rocks: SeaRocks = scene.sea_rocks
					var best := rocks.spray_points[0]
					var best_d := INF
					for p in rocks.spray_points:
						var rd := track.dist_to(p.x, p.z)
						if rd < best_d:
							best_d = rd
							best = p
					var n := track.nearest(best.x, best.z, 200.0)
					var road := Vector3(track.X[n], best.y, track.Z[n])
					var dir := (best - road).normalized()
					var tangent := Vector3(-dir.z, 0, dir.x)
					var eye := best - dir * 3.5 + Vector3(0, 2.6, 0)
					cam.look_at_from_position(eye, best + dir * 9.0 + tangent * 22.0 + Vector3(0, -0.8, 0), Vector3.UP)
					cam.fov = 62.0
					if view == "bay":
						cam.look_at_from_position(eye + Vector3.UP * 2, best + Vector3(-140, 2, -25), Vector3.UP)
					if view == "bay_race":
						player.s = n * track.ds
						player.v = 42.0
						scene.cam.intro = false
						scene.cam._snap = true
					rocks._spray_t = 0.0
					rocks.update(eye + dir * 30.0, 0.0)
			cam.current = true
			# The race puts the follow probe over the player's car; without it
			# every reflective surface would show the sky alone.
			scene.reflections.update_focus(player_visual.global_position, track.tangent(player.s))
			for i in 14:
				if view == "bay_race":
					player.s = track.mod_s(player.s + player.v / 60.0)
					player_visual.apply_state(player, track, 1.0 / 60.0)
					scene.cam.follow(player, 1.0 / 60.0)
					cam.global_transform = scene.cam.global_transform
					cam.fov = scene.cam.fov
					scene.sky.follow(cam.global_position)
					scene.props.update_vegetation(cam.global_position, -cam.global_basis.z)
					scene.reflections.update_focus(player_visual.global_position, track.tangent(player.s))
				await get_tree().process_frame
			if "--profile-frame" in OS.get_cmdline_user_args():
				await _profile_frame(scene, q, view, env, city)
			get_viewport().get_texture().get_image().save_png("%s/%s_%s_%s.png" % [out, env, q, view])
			var vp := get_viewport().get_viewport_rid()
			print("RENDER STATS %s %s %s: %d primitives, %d draw calls" % [env, q, view,
				RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME),
				RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)])
			cam.queue_free()
			player.braking = false
			for other in scene.cars:
				other.visible = true
	print("RENDER COMPARE: done ", env)
	get_tree().quit()


func _straight(track: RaceTrack) -> float:
	var best := 0.0
	var best_k := INF
	var s := 50.0
	while s < track.L - 250.0:
		var k := 0.0
		var t := 0.0
		while t < 200.0:
			k += absf(track.curv(s + t))
			t += 10.0
		if k < best_k:
			best_k = k
			best = s
		s += 25.0
	return best

## Sample the settled camera without capture readback or warm-up in the timing.
func _profile_frame(scene: RaceScene, tier: String, view := "", env := "", city := "") -> void:
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var cpu := 0.0
	var gpu := 0.0
	var process_ms := 0.0
	var start := 0
	var gpu_frames := []
	for i in 12:
		if i == 4:
			start = Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		if i >= 4:
			cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp)
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
			gpu_frames.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
			process_ms += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	var elapsed_ms := (Time.get_ticks_usec() - start) / 8000.0
	var emitting_slots := 0
	for particle_type in ["CPUParticles3D", "GPUParticles3D"]:
		for emitter in scene.find_children("*", particle_type, true, false):
			if emitter.is_visible_in_tree() and emitter.emitting:
				emitting_slots += emitter.amount
	var slots := 0
	for kind in scene.effects.driving.pools:
		for slot: Dictionary in scene.effects.driving.pools[kind]:
			if slot.node.visible:
				slots += slot.node.amount
	var profile := {
		"tier": tier,
		"view": view,
		"env": env,
		"city": city,
		"gpu_ms_median": WorldProfiler.stats(gpu_frames).get("median", 0.0),
		"gpu_ms_min": WorldProfiler.stats(gpu_frames).get("min", 0.0),
		"hardware": WorldProfiler.hardware(),
		"scale": get_viewport().scaling_3d_scale,
		"size": str(get_viewport().get_visible_rect().size),
		"emitting_slots": emitting_slots,
		"driving_particle_slots_visible": slots,
		"elapsed_ms": elapsed_ms,
		"render_cpu_ms": cpu / 8.0,
		"gpu_ms": gpu / 8.0,
		"process_ms": process_ms / 8.0,
		"objects": RenderingServer.viewport_get_render_info(vp,
			RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME),
		"video_bytes": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED),
		"texture_bytes": Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED),
		"shadow_m": scene.sky.sun.directional_shadow_max_distance,
	}
	if "--probe-cost" in OS.get_cmdline_user_args() and scene.reflections.follow.visible:
		# One follow-probe re-render (what the race pays every probe_step
		# metres): GPU time over the settled median, summed over the frames
		# the probe takes to render.
		var settled := float(profile.gpu_ms_median)
		var probe := scene.reflections.follow
		var away := probe.global_position + Vector3(float(Quality.p.probe_step) * 1.01, 0.0, 0.0)
		scene.reflections.update_focus(away - Vector3(0.0, RaceReflections.FOLLOW_HEIGHT, 0.0), Vector3.FORWARD)
		var extra := 0.0
		var frames := []
		for i in 10:
			await RenderingServer.frame_post_draw
			var g := RenderingServer.viewport_get_measured_render_time_gpu(vp)
			frames.append(snappedf(g, 0.1))
			extra += maxf(0.0, g - settled)
		profile.probe_update_extra_ms = extra
		profile.probe_update_frames_ms = frames
	print("FRAME_PROFILE ", JSON.stringify(profile))
	RenderingServer.viewport_set_measure_render_time(vp, false)
