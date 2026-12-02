class_name ArenaScene
extends Node3D
## Points mode: the walled oval, its cars, the camera, sound and UI around
## the Arena simulation. States: countdown -> play -> over -> results.

const DT := 1.0 / 60.0
const GROUND_SHADER := preload("res://shaders/skanderbeg_tiles.gdshader")
const TILE_DIR := "res://assets/textures/skanderbeg_tiles/"
const SLAB_SIZE := 1.0           # metres per paving slab; a car is about 4.4 m
const TILE_GRID := 5.0           # slabs along each side of the tile texture
const SHADOW_DIST := 55.0        # tight cascade: crisp contact shadows on phones
const MAX_STEPS := 3
const WALL_HEIGHT := 1.5
const OVER_TIME := 3.2           # seconds between time up and the results
const STATUE_SCALE := 2.4        # the bronze, larger than life on the square
const ARENA_SPACE := 0.35        # reverb amount (Sfx.set_mix) inside the walled square
const STATUE_PLINTH := 4.0
## The bronze is ~7.7 x 17.7 m at STATUE_SCALE (long along z): the plinth holds
## all four hooves, on a broad step that still fits inside Arena.ISLAND.
const PLINTH_SIZE := Vector2(10.6, 20.8)
const STEP_SIZE := Vector2(13.6, 24.4)
const STEP_HEIGHT := 0.6
const CORNICE := 0.4
const SURROUNDINGS := 280.0      # paving beyond the wall, out to the landmarks
const BERM := 10.0               # outside the wall the bank falls back to the level
const OVAL_SEGMENTS := 160

var city_id: String
var arena: Arena
var player: ArenaCar
var cars: Array[CarVisual] = []
var driving: FxVisual.DrivingParticles
var _driving_visuals := {}
var _wall_contacts := {}
var pads: Array[Sprite3D] = []
var cam: Camera3D
var statue: Node3D
## Weapons, bursts and wrecks, from the race's fixed pools (FxVisual.setup_world).
var effects: FxVisual
## Each car as it stood before the latest step: cars are drawn between that
## and the step, as RenderPose does in a race, so the 60 Hz steps never show
## (the slow motion after time-up runs one step every few frames).
var _previous: Array[Dictionary] = []
## Each car's drawn pose this frame (_pose), the same dictionaries every frame.
var _poses: Array[Dictionary] = []
var hud: ArenaHud
var input: RaceInput
var pause_ui: Control
var state := "countdown"
var paused := false
var acc := 0.0
var cd_t := 3.2
var cd_n := 4
var over_t := 0.0
var _hurry_said := false
var _cam_h := 0.0
var _cam_snap := true
var _kick := Vector2.ZERO
var _kick_v := Vector2.ZERO
var _snd_t := {}


## Set by Game.goto before the scene enters the tree: build the square a step
## a frame so the loading screen keeps moving (RaceScene does the same).
var staged := false
var is_built := false
signal built


func _ready() -> void:
	city_id = Data.points_city(str(Game.race_opts.city))
	if staged:
		set_process(false)
		set_process_unhandled_input(false)
	await _build_world()
	var seed_value := randi() % 100000
	var minutes := float(Game.race_opts.get("points_minutes", 2))
	for a in Game.launch_options():
		if a.begins_with("--seed="):
			seed_value = int(a.substr(7))
		elif a.begins_with("--minutes="):
			minutes = maxf(0.1, float(a.substr(10)))
	arena = Arena.new({"seed": seed_value, "time": minutes * 60.0, "diff": int(Game.race_opts.diff),
		"player_name": Settings.display_name(), "player_car": str(Game.race_opts.car),
		"player_model": str(Game.race_opts.model)})
	player = arena.player
	if "--auto" in Game.launch_options():
		player.autopilot = true
	print("ARENA seed=%d minutes=%.1f diff=%d car=%s model=%s" % [seed_value, minutes, int(Game.race_opts.diff), str(Game.race_opts.car), str(Game.race_opts.model)])
	for c in arena.cars:
		var visual := CarVisual.new()
		add_child(visual)
		visual.setup(c.def, (Color.html(c.def.color) if c.is_player else c.color), c.is_player, Game.cosmetics() if c.is_player else {})
		visual.enable_ram()
		visual.apply_world(c, DT)
		cars.append(visual)
		_driving_visuals[c] = visual
		_previous.append({})
	driving = FxVisual.DrivingParticles.new(self, FxVisual.POOL_CAPS, FxVisual._glow_texture())
	Quality.budget_changed.connect(driving.reset)
	effects = FxVisual.new()
	effects.name = "Effects"
	add_child(effects)
	effects.setup_world()
	for p in arena.pickups:
		var sprite := Sprite3D.new()
		sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sprite.shaded = false
		sprite.pixel_size = 0.011
		sprite.position = Vector3(float(p.x), 1.5 + Arena.ground(Vector2(float(p.x), float(p.z))), float(p.z))
		sprite.texture = PowerupIcons.texture(str(p.type))
		add_child(sprite)
		pads.append(sprite)
	cam = Camera3D.new()
	cam.near = 0.3
	cam.far = 900.0
	cam.fov = 66.0
	add_child(cam)
	cam.current = true
	_build_ui()
	_follow_camera(0.0)
	set_process(true)
	set_process_unhandled_input(true)
	is_built = true
	built.emit()


## A staged build's step: report how far it got and let a frame draw.
func _stage(progress: float) -> void:
	if not staged:
		return
	Game.report_build(progress)
	await get_tree().process_frame


# ------------------------------------------------------------------ world
func _build_world() -> void:
	var environment := Environment.new()
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	# Golden hour: deep blue overhead, warm haze at the horizon. The polished
	# slabs reflect this sky, so it is what gives the stone its sheen.
	sky_material.sky_top_color = Color(0.22, 0.4, 0.72)
	sky_material.sky_horizon_color = Color(0.84, 0.72, 0.6)
	sky_material.sky_curve = 0.12
	sky_material.ground_horizon_color = Color(0.74, 0.66, 0.56)
	sky_material.ground_bottom_color = Color(0.32, 0.3, 0.28)
	sky_material.sun_angle_max = 20.0
	sky_material.sun_curve = 0.1
	if city_id == "vlore":
		var panorama := PanoramaSkyMaterial.new()
		panorama.panorama = load("res://assets/hdri/sky_day.hdr")
		panorama.energy_multiplier = 0.58
		sky.sky_material = panorama
	else:
		sky.sky_material = sky_material
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	# Mostly warm fill, a little of the sky's blue: the stone keeps its colours.
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.84, 0.8, 0.76)
	environment.ambient_light_sky_contribution = 0.35
	environment.ambient_light_energy = 0.75
	if city_id == "vlore":
		environment.ambient_light_color = Color(0.71, 0.78, 0.86)
		environment.ambient_light_energy = 0.42
		environment.ambient_light_sky_contribution = 0.18
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	# Depth fog: nothing on the cars, the far paving melts into the warm horizon.
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_light_color = Color(0.78, 0.7, 0.62)
	environment.fog_light_energy = 1.0
	environment.fog_density = 0.55
	environment.fog_depth_begin = 90.0
	environment.fog_depth_end = 420.0
	environment.fog_depth_curve = 1.4
	environment.fog_sky_affect = 0.25
	environment.fog_aerial_perspective = 0.35
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.glow_enabled = bool(Quality.p.glow)
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	# Low, warm sun (22 degrees up): long shadows and a glancing sheen on the slabs.
	sun.rotation_degrees = Vector3(-22.0, 38.0, 0.0)
	sun.light_color = Color(1.0, 0.84, 0.66)
	if city_id == "vlore":
		sun.rotation_degrees = Vector3(-38, 62, 0)
		sun.light_color = Color(1.0, 0.94, 0.84)
		environment.fog_light_color = Color(0.68, 0.77, 0.86)
	sun.light_energy = 1.05 if city_id == "vlore" else 1.45
	sun.light_specular = 0.8
	sun.shadow_enabled = true
	Quality.apply_sun(sun)
	# Two splits at most on phones; one orthographic map on the lower presets.
	sun.directional_shadow_mode = (DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		if int(Quality.p.shadow_splits) >= 2 else DirectionalLight3D.SHADOW_ORTHOGONAL)
	sun.directional_shadow_split_1 = 0.3
	sun.directional_shadow_blend_splits = false
	sun.directional_shadow_max_distance = SHADOW_DIST
	add_child(sun)
	# The square's paving, with room outside the wall so the horizon is not a cliff.
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2((Arena.HALF_X + SURROUNDINGS) * 2.0, (Arena.HALF_Z + SURROUNDINGS) * 2.0)
	ground.mesh = plane
	# Honed limestone slabs, each turned and toned on its own, damp in patches.
	var paving := ShaderMaterial.new()
	if city_id == "vlore":
		paving.shader = preload("res://shaders/flag_square.gdshader")
		paving.set_shader_parameter("albedo_tex", load("res://assets/textures/museum_marble_diff.jpg"))
		paving.set_shader_parameter("normal_tex", load("res://assets/textures/museum_marble_nor.jpg"))
		paving.set_shader_parameter("roughness_tex", load("res://assets/textures/museum_marble_rough.jpg"))
		paving.set_shader_parameter("island_radius", Arena.ISLAND)
	else:
		paving.shader = GROUND_SHADER
		paving.set_shader_parameter("albedo_tex", load(TILE_DIR + "skanderbeg_tiles_diff_1k.jpg"))
		paving.set_shader_parameter("roughness_tex", load(TILE_DIR + "skanderbeg_tiles_rough_1k.jpg"))
		paving.set_shader_parameter("normal_tex", load(TILE_DIR + "skanderbeg_tiles_nor_gl_1k.jpg"))
		paving.set_shader_parameter("sub_grid_divisions", TILE_GRID)
		paving.set_shader_parameter("tile_scale", 1.0 / (SLAB_SIZE * TILE_GRID))
	ground.material_override = paving
	ground.name = "SquarePaving"
	add_child(ground)
	# The banked lip round the oval, in the same stone (the shaders tile in
	# world space, so the joints run on across the seam).
	var bank := MeshInstance3D.new()
	bank.name = "SquareBank"
	bank.mesh = _bank_mesh()
	bank.material_override = paving
	add_child(bank)
	add_child(_wall_mesh())
	await _stage(0.35)
	# The island in the middle carries the statue.
	var island := MeshInstance3D.new()
	var drum := CylinderMesh.new()
	drum.top_radius = Arena.ISLAND
	drum.bottom_radius = Arena.ISLAND
	drum.height = 1.0
	drum.radial_segments = 48
	island.mesh = drum
	island.position.y = 0.5
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.5, 0.48, 0.46)
	stone.albedo_texture = load("res://assets/landmarks/plinth_stone.jpg")
	stone.uv1_triplanar = true
	stone.uv1_scale = Vector3(0.17, 0.17, 0.17)
	island.material_override = stone
	add_child(island)
	if city_id == "vlore":
		var turf := MeshInstance3D.new()
		var lawn := CylinderMesh.new()
		lawn.top_radius = Arena.ISLAND - 0.42
		lawn.bottom_radius = lawn.top_radius
		lawn.height = 0.08
		lawn.radial_segments = drum.radial_segments
		turf.mesh = lawn
		turf.position.y = 1.0
		var grass := StandardMaterial3D.new()
		grass.albedo_texture = preload("res://assets/textures/grass_diff.jpg")
		grass.uv1_triplanar = true
		grass.uv1_scale = Vector3.ONE * 0.36
		grass.albedo_color = Color("#698254")
		grass.roughness = 0.96
		turf.material_override = grass
		add_child(turf)
		statue = IndependenceMonument.new()
		statue.name = "IndependenceMonument"
		statue.position.y = 1.08
		statue.rotation_degrees.y = IndependenceMonument.ARENA_YAW
		add_child(statue)
	else:
		_build_skanderbeg(stone)
	await _stage(0.65)
	var surroundings := ArenaSurroundings.new()
	surroundings.name = "Surroundings"
	add_child(surroundings)
	surroundings.build(Arena.HALF_X, Arena.HALF_Z, city_id)
	await _stage(0.9)


func _build_skanderbeg(stone: StandardMaterial3D) -> void:
	# Skanderbeg on a tall plinth, well above the cars, the landmark of the square:
	# a broad step, the block, and a cornice the horse stands on.
	var top := 1.0
	for part in [[STEP_SIZE, STEP_HEIGHT, "PlinthStep"], [PLINTH_SIZE, STATUE_PLINTH, "Plinth"],
			[PLINTH_SIZE + Vector2(0.8, 0.8), CORNICE, "PlinthCornice"]]:
		var size: Vector2 = part[0]
		var height: float = part[1]
		var block := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(size.x, height, size.y)
		block.mesh = box
		block.name = part[2]
		block.position.y = top + height * 0.5
		block.material_override = stone
		add_child(block)
		top += height
	var statue_scene: PackedScene = load("res://assets/landmarks/skanderbeg_approx.glb")
	if statue_scene != null:
		statue = statue_scene.instantiate() as Node3D
		statue.name = "Skanderbeg"
		statue.position.y = top
		statue.scale = Vector3.ONE * STATUE_SCALE
		add_child(statue)


## The oval of Arena.wall(), closed, counter-clockwise seen from above.
static func oval_outline(segments := OVAL_SEGMENTS) -> PackedVector2Array:
	var outline := PackedVector2Array()
	for i in segments:
		var angle := TAU * i / segments
		outline.append(Vector2(cos(angle) * Arena.HALF_X, sin(angle) * Arena.HALF_Z))
	return outline


## The bank: rings stepped in from the wall over Arena.BANK at Arena.ground()
## heights, then a short berm back down to the level outside the wall.
func _bank_mesh() -> ArrayMesh:
	var outline := oval_outline()
	var offsets := [-BERM, 0.0]       # negative: outside the wall
	for k in 7:
		offsets.append(Arena.BANK * (k + 1) / 6.0)   # the last ring is past the bank: level
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := []
	for t: float in offsets:
		var ring := []
		for p in outline:
			var inward := -(Arena.wall(p).n as Vector2)
			var q := p + inward * t
			var y := Arena.RIM * (1.0 + t / BERM) if t < 0.0 else (Arena.RIM if t == 0.0 else Arena.ground(q))
			ring.append(Vector3(q.x, y, q.y))
		rings.append(ring)
	for r in rings.size() - 1:
		var outer: Array = rings[r]
		var inner: Array = rings[r + 1]
		for i in outline.size():
			var j := (i + 1) % outline.size()
			for v in [outer[i], inner[i], outer[j], outer[j], inner[i], inner[j]]:
				st.set_uv(Vector2((v as Vector3).x, (v as Vector3).z))
				st.add_vertex(v)
	st.generate_normals()
	st.generate_tangents()
	return st.commit()


## The barrier round the oval of Arena.wall(), its foot on the rim of the bank.
func _wall_mesh() -> MeshInstance3D:
	var outline := oval_outline()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var run := 0.0
	var foot := Arena.RIM - 0.05
	var top := Arena.RIM + WALL_HEIGHT
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var length := a.distance_to(b)
		var out := Arena.wall((a + b) * 0.5).n as Vector2
		var normal := Vector3(-out.x, 0.0, -out.y)
		var quad := [Vector3(a.x, foot, a.y), Vector3(b.x, foot, b.y), Vector3(b.x, top, b.y), Vector3(a.x, top, a.y)]
		var uvs := [Vector2(run / 6.0, 1.0), Vector2((run + length) / 6.0, 1.0), Vector2((run + length) / 6.0, 0.0), Vector2(run / 6.0, 0.0)]
		for index in [0, 1, 2, 0, 2, 3]:
			st.set_color(Color.WHITE)
			st.set_normal(normal)
			st.set_uv(uvs[index])
			st.add_vertex(quad[index])
		if city_id == "vlore":
			var outside := -normal * 0.48
			var top_a := Vector3(a.x, top, a.y)
			var top_b := Vector3(b.x, top, b.y)
			LandmarkKit.quad_facing(st, top_a, top_b, top_b + outside, top_a + outside, Color.WHITE, Vector3.UP)
		run += length
	var mesh := MeshInstance3D.new()
	mesh.name = "Wall"
	mesh.mesh = st.commit()
	var material := StandardMaterial3D.new()
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	if city_id == "vlore":
		material.albedo_texture = preload("res://assets/textures/concrete_wall_diff.jpg")
		material.normal_enabled = true
		material.normal_texture = preload("res://assets/textures/concrete_wall_nor.jpg")
		material.normal_scale = 0.45
		material.uv1_triplanar = true
		material.uv1_scale = Vector3.ONE * 0.32
		material.roughness = 0.86
	else:
		material.albedo_texture = _stripes()
		material.roughness = 0.7
		material.emission_enabled = true
		material.emission = Color(0.9, 0.15, 0.3)
		material.emission_energy_multiplier = 0.25
	mesh.material_override = material
	return mesh


func _stripes() -> ImageTexture:
	var image := Image.create(64, 16, false, Image.FORMAT_RGB8)
	for x in 64:
		for y in 16:
			image.set_pixel(x, y, Color(0.92, 0.16, 0.24) if (x + y) % 32 < 16 else Color(0.94, 0.94, 0.94))
	# Mipmapped: unfiltered, the stripes shimmer along the far wall.
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


# ------------------------------------------------------------------ ui
func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var safe := UiTheme.safe_area(layer)
	safe.process_mode = Node.PROCESS_MODE_PAUSABLE
	input = RaceInput.new()
	input.show_boost = false
	safe.add_child(input)
	input.bind(player, arena)
	hud = ArenaHud.new()
	safe.add_child(hud)
	hud.setup(arena, player)
	input.bind_inventory(hud._slots)
	input.inventory_selected.connect(_select_slot)
	input.inventory_hold_changed.connect(hud.inventory_hold)
	hud.slot_selected.connect(_select_slot)
	hud.pause_pressed.connect(toggle_pause)
	pause_ui = Control.new()
	pause_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pause_ui.theme = UiTheme.theme()
	pause_ui.visible = false
	pause_ui.process_mode = Node.PROCESS_MODE_ALWAYS
	layer.add_child(pause_ui)
	pause_ui.add_child(UiTheme.shade(0.7))
	var box := UiTheme.panel(22)
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	box.offset_left = -200
	box.offset_right = 200
	box.offset_top = -150
	box.offset_bottom = 150
	UiTheme.safe_area(pause_ui).add_child(box)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(column)
	column.add_child(UiTheme.headline(Data.t("pause.title"), 64))
	var resume := UiTheme.button(Data.t("pause.resume"), UiTheme.CYAN.darkened(0.4))
	resume.pressed.connect(func() -> void: Sfx.ui_click(); toggle_pause())
	column.add_child(resume)
	var quit := UiTheme.button(Data.t("pause.quit"))
	quit.pressed.connect(func() -> void:
		Sfx.ui_back()
		get_tree().paused = false
		Sfx.stop_loops()
		Game.goto("menu"))
	column.add_child(quit)


func _select_slot(index: int) -> void:
	if index > 0 and index < player.slots.size():
		player.ctrl.select = index
	elif index == 0 and player.slots.size() > 1:
		player.ctrl.cycle = true


func toggle_pause() -> void:
	if state in ["over", "results"]:
		return
	paused = not paused
	get_tree().paused = paused
	pause_ui.visible = paused
	input.reset_controls()
	input.visible = not paused
	if paused:
		Sfx.stop_loops()
	else:
		input.resume_controls()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		toggle_pause()


func _exit_tree() -> void:
	get_tree().paused = false
	Sfx.stop_loops()


# ------------------------------------------------------------------ frame
## How fast the round runs `since` seconds after the clock ran out.
static func over_time_scale(since: float) -> float:
	return RaceScene.finish_time_scale(since)


func _process(dt: float) -> void:
	if paused:
		return
	var elapsed := clampf(dt, 0.0, 0.1)
	input.set_driving_enabled(state == "play")
	input.poll(elapsed)
	match state:
		"countdown":
			cd_t -= elapsed
			var n := int(ceil(cd_t))
			if n != cd_n and n >= 1 and n <= 3:
				cd_n = n
				hud.center(str(n), Data.t("arena.goal"), 0.9)
				Sfx.play("beep", "UI", -4.0)
				Announcer.say(str(n))
			if cd_t <= 0.0:
				arena.started = true
				arena.time = 0.0
				state = "play"
				acc = 0.0
				hud.center(Data.t("race.go"), "", 1.0)
				Sfx.play("go", "UI", -2.0)
				Announcer.say("go")
		"play", "over":
			if state == "play":
				input.apply(player)
			else:
				over_t += elapsed
				elapsed *= over_time_scale(over_t)
			acc += elapsed
			var steps := 0
			while acc >= DT and steps < MAX_STEPS:
				for i in arena.cars.size():
					_capture_into(_previous[i], arena.cars[i])
				arena.step(DT)
				acc -= DT
				steps += 1
			acc = minf(acc, DT)
			_events()
			if state == "play" and not _hurry_said and arena.time_limit >= 60.0 and arena.time_left() <= 30.0:
				_hurry_said = true
				Announcer.say("hurry_up")
			if state == "over" and over_t >= OVER_TIME:
				_show_results()
				return
	var alpha := clampf(acc / DT, 0.0, 1.0) if state in ["play", "over"] else 1.0
	var player_pose := {}
	for i in cars.size():
		var pose := _pose(i, alpha)
		cars[i].apply_world(arena.cars[i], dt, pose)
		if arena.cars[i] == player:
			player_pose = pose
		if arena.cars[i].scrape <= 0.0:
			_wall_contacts.erase(arena.cars[i])
	for i in pads.size():
		var p: Dictionary = arena.pickups[i]
		pads[i].visible = bool(p.alive)
		pads[i].position.y = 1.5 + Arena.ground(Vector2(float(p.x), float(p.z))) + 0.18 * sin(arena.time * 2.4 + i)
	_draw_weapons(alpha)
	_follow_camera(dt, player_pose)
	driving.update(arena.cars, _driving_visuals, cam.global_position, elapsed, state == "play", false, _wall_contacts)
	_engine_audio()
	Sfx.listener_pos = cam.global_position
	# The walled square and its grandstands give a constant, modest echo.
	Sfx.set_mix(Sfx.danger_of(player) if state != "over" else 0.0, ARENA_SPACE)


# ------------------------------------------------------------------ weapons
func _capture(c: ArenaCar) -> Dictionary:
	return _capture_into({}, c)


## Written into the car's own dictionary every step: no allocation.
static func _capture_into(out: Dictionary, c: ArenaCar) -> Dictionary:
	out.x = c.x
	out.z = c.z
	out.h = c.h
	out.hop = c.hop
	out.wreck_t = c.wreck_t
	return out


## Car `i` drawn `alpha` of the way from its previous step to its latest;
## empty (draw the state itself) before the first step and across a respawn.
func _pose(i: int, alpha: float) -> Dictionary:
	var c: ArenaCar = arena.cars[i]
	var before: Dictionary = _previous[i]
	# One dictionary per car, reused every frame; cleared means "the state".
	while _poses.size() <= i:
		_poses.append({})
	var out: Dictionary = _poses[i]
	if before.is_empty() or (float(before.wreck_t) > 0.0 and c.wreck_t <= 0.0) \
			or Vector2(float(before.x), float(before.z)).distance_to(c.at()) > 10.0:
		out.clear()
		return out
	out.x = lerpf(float(before.x), c.x, alpha)
	out.z = lerpf(float(before.z), c.z, alpha)
	out.h = lerp_angle(float(before.h), c.h, alpha)
	out.hop = lerpf(float(before.hop), c.hop, alpha)
	return out


## Hand the square's weapons to the pools, each drawn back along its flight
## by the part of a step the cars have not reached yet.
func _draw_weapons(alpha: float) -> void:
	if arena.projs.is_empty() and arena.mines.is_empty() and arena.domes.is_empty():
		effects.world_units = FxVisual.NO_UNITS
		return
	var lag := (1.0 - alpha) * DT
	var units: Array = []
	for p: Dictionary in arena.projs:
		var at := Vector2(float(p.x) - float(p.vx) * lag, float(p.z) - float(p.vz) * lag)
		var high := 1.2 if p.kind == "eagle" else 0.8
		units.append({"id": p.id, "key": str(p.kind), "pos": Vector3(at.x, high + Arena.ground(at), at.y),
			"fwd": Vector3(float(p.vx), 0.0, float(p.vz)), "threat": int(p.target_id) == player.id})
	for m: Dictionary in arena.mines:
		var at := Vector2(float(m.x), float(m.z))
		var lift := 0.0
		var flying := float(m.fly) > 0.0
		if flying:
			at -= Vector2(float(m.vx), float(m.vz)) * lag
			lift = 1.5 * sin(PI * clampf((float(m.fly) + lag) / 0.65, 0.0, 1.0))
		units.append({"id": m.id, "key": str(m.kind), "pos": Vector3(at.x, Arena.ground(at) + (0.18 if m.kind == "mine" else 0.02) + lift, at.y),
			"up": Arena.ground_normal(at), "armed": not flying and float(m.arm) <= 0.0})
	for dm: Dictionary in arena.domes:
		var at := Vector2(float(dm.x), float(dm.z))
		units.append({"id": dm.id, "key": "dome", "pos": Vector3(at.x, Arena.ground(at), at.y), "warn": float(dm.warn), "r": float(dm.r)})
	effects.world_units = units


## `pose`: where the player's car is drawn this frame (_pose), if anywhere
## other than its latest step.
func _follow_camera(dt: float, pose: Dictionary = {}) -> void:
	# Behind the car, turning after it a little late; a blow knocks it aside.
	_kick_v += (-_kick * 150.0 - _kick_v * 9.0) * dt
	_kick += _kick_v * dt
	var at := Vector2(float(pose.get("x", player.x)), float(pose.get("z", player.z)))
	var heading := float(pose.get("h", player.h))
	_cam_h = heading if _cam_snap else lerp_angle(_cam_h, heading, 1.0 - exp(-dt * 4.5))
	_cam_snap = false
	var forward := Vector3(-sin(_cam_h), 0.0, cos(_cam_h))
	var car := Vector3(at.x, float(pose.get("hop", player.hop)) + Arena.ground(at), at.y)
	var back := 8.6 + (1.4 if player.nitro_t > 0.0 or player.ram_t > 0.0 else 0.0)
	cam.global_position = car - forward * back + Vector3(_kick.x, 3.5, _kick.y)
	cam.look_at(car + forward * 6.0 + Vector3.UP * 1.0, Vector3.UP)
	var want := 66.0 + clampf(absf(player.v) / 40.0, 0.0, 1.0) * 10.0 + (8.0 if player.nitro_t > 0.0 or player.ram_t > 0.0 else 0.0)
	cam.fov = lerpf(cam.fov, want, 1.0 - exp(-dt * 4.0))


func _kick_camera(direction: Vector2, amount: float) -> void:
	_kick_v = (_kick_v + direction.normalized() * amount * 9.0).limit_length(13.0)


func _engine_audio() -> void:
	var alive := player.wreck_t <= 0.0 and state != "over"
	var ratio := clampf(absf(player.v) / (float(player.def.vmax) * Arena.SPEED), 0.0, 1.3)
	if not alive:
		Sfx.set_loop("engine_loop", "Engine", 0.0)
		Sfx.set_loop("engine_idle_loop", "Engine", 0.0)
	else:
		Sfx.set_loop("engine_loop", "Engine", clampf(0.15 + ratio * 0.6, 0.0, 0.8) * (1.0 if player.gas_on else 0.55), 0.7 + ratio * 1.1)
		Sfx.set_loop("engine_idle_loop", "Engine", clampf(0.4 - ratio * 0.6, 0.0, 0.4), 1.0)
	Sfx.set_loop("screech_loop", "Tyres", clampf(player.drift * 0.8, 0.0, 0.7) if alive else 0.0, 0.9 + ratio * 0.2)
	Sfx.set_loop("scrape_loop", "Impacts", clampf(player.scrape * 0.5, 0.0, 0.3), 1.0)


func _limited(key: String, gap: float) -> bool:
	var now := Time.get_ticks_msec() * 0.001
	if float(_snd_t.get(key, -100.0)) + gap > now:
		return false
	_snd_t[key] = now
	return true


func _at(e: Dictionary) -> Vector3:
	var x := float(e.get("x", 0.0))
	var z := float(e.get("z", 0.0))
	return Vector3(x, 0.8 + Arena.ground(Vector2(x, z)), z)


func _events() -> void:
	for e in arena.take_events():
		var c: ArenaCar = e.get("car")
		match str(e.t):
			"score":
				var victim: ArenaCar = e.victim
				if bool(e.get("guarded", false)):
					# A ram into a spiked shield: it ripples where the rammer struck.
					var d2: Vector2 = e.dir
					cars[arena.cars.find(victim)].shield_hit(Vector3(d2.x, 0.0, d2.y))
				Sfx.play_at("impact_hard" if float(e.imp) > 10.0 else "impact_soft", _at(e), "Impacts", -2.0)
				if c == player:
					hud.pop("+%d" % int(e.pts))
					hud.feed(Data.t("arena.hit", [victim.name, int(e.pts)]) + (" ×%d" % int(e.combo) if int(e.combo) > 1 else ""), Data.pw_col("ram") if bool(e.ram) else UiTheme.AMBER)
					_kick_camera(-(e.dir as Vector2), 0.35)
					Sfx.haptic("score")
				elif victim == player:
					hud.flash(UiTheme.RED, 0.3)
					hud.feed(Data.t("arena.hit_by", c.name), UiTheme.RED)
					_kick_camera(e.dir, 0.9 if bool(e.ram) else 0.6)
					Sfx.haptic("hit")
			"wreck":
				Sfx.play_at("wreck", _at(e), "Impacts", 0.0)
				var by: ArenaCar = e.by
				var wrecked: CarVisual = cars[arena.cars.find(c)]
				var blow := Vector2.ZERO
				if by != null and by != c:
					var away := (c.at() - by.at()).normalized()
					blow = Vector2(away.dot(c.right()), away.dot(c.forward()))
				wrecked.wrecked(blow)
				effects.wreck(wrecked, Arena.WRECK_TIME)
				if c == player:
					hud.center(Data.t("race.wrecked.title"), Data.t("race.wrecked.sub"), 2.0)
					hud.flash(Color(1.0, 0.47, 0.12), 0.5)
					Sfx.haptic("wreck")
					Music.duck(0.3, 2.0)
				elif by == player:
					Announcer.say("target_destroyed")
					hud.pop("+%d" % int(e.pts))
					hud.feed(Data.t("arena.wrecked", [c.name, int(e.pts)]), UiTheme.AMBER)
			"pickup":
				if c == player:
					Sfx.play("pickup", "Pickups", -3.0)
					hud.feed("+ " + Data.pw_name(str(e.type)), Data.pw_col(str(e.type)))
				pads[arena.pickups.find(e.p)].visible = false
				effects.pickup_burst(Vector3(float(e.p.x), Arena.ground(Vector2(float(e.p.x), float(e.p.z))), float(e.p.z)), Data.pw_col(str(e.type)))
			"pickup_back":
				var pad := pads[arena.pickups.find(e.p)]
				pad.texture = PowerupIcons.texture(str(e.p.type))
				# Springs up in place instead of blinking in.
				pad.scale = Vector3.ONE * 0.05
				pad.create_tween().tween_property(pad, "scale", Vector3.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			"fire":
				var sound: String = {"ram": "barge", "nitro": "nitro", "shield": "shield", "repair": "repair", "eagle": "fire_eagle",
					"bolt": "fire_bolt", "cluster": "fire_bolt", "barge": "barge", "mine": "mine_drop", "oil": "mine_drop", "shock": "zap"}.get(str(e.type), "fire_bolt")
				Sfx.play_at(sound, _at(e), "Pickups", -2.0)
				if c == player:
					Sfx.haptic("fire")
			"wall":
				_wall_contacts[c] = Vector3(e.x, 0.35 + Arena.ground(Vector2(e.x, e.z)), e.z)
				if c == player and _limited("wall", 0.4):
					Sfx.play("wall_impact", "Impacts", -4.0)
					_kick_camera(e.dir, minf(0.5, float(e.imp) / 40.0))
					Sfx.haptic("wall")
			"bump":
				if (e.a == player or e.b == player) and _limited("bump", 0.2):
					Sfx.play("impact_soft", "Impacts", -6.0)
			"respawn":
				if c == player:
					Sfx.play("respawn", "Pickups", -6.0)
					_cam_snap = true
			"cycle":
				if c == player:
					Sfx.ui_click()
			"hit":
				var by: ArenaCar = e.by
				Sfx.play_at("impact_hard", _at(e), "Impacts", -3.0)
				if c == player:
					hud.flash(UiTheme.RED, 0.3)
					hud.feed(Data.t("arena.weapon_hit_you", [by.name if by != null else "?", Data.pw_name(str(e.kind))]), UiTheme.RED)
					_kick_camera(e.dir, 0.6)
					Sfx.haptic("hit")
				elif by == player and int(e.pts) > 0:
					hud.pop("+%d" % int(e.pts))
					hud.feed(Data.t("arena.weapon_hit", [Data.pw_name(str(e.kind)), c.name, int(e.pts)]), Data.pw_col(str(e.kind)))
			"blocked":
				Sfx.play_at("shield", _at(e), "Pickups", -6.0)
				var guarded: CarVisual = cars[arena.cars.find(c)]
				var by_car: ArenaCar = e.get("by")
				guarded.shield_hit(guarded.global_position - cars[arena.cars.find(by_car)].global_position if by_car != null and by_car != c else Vector3.ZERO)
				if c == player:
					hud.feed(Data.t("race.blocked.shield"), Data.pw_col("shield"))
			"boom":
				var big: bool = e.kind in ["eagle", "mine"]
				effects.boom(_at(e), Data.pw_col(str(e.kind)), 3.0 if big else 1.4, 0.45 if big else 0.3)
				Sfx.play_at("boom" if e.kind in ["eagle", "mine"] else "impact_hard", _at(e), "Impacts", -4.0)
			"zap":
				effects.boom(_at(e), Data.pw_col("shock"), 2.2, 0.4)
				Sfx.play_at("zap", _at(e), "Impacts", -4.0)
			"slip":
				Sfx.play_at("impact_soft", _at(e), "Tyres", -4.0)
			"barge":
				# The ring spreads to the barge's reach (0.6 + 2.4 r metres).
				effects.boom(_at(e), Data.pw_col("barge"), (Arena.BARGE_REACH - 0.6) / 2.4, 0.55)
			"shock":
				if e.target == player:
					hud.center(Data.t("race.storm.title"), Data.t("race.storm.sub"), 1.6)
			"denied":
				if c == player:
					Sfx.play("denied", "UI", -8.0)
			"timeup":
				state = "over"
				over_t = 0.0
				input.set_driving_enabled(false)
				input.hide()
				hud.center(Data.t("arena.time_up"), Data.ordinal(player.place) + "!", OVER_TIME)
				Sfx.play("finish", "UI", -2.0)
				Announcer.say("time_over")
				Announcer.say(Announcer.arena_line(player, arena.order))


func _show_results() -> void:
	state = "results"
	Sfx.stop_loops()
	var rows := []
	for c in arena.order:
		rows.append({"name": c.name, "color": c.color.to_html(false), "is_player": c == player, "score": c.score, "hits": c.hits_n, "wrecks": c.kills})
	Game.finish_race({"mode": "points", "city": city_id, "place": player.place, "n": arena.cars.size(), "score": player.score, "rows": rows})
