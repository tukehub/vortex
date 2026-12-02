class_name RaceScene
extends Node3D
## One race: builds the city, runs the simulation at a fixed 60 Hz step,
## drives car visuals, camera, HUD, audio, pause and the finish hand-off.
## States: intro -> countdown -> race -> finish -> results.

const DT := 1.0 / 60.0
const MAX_CATCHUP_STEPS := 3
const RenderPose = preload("res://scripts/game/render_pose.gd")
const CombatFeedback = preload("res://scripts/ui/combat_feedback.gd")
const RouteGuide = preload("res://scripts/sim/route_guide.gd")
const RouteSigns = preload("res://scripts/world/route_signs.gd")
const SpeedFeedback = preload("res://scripts/game/speed_feedback.gd")
var speed_feedback: SpeedFeedback

var city_id := "tirane"
var env_id := "night"
var track: RaceTrack
var race: Race
var player: CarState
var cars: Array[CarVisual] = []
var sky: SkyEnv
var terrain: Terrain
## Open water (Vlorë's bay); null for inland cities.
var sea: Sea
var sea_rocks: SeaRocks
var road: RoadMesh
var route_guide: RouteGuide
var cam: ChaseCam
var views: RaceViews
var hud: Hud
var input: RaceInput
var effects: FxVisual
var buildings: Buildings
## A city's river (river.json) and its traditional quarters (houses.json).
var river: CityRiver
var quarters: OldQuarter
## Vlorë's boulevard past the Muradie Mosque as a city street (boulevard.json).
var boulevard: VloreBoulevard
## Vlorë's apartment blocks behind the boulevard (infill.json).
var infill: VloreInfill
var props: Props
var reflections: RaceReflections
var pine_forest: Node3D
var side_roads: Node3D
var scenery_visible := true
var _weather_clock := 0.0
var _weather_step := 0
var _light_clock := 0.0
var _env_pushed := Vector2(-1.0, -1.0)
var pickups: PickupVisual
var pause_ui: Control
var _pause_box: Control
var _controls_ui: Control
var _ui_layer: CanvasLayer
var intro_cards: IntroCards
var tutorial_prompt: TutorialPrompt
## The tutorial's instructions by lap position: [{"at": metres, "text": ...}].
var tutorial_steps: Array = []
var _tutorial_next := 0
const TUTORIAL_GAP := 70.0     # metres between two instructions
const TUTORIAL_LATE := 60.0    # the most an instruction may be put off
# Crossing the line: the race runs at FINISH_SLOW_SCALE for FINISH_SLOW_HOLD
# seconds, then eases back to full speed over FINISH_SLOW_EASE.
const FINISH_SLOW_SCALE := 0.3
const FINISH_SLOW_HOLD := 0.7
const FINISH_SLOW_EASE := 0.5

var state := "intro"
var acc := 0.0
var dropped_sim_time := 0.0
var _previous_poses: Array[Dictionary] = []
## Every car's pose between the last two steps, sampled once a frame and
## shared by the camera, the car visuals and the mirror view (frame_poses()).
var _poses: Array[Dictionary] = []
## Cleared at the start of every _process(): a pose never outlives its frame,
## even when tests drive _process() several times in one engine frame.
var _poses_fresh := false
## Landmark reverb for the audio mix, and seconds until it is looked up again.
var _space := 0.0
var _space_clock := 0.0
var _poses_acc := NAN
var cd_t := 0.0
var cd_n := 4
var fin_t := 0.0
var finish_speed_limit := 0.0
var last500 := false
var paused := false
var _snd_t := {}
var _seen_tip := false
var _tilt_missing_t := 0.0
## Key in Settings.seen_pws for the one-time "hold to drop" tip.
const DISCARD_TIP := "_discard_tip"
## Explosion radius and seconds by what went off (FxVisual.boom).
const BOOM_SIZES := {"bolt": [1.6, 0.3], "eagle": [3.4, 0.5], "mine": [3.0, 0.5], "shock": [2.2, 0.4], "barge": [6.0, 0.5]}
## Online race (plan 7.3): the lockstep driver, null when racing alone.
var net: NetRace = null
var _net_closed_t := -1.0
## How long no tick could run for want of someone's input, and the badge
## that tells the player how the connection is.
var _net_stall_t := 0.0
var _net_badge: Label
var _net_badge_t := 0.0
## Stalls in the last few seconds make the connection read as weak.
var _net_recent_stall := 0.0


## Set by Game.goto before the scene enters the tree: build the city a step
## a frame, reporting progress, so the loading screen keeps moving. Built in
## one go otherwise (tests and tools use the scene straight away).
var staged := false
## True once the city, the race and the UI exist; `built` fires then.
var is_built := false
signal built
## Milliseconds each part of the city took to build (WorldProfiler,
## RaceBenchmark): terrain, road, buildings, props... in build order.
var load_ms := {}
var _load_t := 0
## RaceBenchmark sets it: _process adds each part's time (microseconds) to
## section_us, frames counted in section_frames.
static var profile_sections := false
var section_us := {}
var section_frames := 0
var _section_t := 0


func _section(label: String) -> void:
	if not profile_sections:
		return
	var now := Time.get_ticks_usec()
	section_us[label] = int(section_us.get(label, 0)) + now - _section_t
	_section_t = now


## Close the current load step under `label` and start the next.
func _mark(label: String) -> void:
	var now := Time.get_ticks_usec()
	load_ms[label] = snappedf((now - _load_t) / 1000.0, 0.1)
	_load_t = now


func _ready() -> void:
	city_id = str(Game.race_opts.city)
	env_id = Game.city_env(city_id)
	Quality.apply_viewport(get_viewport())
	if staged:
		set_process(false)
		set_process_unhandled_input(false)
	var t0 := Time.get_ticks_usec()
	_load_t = t0
	await _build_world()
	_build_race()
	_mark("race")
	await _stage(0.97)
	_load_t = Time.get_ticks_usec()
	_build_ui()
	_mark("ui")
	var sum := 0.0
	for k: String in load_ms:
		sum += float(load_ms[k])
	load_ms["total_work"] = snappedf(sum, 0.1)
	load_ms["wall"] = snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1)
	Quality.budget_changed.connect(_apply_render_budget)
	set_process(true)
	set_process_unhandled_input(true)
	is_built = true
	_begin()
	built.emit()


## A staged build's step: report how far it got and let a frame draw.
func _stage(progress: float) -> void:
	if not staged:
		return
	Game.report_build(progress)
	await get_tree().process_frame


func _apply_render_budget() -> void:
	Quality.apply_viewport(get_viewport())
	CarVisual.update_headlight_budget(cars, cam.global_position)


func _begin() -> void:
	Quality.reset_observation()
	get_tree().paused = false
	paused = false
	state = "intro"
	if net != null:
		# Online the countdown runs in lockstep ticks from the first frame:
		# no intro sweep that each phone would finish at its own time.
		state = "countdown"
		cd_n = 4
		hud.center(Data.city_name(city_id), Data.t("online.racing", race.humans.size()), 2.6)
		return
	cam.start_intro()
	hud.center(Data.city_name(city_id), Data.t("race.intro", [Data.env_label(env_id), race.laps]), 2.6)


## Restart in place: terrain, buildings, props, road and sky stay loaded; only
## the race, its cars, the camera and the UI are rebuilt.
func restart() -> void:
	Sfx.stop_loops()
	if not scenery_visible:
		set_scenery_visible(true)
	for cv in cars:
		cv.queue_free()
	cars.clear()
	_previous_poses.clear()
	for node: Node in [pickups, effects, cam, views, speed_feedback, _ui_layer]:
		node.queue_free()
	_snd_t.clear()
	acc = 0.0
	dropped_sim_time = 0.0
	cd_t = 0.0
	cd_n = 4
	fin_t = 0.0
	finish_speed_limit = 0.0
	last500 = false
	_tilt_missing_t = 0.0
	_weather_clock = 0.0
	_weather_step = 0
	_light_clock = 0.0
	# Dynamic weather may have moved on; return to the race's own sky.
	if sky.env_id != env_id or sky._transition < 1.0:
		sky._transition = 1.0
		sky.apply(env_id)
	_env_pushed = Vector2(-1.0, -1.0)
	_build_race()
	_build_ui()
	_begin()


func _build_world() -> void:
	var splat: Texture2D = load("res://assets/cities/%s/splat.png" % city_id)
	terrain = Terrain.new()
	add_child(terrain)
	terrain.load_city(city_id, splat)
	_mark("terrain")
	sea = Sea.new()
	if sea.build(terrain, city_id == "vlore"):
		add_child(sea)
	else:
		sea.free()
		sea = null
	_mark("sea")
	await _stage(0.12)
	_load_t = Time.get_ticks_usec()
	var reverse := bool(Game.race_setting("reverse"))
	track = RaceTrack.load_city(city_id, reverse)
	route_guide = RouteGuide.new(track)
	var tj: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/cities/%s/track.json" % city_id))
	sky = SkyEnv.new()
	sky.city_id = city_id
	add_child(sky)
	if city_id == "tirane":
		sky.rain.set_tirana_profile(track.half_w)
	sky.apply(env_id)
	_mark("track_sky")
	road = RoadMesh.new()
	add_child(road)
	var boulevard_data := VloreBoulevard.load_data(city_id)
	if not boulevard_data.is_empty():
		road.street = VloreBoulevard.street_samples(track, boulevard_data)
	road.build(track, float(tj.get("hw", track.half_w)), sky.wet, terrain.base_height_at, reverse)
	road.set_layout(int(tj.get("lanes", 4)), bool(tj.get("one_way", false)))
	road.add_island_aprons(track)
	_mark("road")
	await _stage(0.3)
	_load_t = Time.get_ticks_usec()
	if tj.has("tunnel"):
		var tunnel := preload("res://scripts/world/vlore_tunnel.gd").new()
		tunnel.name = "UjiIFtohteTunnel"
		road.add_child(tunnel)
		tunnel.build(track, tj.tunnel, reverse, terrain)
	if tj.has("median"):
		var median := _road_section(tj.median, reverse)
		road.add_paved_median(track, median.x, median.y)
	if tj.has("stone_street"):
		var section := _road_section(tj.stone_street, reverse)
		var street := preload("res://scripts/world/muradie_street.gd").new()
		street.name = "MuradieStreet"
		road.add_child(street)
		street.build(track, section.x, section.y)
		road.surface_mat.set_shader_parameter("stone_section", section)
	elif tj.has("setts"):
		# Gjirokastër's old town: grey limestone setts, no Muradie frontages.
		road.surface_mat.set_shader_parameter("stone_section", _road_section(tj.setts, reverse))
		road.surface_mat.set_shader_parameter("stone_tint", Vector3(0.25, 0.25, 0.245))
	if city_id == "vlore":
		# Start and finish share the line before Sheshi i Flamurit: a gantry over it.
		var gantry := StartGantry.new()
		road.add_child(gantry)
		gantry.build(track)
	var route_signs := RouteSigns.new()
	route_signs.name = "RouteSigns"
	road.add_child(route_signs)
	route_signs.build(track, route_guide, terrain.base_height_at, tj.get("views", []))
	RaceReflections.hide_detail(route_signs.posts)
	_mark("road_features")
	await _stage(0.38)
	_load_t = Time.get_ticks_usec()
	buildings = Buildings.new()
	var side_path := "res://assets/cities/%s/roads.glb" % city_id
	if Quality.preset != "low" and ResourceLoader.exists(side_path):
		var side_scene: PackedScene = load(side_path)
		side_roads = side_scene.instantiate()
		add_child(side_roads)
		for node in side_roads.find_children("*", "MeshInstance3D", true, false):
			var ribbon := node as MeshInstance3D
			ribbon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ribbon.visibility_range_end = 750.0
			ribbon.visibility_range_end_margin = 75.0
	_mark("side_roads")
	await _stage(0.45)
	_load_t = Time.get_ticks_usec()
	var bld := buildings
	add_child(bld)
	bld.load_city(city_id)
	bld.set_env(sky.night, sky.wet)
	_mark("buildings")
	await _stage(0.56)
	_load_t = Time.get_ticks_usec()
	if FileAccess.file_exists(CityRiver.path_for(city_id)):
		river = CityRiver.new()
		add_child(river)
		river.build(city_id, terrain, track)
		river.set_env(sky.wet, sky.night)
	_mark("river")
	await _stage(0.63)
	_load_t = Time.get_ticks_usec()
	if FileAccess.file_exists(OldQuarter.path_for(city_id)):
		quarters = OldQuarter.new()
		add_child(quarters)
		quarters.build(city_id, terrain)
		quarters.set_night(sky.night)
	_mark("old_quarters")
	await _stage(0.74)
	_load_t = Time.get_ticks_usec()
	if FileAccess.file_exists(VloreInfill.path_for(city_id)):
		infill = VloreInfill.new()
		add_child(infill)
		infill.build(city_id, terrain)
		infill.set_env(sky.night, sky.wet)
	if not boulevard_data.is_empty():
		boulevard = VloreBoulevard.new()
		add_child(boulevard)
		boulevard.build(track, boulevard_data, road.street, terrain)
	_mark("infill_boulevard")
	await _stage(0.78)
	_load_t = Time.get_ticks_usec()
	props = Props.new()
	add_child(props)
	props.load_city(city_id, terrain, track, reverse)
	props.set_night(sky.night)
	road.set_crossings(track, props.road_marks.get("crossings", []), true)
	_mark("props_landmarks")
	await _stage(0.9)
	_load_t = Time.get_ticks_usec()
	reflections = RaceReflections.new()
	reflections.name = "Reflections"
	add_child(reflections)
	reflections.build_landmarks(track, props.landmarks)
	_build_sea_rocks()
	if props.street != null:
		RaceReflections.hide_detail(props.street)
	pine_forest = get_node_or_null("PineForest") as Node3D
	_setup_pines()
	_mark("reflections_rocks")
	terrain.set_env(sky.wet, 0.0, sky.night)
	if sea != null:
		sea.set_env(sky.wet, sky.night)
	road.set_wet(sky.wet)


## Rock armour on the shore beside the race road, where a city's landmarks
## name a seafront (SeaRocks.ANCHORS).
func _build_sea_rocks() -> void:
	if sea == null or not terrain.has_water:
		return
	var anchors := []
	for anchor: Dictionary in props.landmarks:
		if SeaRocks.ANCHORS.has(anchor.get("id", "")):
			anchors.append({"x": anchor.x, "z": anchor.z, "yaw": anchor.yaw, "radius": SeaRocks.ANCHORS[anchor.id]})
	if anchors.is_empty():
		return
	sea_rocks = SeaRocks.new()
	sea_rocks.name = "SeaRocks"
	add_child(sea_rocks)
	sea_rocks.build(terrain, track, anchors)
	RaceReflections.hide_detail(sea_rocks)


func _road_section(endpoints: Array, reverse: bool) -> Vector2:
	var entry: Array = endpoints[1 if reverse else 0]
	var exit: Array = endpoints[0 if reverse else 1]
	var start := track.locate_xz(entry[0], entry[1]).x
	var length := track.mod_s(track.locate_xz(exit[0], exit[1]).x - start)
	return Vector2(start, length)


func _setup_pines() -> void:
	# Replace a sparse selection of the existing mapped Tirana trees, instead of
	# scattering trees randomly over the road, buildings, or other cities.
	if city_id != "tirane" or props.vegetation == null or pine_forest == null or not pine_forest.has_method("build_forest"):
		return
	var limit := 8 if Quality.preset == "low" else (24 if Quality.preset == "medium" else 32)
	var candidates := {}
	for id in props.vegetation.entries.size():
		var world: Transform3D = props.vegetation.entries[id].world
		var p := world.origin
		var idx := track.nearest(p.x, p.z, 60.0)
		if idx < 0:
			continue
		var distance := Vector2(track.X[idx] - p.x, track.Z[idx] - p.z).length()
		if distance < track.half_w + 15.0 or distance > 55.0:
			continue
		var near_landmark := false
		for anchor in props.landmarks:
			if Vector2(float(anchor.x) - p.x, float(anchor.z) - p.z).length_squared() < 65.0 * 65.0:
				near_landmark = true
				break
		if near_landmark:
			continue
		var bucket := mini(limit - 1, int(float(idx) / float(track.M) * limit))
		var score := absf(distance - 38.0)
		if not candidates.has(bucket) or score < float(candidates[bucket].score):
			candidates[bucket] = {"id": id, "score": score}
	var transforms: Array[Transform3D] = []
	var buckets := candidates.keys()
	buckets.sort()
	for bucket in buckets:
		var id: int = candidates[bucket].id
		props.vegetation.exclude(id)
		transforms.append(props.vegetation.entries[id].world)
	pine_forest.call("build_forest", transforms)


func _build_race() -> void:
	var seed_value := int(Time.get_unix_time_from_system()) % 100000
	var laps := Game.city_laps(city_id)
	var handling := Data.handling_id(Settings.handling)
	for a in Game.launch_options():
		if a.begins_with("--seed="):
			seed_value = int(a.substr(7))  # debug: replay a logged race
		elif a.begins_with("--laps="):
			laps = maxi(1, int(a.substr(7)))  # debug: short races
		elif a.begins_with("--handling="):
			handling = Data.handling_id(a.substr(11))  # debug: replay a logged race
	if Game.is_online():
		_build_online_race()
		return
	var opts := {
		"laps": laps,
		"diff": int(Game.race_setting("diff")),
		"seed": seed_value,
		"wet": sky.wet,
		"assist": Settings.assist,
		"brake_assist": Settings.assist,
		"handling": handling,
		"tutorial": bool(Game.race_setting("tutorial")),
		"player_name": Settings.display_name(),
		"player_car": str(Game.race_opts.car),
		"player_model": str(Game.race_opts.model),
	}
	race = Race.new(track, opts)
	race.started = false
	player = race.player
	if "--auto" in Game.launch_options():
		player.autopilot = true  # debug: let the AI drive the player car
	# One line per race in the log (adb logcat -s godot) is enough to replay it.
	print("RACE seed=%d city=%s reverse=%s env=%s laps=%d diff=%d assist=%s handling=%s car=%s model=%s" % [
		seed_value, city_id, str(bool(Game.race_setting("reverse"))), env_id, race.laps, int(Game.race_setting("diff")),
		str(Settings.assist), handling, str(Game.race_opts.car), str(Game.race_opts.model)])
	_build_race_visuals()


## Car visuals, pickups and effects for the race just built.
func _build_race_visuals() -> void:
	for c in race.cars:
		var cv := CarVisual.new()
		add_child(cv)
		cv.setup(c.def, (Color.html(c.def.color) if c.is_player else c.color), c == player, Game.cosmetics() if c == player else {})
		cv.set_night(sky.night)
		CarVisual.set_wet(sky.wet)
		cv.apply_state(c, track, DT)
		if c != player:
			RaceReflections.hide_from_probes(cv)
		cars.append(cv)
		_previous_poses.append(RenderPose.capture(c))
	pickups = PickupVisual.new()
	add_child(pickups)
	pickups.setup(race, track)
	effects = FxVisual.new()
	add_child(effects)
	effects.setup(race, track, cars[race.cars.find(player)], cars)
	RaceReflections.hide_detail(pickups)
	RaceReflections.hide_detail(effects)
	cam = ChaseCam.new()
	add_child(cam)
	cam.setup(track)
	cam.current = true
	cam.follow(player, 0.0)


func _build_ui() -> void:
	speed_feedback = SpeedFeedback.new()
	add_child(speed_feedback)
	var layer := CanvasLayer.new()
	add_child(layer)
	_ui_layer = layer
	var safe := UiTheme.safe_area(layer)
	# Layout updates may run while paused; racing HUD/audio/input must not.
	safe.process_mode = Node.PROCESS_MODE_PAUSABLE
	views = RaceViews.new()
	add_child(views)
	views.setup(cam, cars[race.cars.find(player)], safe)
	input = RaceInput.new()
	safe.add_child(input)
	input.bind(player, race)
	hud = Hud.new()
	hud.controls = input
	safe.add_child(hud)
	views.view_changed.connect(func(label: String) -> void: hud.feed(label, UiTheme.MUTED, 1.4))
	intro_cards = IntroCards.new()
	safe.add_child(intro_cards)
	intro_cards.setup(race)
	if race.tutorial:
		tutorial_prompt = TutorialPrompt.new()
		safe.add_child(tutorial_prompt)
		tutorial_prompt.skip_pressed.connect(skip_tutorial)
		tutorial_steps = build_tutorial_steps()
		_tutorial_next = 0
		# The welcome waits for the name cards to leave.
		tutorial_prompt.visible = false
	hud.setup(race, player, track, route_guide)
	input.bind_inventory(hud._slots)
	input.inventory_selected.connect(func(i: int): hud.slot_selected.emit(i))
	input.inventory_hold_changed.connect(hud.inventory_hold)
	input.action_denied.connect(_action_denied)
	hud.slot_selected.connect(input.queue_slot)
	hud.pause_pressed.connect(toggle_pause)
	_build_pause(layer)


func _build_pause(layer: CanvasLayer) -> void:
	pause_ui = Control.new()
	pause_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pause_ui.theme = UiTheme.theme()
	pause_ui.visible = false
	pause_ui.process_mode = Node.PROCESS_MODE_ALWAYS
	layer.add_child(pause_ui)
	pause_ui.add_child(UiTheme.shade(0.7))
	var safe := UiTheme.safe_area(pause_ui)
	var box := UiTheme.panel(22)
	_pause_box = box
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	box.offset_left = -220
	box.offset_right = 220
	box.offset_top = -290
	box.offset_bottom = 290
	safe.add_child(box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(v)
	v.add_child(UiTheme.headline(Data.t("pause.title"), 64))
	v.add_child(UiTheme.spacer(6))
	var b_resume := UiTheme.button(Data.t("pause.resume"), UiTheme.CYAN.darkened(0.4))
	b_resume.pressed.connect(func(): Sfx.ui_click(); toggle_pause())
	v.add_child(b_resume)
	var b_controls := UiTheme.button(Data.t("controls.title"))
	b_controls.pressed.connect(func():
		_pause_box.hide()
		_controls_ui.show()
		Sfx.ui_click())
	v.add_child(b_controls)
	var b_compare := UiTheme.button(Data.t("pause.hide_scenery"))
	b_compare.pressed.connect(func():
		set_scenery_visible(not scenery_visible)
		b_compare.text = Data.t("pause.hide_scenery") if scenery_visible else Data.t("pause.show_scenery")
		Sfx.ui_click())
	v.add_child(b_compare)
	# The mirror switch, moved off the race screen.
	views.mirror_button.custom_minimum_size.y = 0
	v.add_child(views.mirror_button)
	var b_restart := UiTheme.button(Data.t("pause.restart"))
	b_restart.pressed.connect(func(): Sfx.ui_click(); restart())
	v.add_child(b_restart)
	var b_quit := UiTheme.button(Data.t("pause.quit"))
	b_quit.pressed.connect(func(): Sfx.ui_back(); get_tree().paused = false; Sfx.stop_loops(); Game.goto("menu"))
	v.add_child(b_quit)
	_build_control_settings(safe)


func _build_control_settings(parent: Control) -> void:
	_controls_ui = UiTheme.panel(22)
	_controls_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_controls_ui.offset_left = 40
	_controls_ui.offset_right = -40
	_controls_ui.offset_top = 20
	_controls_ui.offset_bottom = -20
	parent.add_child(_controls_ui)
	var margins := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margins.add_theme_constant_override("margin_" + side, 16)
	_controls_ui.add_child(margins)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	margins.add_child(column)
	column.add_child(UiTheme.headline(Data.t("controls.title"), 40, UiTheme.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	var settings_panel := preload("res://scripts/ui/control_settings.gd").new()
	settings_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(settings_panel)
	var back_button := UiTheme.button(Data.t("pause.back"))
	back_button.pressed.connect(_close_control_settings)
	column.add_child(back_button)
	_controls_ui.hide()


func _close_control_settings() -> void:
	Settings.save()
	_controls_ui.hide()
	_pause_box.show()
	Sfx.ui_back()


func set_scenery_visible(enabled: bool) -> void:
	scenery_visible = enabled
	buildings.visible = enabled
	props.visible = enabled
	if pine_forest:
		pine_forest.visible = enabled
	terrain.visible = enabled
	if side_roads:
		side_roads.visible = enabled
	# Keep the display on for both halves of the comparison.
	hud.diagnostic_fps = true


func toggle_pause() -> void:
	if state in ["finish", "results"]:
		return
	if net != null:
		# Nobody can pause an online race: the menu opens over it and the
		# race goes on underneath.
		_toggle_online_menu()
		return
	paused = not paused
	get_tree().paused = paused
	pause_ui.visible = paused
	input.set_driving_enabled(false)
	input.reset_controls()
	_clear_pending_actions()
	input.visible = not paused
	_controls_ui.hide()
	_pause_box.show()
	if paused:
		Sfx.stop_loops()
		speed_feedback.update(player, false, 0.0)
	else:
		Quality.reset_observation(2.0)
		input.resume_controls()
		input.set_driving_enabled(state == "race")


func _clear_pending_actions() -> void:
	if player != null:
		player.ctrl.steer = 0.0
		player.ctrl.gas = false
		player.ctrl.brake = false
		player.ctrl.fire = false
		player.ctrl.back = false
		player.ctrl.cycle = false
		player.ctrl.select = 0
		player.ctrl.boost = false
		player.ctrl.discard = {}


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if input != null and not paused and state in ["intro", "race", "countdown"]:
			toggle_pause()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if paused and _controls_ui.visible:
			_close_control_settings()
		else:
			toggle_pause()
		get_viewport().set_input_as_handled()


static func _timing_plan(accumulator: float, elapsed: float) -> Dictionary:
	# At most three 60 Hz ticks run per rendered frame, so 20 FPS and above stay
	# in real time. A longer stall sheds (and tracks) the excess whole ticks: the
	# race slows for that frame instead of the car jumping many ticks at once.
	# The sub-tick remainder is kept so render interpolation stays continuous.
	var total := maxf(0.0, accumulator) + maxf(0.0, elapsed)
	var whole := int(floor((total + 0.000000001) / DT))
	var steps := mini(MAX_CATCHUP_STEPS, whole)
	return {"steps": steps, "debt": maxf(0.0, total - whole * DT), "dropped": (whole - steps) * DT}


## The tutorial's instructions, placed along the lap: steering and pedals at
## the start, each pickup station before it is reached, the sharpest bend
## before it comes, and the line at the end.
func build_tutorial_steps() -> Array:
	var steps: Array = []
	steps.append({"at": 5.0, "text": Data.t("tutorial.steer.touch") if Settings.touch_steer else Data.t("tutorial.steer.tilt")})
	steps.append({"at": 90.0, "text": Data.t("tutorial.pedals.auto") if Settings.auto_accel else Data.t("tutorial.pedals.manual")})
	var stations := {}
	for p in race.pickups:
		stations[snappedf(float(p.s), 1.0)] = str(p.type)
	for s in stations:
		steps.append({"at": maxf(120.0, float(s) - 110.0), "text": Data.t("tutorial.pickup", Data.pw_name(stations[s]))})
	var sharp_s := 0.0
	var sharp_k := 0.0
	var probe := 200.0
	while probe < race.L - 300.0:
		if absf(track.curv(probe)) > sharp_k:
			sharp_k = absf(track.curv(probe))
			sharp_s = probe
		probe += 4.0
	if sharp_k > 0.0:
		steps.append({"at": maxf(130.0, sharp_s - 140.0), "text": Data.t("tutorial.drift"), "keep": true})
	steps.append({"at": race.L - 260.0, "text": Data.t("tutorial.finish"), "keep": true})
	steps.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.at) < float(b.at))
	# Leave a few seconds' driving between steps: a step that would come too
	# soon waits, unless waiting would make it come too late to be useful.
	# The bend and the finish matter more than a pickup hint: they push one
	# out of the way instead.
	var spaced: Array = []
	for step in steps:
		var keep := bool(step.get("keep", false))
		var at := float(step.at)
		if not spaced.is_empty():
			at = maxf(at, float(spaced[-1].at) + TUTORIAL_GAP)
		if at - float(step.at) <= TUTORIAL_LATE:
			spaced.append({"at": at, "text": step.text, "keep": keep})
		elif keep:
			while not spaced.is_empty() and not bool(spaced[-1].keep) and float(step.at) - float(spaced[-1].at) < TUTORIAL_GAP:
				spaced.pop_back()
			at = float(step.at) if spaced.is_empty() else maxf(float(step.at), float(spaced[-1].at) + TUTORIAL_GAP)
			spaced.append({"at": at, "text": step.text, "keep": true})
	return spaced


func _tutorial_update() -> void:
	if tutorial_prompt == null or state != "race":
		return
	while _tutorial_next < tutorial_steps.size() and player.progress >= float(tutorial_steps[_tutorial_next].at):
		tutorial_prompt.say(str(tutorial_steps[_tutorial_next].text))
		_tutorial_next += 1


func _tutorial_event(e: Dictionary) -> void:
	if tutorial_prompt == null or e.get("car") != player:
		return
	match str(e.t):
		"pickup":
			var kind := str(e.type)
			var line := Data.t("tutorial.use", Data.pw_name(kind))
			if kind in ["eagle", "bolt", "mine"]:
				line += " " + Data.t("tutorial.back")
			tutorial_prompt.say(line)
		"drift_ready":
			tutorial_prompt.say(Data.t("tutorial.turbo"))


## Leave the tutorial for the cup page; nothing is earned.
func skip_tutorial() -> void:
	if state == "results":
		return
	state = "results"
	get_tree().paused = false
	Sfx.stop_loops()
	Game.goto("menu")


## How fast the race runs `since_finish` seconds after the player's finish.
static func finish_time_scale(since_finish: float) -> float:
	var back := clampf((since_finish - FINISH_SLOW_HOLD) / FINISH_SLOW_EASE, 0.0, 1.0)
	return lerpf(FINISH_SLOW_SCALE, 1.0, back * back * (3.0 - 2.0 * back))


## The cars' interpolated poses for this frame, sampled the first time they
## are asked for (after this frame's simulation steps) and reused after.
## Anything that steps the race afterwards in the same frame must clear
## _poses_fresh.
func frame_poses() -> Array[Dictionary]:
	if not _poses_fresh or acc != _poses_acc or _poses.size() != race.cars.size():
		_poses_fresh = true
		_poses_acc = acc
		var alpha := acc / DT
		# The same dictionaries every frame, written in place.
		while _poses.size() < race.cars.size():
			_poses.append({})
		_poses.resize(race.cars.size())
		for i in race.cars.size():
			RenderPose.sample_into(_poses[i], _previous_poses[i], race.cars[i], alpha, track.L)
	return _poses


func _process(dt: float) -> void:
	_poses_fresh = false
	if paused:
		return
	if profile_sections:
		_section_t = Time.get_ticks_usec()
		section_frames += 1
	var elapsed := maxf(dt, 0.0)
	if DisplayServer.get_name() != "headless":
		Quality.observe_frame(elapsed, state == "race")
	dt = minf(dt, 0.1)
	# Children process after this node: poll here so steering and pedals reach
	# the simulation in the same frame instead of the next one.
	input.set_driving_enabled(state == "race")
	input.poll(dt)
	_recover_missing_tilt(dt)
	_update_weather(dt)
	_section("input_weather")
	if net != null and state in ["countdown", "race", "finish"]:
		_online_frame(dt)
	else:
		match state:
			"intro":
				cam.follow(player, dt)
				if not cam.intro:
					state = "countdown"
					if is_instance_valid(intro_cards):
						intro_cards.leave()
					if tutorial_prompt != null:
						tutorial_prompt.visible = true
						tutorial_prompt.say(Data.t("tutorial.welcome"))
					cd_t = 3.2
					cd_n = 4
					if not _seen_tip:
						_seen_tip = true
						var steering_tip := Data.t("race.tip.touch") if Settings.touch_steer else Data.t("race.tip.tilt")
						var gas_tip := Data.t("race.tip.auto_gas") if Settings.auto_accel else Data.t("race.tip.manual_gas")
						hud.feed(Data.t("race.tip", [steering_tip, gas_tip]), UiTheme.AMBER, 5.0)
			"countdown":
				cd_t -= dt
				var n := int(ceil(cd_t))
				if n != cd_n and n >= 1 and n <= 3:
					cd_n = n
					hud.center(str(n), "", 0.9)
					Sfx.play("beep", "UI", -4.0)
					Announcer.say(str(n))
				if cd_t <= 0.0:
					race.started = true
					state = "race"
					hud.center(Data.t("race.go"), "", 1.0)
					Sfx.play("go", "UI", -2.0)
					Announcer.say("go")
					acc = 0.0
					if not Settings.touch_steer and not input.tilt_ok and not input.is_desktop():
						_recover_missing_tilt(1.0)
				_engine_audio(0.12 + (0.25 if input.gas else 0.0), input.gas, true, 0.0, dt)
				cam.follow(player, dt)
			"race", "finish":
				if state == "race":
					input.apply(player)
				if state == "finish":
					elapsed *= finish_time_scale(fin_t)
				var plan := _timing_plan(acc, elapsed)
				acc = float(plan.debt)
				dropped_sim_time += float(plan.dropped)
				for n in int(plan.steps):
					for i in race.cars.size():
						RenderPose.capture_into(_previous_poses[i], race.cars[i])
					race.step(DT)
					if state == "finish":
						finish_speed_limit = maxf(6.0, finish_speed_limit - 8.0 * DT)
						player.v = minf(player.v, finish_speed_limit)
				_poses_fresh = false
				_section("simulation")
				_events()
				_median_feedback()
				_tutorial_update()
				input.sync_actions()
				if state == "race" and not last500:
					var left := race.distance - player.progress
					if player.lap == race.laps - 1 and left > 0.0 and left < 500.0:
						last500 = true
						hud.center(Data.t("race.last_500"), "", 2.0)
						Sfx.play("lap", "UI", -4.0)
				_section("events_hud")
				var player_pose := frame_poses()[race.cars.find(player)]
				if state == "finish":
					cam.follow_finish(player, dt, player_pose)
				else:
					cam.follow(player, dt, player_pose)
				_engine_audio(absf(player.v) / float(player.def.vmax), player.gas_on, player.wreck_t <= 0.0, player.scrape, dt)
				if state == "finish":
					fin_t += dt
					if fin_t > 4.2:
						_show_results()
	_section("camera_audio")
	var racing := state == "race" or state == "finish"
	var poses: Array[Dictionary] = []
	if racing:
		poses = frame_poses()
	for i in cars.size():
		cars[i].apply_state(race.cars[i], track, dt, poses[i] if racing else {})
	_section("car_visuals")
	# Weapons are drawn at the same point between two steps as the cars.
	effects.alpha = clampf(acc / DT, 0.0, 1.0) if state in ["race", "finish"] else 1.0
	effects.bloomless = not sky.env.glow_enabled
	effects.driving.set_light(lerpf(1.0, 0.32, sky.night))
	CarVisual.update_headlight_budget(cars, cam.global_position)
	var player_index := race.cars.find(player)
	var view_pose: Dictionary = poses[player_index] if racing else {}
	_section("effects_lights")
	views.update_pose(player, view_pose, dt)
	speed_feedback.update(player, state == "race", dt)
	_section("mirror_speed_fx")
	sky.follow(cam.global_position)
	props.update_vegetation(cam.global_position, -cam.global_transform.basis.z)
	if sea_rocks != null:
		sea_rocks.update(cam.global_position, dt)
	_section("vegetation_rocks")
	# The player's car has just been placed on the track: its point and
	# direction there serve the reflection probe and the rain as well.
	var player_visual: CarVisual = cars[player_index]
	reflections.update_focus(player_visual.track_point, player_visual.track_tangent)
	if sky.wet > 0.01:
		var rain_at := player_visual.track_point
		if city_id == "tirane":
			rain_at = track.pos(track.geo(player.s, player.via), 0.0)
		sky.set_rain_ground(rain_at, player_visual.track_tangent)
	Sfx.listener_pos = cam.global_position
	if state in ["race", "finish"]:
		# Reverb from nearby landmarks: a walk over all of them five times a
		# second (the mix eases over longer than that); danger every frame.
		_space_clock -= dt
		if _space_clock <= 0.0:
			_space_clock = 0.2
			_space = Sfx.space_near(cam.global_position, props.landmarks)
		Sfx.set_mix(Sfx.danger_of(player), _space)
	else:
		Sfx.set_mix(0.0, 0.0)
	_section("reflections_sound_mix")


## Mounting Lungomare's median: a thump through the phone, a short knock and
## a nudge of the camera, once per climb onto it.
var _on_median := false

func _median_feedback() -> void:
	var on := track.median_lift(player.s, player.d) > 0.02 or \
		track.median_lift(player.s, player.d - CarVisual.WHEEL_TRACK * 0.5) > 0.02 or \
		track.median_lift(player.s, player.d + CarVisual.WHEEL_TRACK * 0.5) > 0.02
	if on and not _on_median and absf(player.v) > 3.0:
		Sfx.haptic("tap")
		Sfx.play("impact_soft", "Impacts", -14.0, 0.8)
		cam.add_kick(Vector2(-signf(track.median_slope(player.s, player.d)), 0.0), 0.03)
	_on_median = on


func _recover_missing_tilt(dt: float) -> void:
	if state != "race" or Settings.touch_steer or input.is_desktop() or input.tilt_ok:
		_tilt_missing_t = 0.0
		return
	# Allow a brief sensor warm-up after resume or changing steering mode.
	_tilt_missing_t += dt
	if _tilt_missing_t >= 1.0:
		Settings.touch_steer = true
		Settings.save()
		_tilt_missing_t = 0.0
		hud.feed(Data.t("race.tilt_missing"), UiTheme.AMBER, 6.0)


func _near_vol(s: float) -> float:
	return clampf(1.0 - absf(track.wrap_s(s - player.s)) / 220.0, 0.0, 1.0)


func _limited(key: String, gap: float) -> bool:
	var t := race.time
	if float(_snd_t.get(key, 0.0)) > t:
		return false
	_snd_t[key] = t + gap
	return true


func _vol_db(v: float) -> float:
	return linear_to_db(clampf(v, 0.001, 1.0))


func _wpos(s: float, d: float, dy := 0.0) -> Vector3:
	var p := track.pos(s, d)
	p.y += dy
	return p


func _events() -> void:
	for e in race.take_events():
		var c: CarState = e.get("car")
		_tutorial_event(e)
		if e.t in ["boom", "zap", "barge"]:
			var s_pos: float = float(e.get("s", c.s if c != null else 0.0))
			var d_pos: float = float(e.get("d", c.d if c != null else 0.0))
			var kind: String = "shock" if e.t == "zap" else str(e.get("kind", e.t))
			var color := Color.html(Data.PW[kind].col) if Data.PW.has(kind) else Color(1, 0.5, 0.15)
			# Size follows the blow: a bolt pops, an eagle or a mine blasts, a
			# barge's ring spreads to its 15 m reach (0.6 + 2.4 r).
			var size: Array = BOOM_SIZES.get(kind, [3.0, 0.45])
			effects.boom(_wpos(s_pos, d_pos, 0.7), color, float(size[0]), float(size[1]))
		match e.t:
			"pickup":
				var taken: Dictionary = e.get("p", {})
				if not taken.is_empty() and _near_vol(float(taken.s)) > 0.3:
					effects.pickup_burst(_wpos(float(taken.s), float(taken.d)), Color.html(Data.PW[e.type].col))
				if c == player:
					hud.animate_pickup(str(e.type), int(e.get("slot", player.slots.size() - 1)))
					Sfx.play("pickup", "Pickups", -3.0)
					var replaced := str(e.get("replaced", ""))
					hud.feed((Data.pw_name(replaced) + " → " if not replaced.is_empty() else "+ ") + Data.pw_name(e.type), Color.html(Data.PW[e.type].col), 2.6)
					if not Settings.seen_pw(e.type):
						hud.feed(Data.pw_desc(e.type), Color.html(Data.PW[e.type].col), 4.5)
						Settings.mark_pw(e.type)
					# Once, the first time the inventory is full: how to make room.
					if player.slots.size() >= 3 and not Settings.seen_pw(DISCARD_TIP):
						hud.feed(Data.t("race.discard_tip"), UiTheme.CYAN, 6.0)
						Settings.mark_pw(DISCARD_TIP)
				else:
					Sfx.play_at("pickup", _wpos(c.s, c.d, 1.0), "Pickups", -10.0)
			"fire":
				effects.powerup_used(c, str(e.type), bool(e.back))
				var vol := _near_vol(c.s)
				if vol > 0.05:
					var snd: String = {"eagle": "fire_eagle", "bolt": "fire_bolt", "barge": "barge", "mine": "mine_drop",
						"shock": "zap", "nitro": "nitro", "shield": "shield", "repair": "repair"}.get(e.type, "fire_bolt")
					Sfx.play_at(snd, _wpos(c.s, c.d, 0.8), "Pickups", _vol_db(vol))
				if c == player:
					Sfx.haptic("fire")
			"hit":
				var col := Color.html(Data.PW[e.kind].col) if Data.PW.has(e.kind) else Color.WHITE
				var softened := bool(e.get("recovering", false))
				if not softened or _limited("soft_impact_%d" % c.id, 0.2):
					Sfx.play_at("impact_hard", _wpos(c.s, c.d, 0.8), "Impacts", _vol_db(_near_vol(c.s)) - (5.0 if softened else 0.0))
				if c == player:
					if not softened or _limited("chain_feedback", 0.35):
						hud.flash(Color(1.0, 0.88, 0.23, 1.0) if e.kind == "shock" else Color(0.9, 0.12, 0.12, 1.0), 0.16 if softened else 0.5)
						cam.add_kick(e.get("dir", Vector2.ZERO), 0.12 if softened else (1.2 if e.kind == "eagle" else 0.6))
						Sfx.haptic("hit_soft" if softened else ("hit_heavy" if e.kind == "eagle" else "hit"))
					if not softened or _limited("chain_hit", 0.8):
						hud.feed(Data.t("race.hit_softened") if softened else "%s → %s" % [e.by.name if e.by else "?", player.name], col)
				elif e.by == player:
					var pts := int(Race.FANS.get(e.kind, 0))
					hud.feed("%s → %s  +%d" % [player.name, c.name, pts], col)
					hud.pop("+%d" % pts)
			"blocked":
				Sfx.play_at("shield", _wpos(c.s, c.d, 0.8), "Pickups", _vol_db(_near_vol(c.s) * 0.6))
				if str(e.get("why", "shield")) == "shield":
					var guarded := cars[race.cars.find(c)]
					var by_car: CarState = e.get("by")
					var blow := Vector3.ZERO
					if by_car != null and by_car != c:
						blow = guarded.global_position - cars[race.cars.find(by_car)].global_position
					guarded.shield_hit(blow)
				if c == player:
					hud.feed(Data.t("race.blocked.shield") if str(e.get("why", "shield")) == "shield" else Data.t("race.blocked.recovery"), Color.html(Data.PW.shield.col))
				elif e.by == player:
					hud.feed(Data.t("race.rival_protected", c.name), Color.html(Data.PW.shield.col))
			"intercept":
				Sfx.play_at("shield", _wpos(float(e.s), float(e.d), 0.8), "Pickups", _vol_db(_near_vol(float(e.s))))
				if c == player:
					hud.feed(Data.t("race.intercept", int(Race.FANS.intercept)), Color.html(Data.PW.bolt.col))
					hud.pop("+%d" % int(Race.FANS.intercept))
				elif e.by == player:
					hud.feed(Data.t("race.intercepted", c.name), Color.html(Data.PW.bolt.col))
			"recovery":
				if c == player:
					hud.feed(Data.t("race.recovery"), UiTheme.CYAN, 3.0)
			"discard":
				if c == player:
					hud.feed(Data.t("race.discarded", Data.pw_name(e.type)), UiTheme.MUTED, 2.0)
					Sfx.ui_click()
			"drift_ready":
				if c == player:
					hud.pop(Data.t("race.drift_ready"))
					Sfx.play("pickup", "Pickups", -8.0)
			"drift_boost":
				effects.powerup_used(c, "nitro", false)
				Sfx.play_at("nitro", _wpos(c.s, c.d, 0.8), "Pickups", _vol_db(_near_vol(c.s)))
				if c == player:
					hud.pop(Data.t("race.drift_boost"))
			"wreck":
				Sfx.play_at("wreck", _wpos(c.s, c.d, 0.6), "Impacts", _vol_db(_near_vol(c.s)))
				var wrecked := cars[race.cars.find(c)]
				wrecked.wrecked(e.get("dir", Vector2.ZERO))
				effects.wreck(wrecked)
				if c == player:
					hud.center(Data.t("race.wrecked.title"), Data.t("race.wrecked.sub"), 2.2)
					hud.flash(Color(1.0, 0.47, 0.12), 1.0)
					cam.add_kick(e.get("dir", Vector2.ZERO), 1.6)
					Sfx.haptic("wreck")
					Music.duck(0.3, 2.0)
				elif e.by == player:
					Announcer.say("target_destroyed")
					hud.feed(Data.t("race.wrecked_by_you", [c.name, int(Race.FANS.wreck)]), UiTheme.AMBER)
					hud.pop(Data.t("race.ko", int(Race.FANS.wreck)))
				elif _near_vol(c.s) > 0.6:
					hud.feed(Data.t("race.wrecked_other", c.name), UiTheme.MUTED, 1.8)
			"assist_brake":
				hud.feed(Data.t("race.assist_brake"), UiTheme.CYAN, 3.5)
			"respawn":
				if c == player:
					Sfx.play("respawn", "Pickups", -6.0)
			"wall":
				if c == player and _limited("wall", 0.45):
					Sfx.play("wall_impact", "Impacts", _vol_db(clampf(float(e.imp) / 20.0, 0.3, 1.0)))
					cam.add_kick(Vector2(-float(e.side), 0.0), minf(0.15, float(e.imp) / 120.0))
					Sfx.haptic("wall")
			"bump":
				if (e.a == player or e.b == player) and _limited("bump", 0.22):
					Sfx.play("impact_soft", "Impacts", -3.0)
			"boom":
				var big: bool = e.kind != "bolt"
				Sfx.play_at("boom" if big else "impact_hard", _wpos(float(e.s), float(e.d), 0.5), "Impacts", _vol_db(_near_vol(float(e.s)) * 0.8))
			"zap":
				if _limited("zap", 0.2):
					Sfx.play_at("zap", _wpos(c.s, c.d, 0.8), "Impacts", _vol_db(_near_vol(c.s)))
			"barge":
				if c == player:
					cam.add_kick(Vector2(0.0, -1.0), 0.5)
			"shock":
				if e.target == player:
					hud.center(Data.t("race.storm.title"), Data.t("race.storm.sub"), 1.6)
					hud.feed(Data.t("race.storm.by", c.name), Color.html(Data.PW.shock.col))
				elif c == player:
					hud.feed(Data.t("race.storm.for", e.target.name), Color.html(Data.PW.shock.col))
			"nitro":
				if c == player and not e.back:
					hud.flash(Color(0.22, 1.0, 0.42), 0.5)
			"repair":
				if c == player:
					hud.feed(Data.t("race.repaired"), Color.html(Data.PW.repair.col))
			"denied":
				if c == player:
					_action_denied(str(e.why))
			"cycle":
				if c == player:
					Sfx.ui_click()
			"lap":
				if c == player:
					Sfx.play("lap", "UI", -4.0)
					if e.lap == race.laps and race.laps > 1:
						Announcer.say("final_lap")
					hud.center(Data.t("race.final_lap") if e.lap == race.laps else Data.t("race.lap", [e.lap, race.laps]), "", 1.6)
			"finish":
				if c == player and state == "race":
					state = "finish"
					input.set_driving_enabled(false)
					input.hide()
					fin_t = 0.0
					finish_speed_limit = maxf(6.0, player.v)
					if net == null:
						player.autopilot = true
					views.set_view(ChaseCam.View.CHASE)
					cars[race.cars.find(player)].show_finish_driver()
					views.view_button.disabled = true
					Sfx.play("finish", "UI", -2.0)
					Music.duck(0.45, 2.5)
					Announcer.say(Announcer.finish_line(player.place, race.cars.size()))
					hud.flash(Color(1.0, 0.71, 0.28), 0.7)
					hud.finish_place(Data.ordinal(player.place) + "!", Game.fmt_time(player.finish_time))


func _action_denied(reason: String) -> void:
	if paused or state != "race" or not _limited("denied", 0.65):
		return
	Sfx.play("denied", "UI", -9.0)
	hud.feed(CombatFeedback.reason(reason), UiTheme.AMBER, 3.5)


func _engine_audio(ratio: float, gas_on: bool, alive: bool, scrape: float, dt: float) -> void:
	var r := clampf(ratio, 0.0, 1.3)
	if not alive:
		Sfx.set_loop("engine_loop", "Engine", 0.0)
		Sfx.set_loop("engine_idle_loop", "Engine", 0.0)
	else:
		var load := 1.0 if gas_on else 0.55
		Sfx.set_loop("engine_loop", "Engine", clampf(0.15 + r * 0.6, 0.0, 0.8) * load, 0.7 + r * 1.1)
		Sfx.set_loop("engine_idle_loop", "Engine", clampf(0.4 - r * 0.6, 0.0, 0.4), 1.0)
	Sfx.set_loop("wind_loop", "Tyres", clampf(r - 0.35, 0.0, 0.6), 0.8 + r * 0.4)
	var tyre_slip := maxf(player.drift * 0.8, (clampf(r * 0.55, 0.0, 0.55) if player.braking else 0.0)) if player and alive else 0.0
	Sfx.set_loop("screech_loop", "Tyres", clampf(tyre_slip, 0.0, 0.7), 0.9 + r * 0.2)
	Sfx.set_loop("scrape_loop", "Impacts", clampf(scrape * 0.5, 0.0, 0.3), 1.0)
	Sfx.set_loop("rain_loop", "Tyres", 0.35 * sky.wet, 1.0)


func _show_results() -> void:
	state = "results"
	Sfx.stop_loops()
	if net != null:
		Game.keep_net_race(net)
	race.estimate()  # projected finishing times for cars still on track
	var rows := []
	for c in race.order:
		rows.append({
			"name": c.name, "car": c.def.id, "color": c.color.to_html(false), "is_player": c.is_player,
			"finished": c.finished, "time": c.finish_time if c.finished else c.est,
			"best_lap": c.best_lap, "fans": int(c.fans), "wrecks": c.wrecks, "hits": c.hits,
		})
	Game.finish_race({
		"city": city_id, "env": env_id, "place": player.place, "n": race.cars.size(),
		"best_lap": player.best_lap, "time": player.finish_time, "rows": rows,
		"fans": int(player.fans), "event": str(Game.race_opts.event), "finished": player.finished,
		"hits": player.hits, "takedowns": player.takedowns, "wrecks": player.wrecks,
	})


func _update_weather(dt: float) -> void:
	if Settings.dynamic_weather and state == "race" and net == null:
		_weather_clock += dt
		if _weather_clock >= 70.0:
			_weather_clock = 0.0
			var cycle := ["dusk", "rain", "night", "golden", "day"]
			sky.transition_to(cycle[_weather_step % cycle.size()], 18.0)
			_weather_step += 1
			hud.feed(Data.t("race.weather_changing", Data.env_label(sky.env_id)), UiTheme.CYAN, 3.0)
	_light_clock += dt
	if _light_clock >= 0.15:
		_light_clock = 0.0
		props.update_lights(track.pos(track.geo(player.s, player.via), player.d), track.tangent(track.geo(player.s, player.via)))
	sky.advance(dt)
	if net == null:
		race.wet = sky.wet > 0.5
	# Material uniforms and car lamps only need a push while the weather moves.
	var env_now := Vector2(sky.wet, sky.night)
	if env_now != _env_pushed:
		_env_pushed = env_now
		road.set_wet(sky.wet)
		terrain.set_env(sky.wet, 0.0, sky.night)
		if sea != null:
			sea.set_env(sky.wet, sky.night)
		buildings.set_env(sky.night, sky.wet)
		props.set_night(sky.night)
		if river != null:
			river.set_env(sky.wet, sky.night)
		if quarters != null:
			quarters.set_night(sky.night)
		if infill != null:
			infill.set_env(sky.night, sky.wet)
		for car in cars:
			car.set_night(sky.night)
		CarVisual.set_wet(sky.wet)


# ------------------------------------------------------------------ online
## The Race every phone builds from the host's settings; this phone drives
## its own slot's car.
func _build_online_race() -> void:
	var o := NetRace.race_options(Game.net.config)
	o["wet"] = sky.wet
	race = Race.new(track, o)
	race.started = false
	net = NetRace.new(race, Game.net.lockstep)
	player = net.local_car()
	print("RACE online seed=%d humans=%d bots=%d slot=%d" % [int(o.get("seed", 0)), race.humans.size(), int(o.get("bots", 0)), Game.net.slot])
	_build_race_visuals()


## One frame of an online race: network, then as many lockstep ticks as
## the clock owes and everyone's input allows.
func _online_frame(dt: float) -> void:
	for e in Game.net.poll() if Game.net != null else []:
		match str(e.t):
			"left":
				var who := int(e.slot)
				hud.feed(Data.t("online.left", race.humans[who].name if who < race.humans.size() else "?"), UiTheme.AMBER, 4.0)
			"closed":
				_net_closed_t = 0.0
				hud.center(Data.t("online.host_left"), "", 3.0)
	if _net_closed_t >= 0.0:
		_net_closed_t += dt
		if _net_closed_t > 3.0:
			Sfx.stop_loops()
			Game.leave_online()
			Game.goto("menu")
		return
	acc = minf(acc + dt, DT * 8.0)
	var steps := 0
	while acc >= DT and steps < 4:
		for i in race.cars.size():
			RenderPose.capture_into(_previous_poses[i], race.cars[i])
		var bytes := PackedByteArray()
		if net.lockstep.needs_local_input():
			bytes = net.capture(input.apply) if state == "race" else CarState.Ctrl.new().pack([])
		if not net.step(bytes):
			break
		acc -= DT
		steps += 1
	_poses_fresh = false
	if steps == 0 and acc >= DT:
		_net_stall_t += dt
		_net_recent_stall = 3.0
	else:
		_net_stall_t = 0.0
	_net_recent_stall = maxf(0.0, _net_recent_stall - dt)
	_update_net_badge(dt)
	if state == "countdown":
		var n := int(ceil(net.countdown_left()))
		if n != cd_n and n >= 1 and n <= 3:
			cd_n = n
			hud.center(str(n), "", 0.9)
			Sfx.play("beep", "UI", -4.0)
			Announcer.say(str(n))
		if race.started:
			state = "race"
			hud.center(Data.t("race.go"), "", 1.0)
			Sfx.play("go", "UI", -2.0)
			Announcer.say("go")
		cam.follow(player, dt)
		_engine_audio(0.12, false, true, 0.0, dt)
		return
	_events()
	input.sync_actions()
	if state == "race" and not last500:
		var left := race.distance - player.progress
		if player.lap == race.laps - 1 and left > 0.0 and left < 500.0:
			last500 = true
			hud.center(Data.t("race.last_500"), "", 2.0)
			Sfx.play("lap", "UI", -4.0)
	var player_pose := frame_poses()[race.cars.find(player)]
	if state == "finish":
		cam.follow_finish(player, dt, player_pose)
		fin_t += dt
		if fin_t > 4.2:
			_show_results()
	else:
		cam.follow(player, dt, player_pose)
	_engine_audio(absf(player.v) / float(player.def.vmax), player.gas_on, player.wreck_t <= 0.0, player.scrape, dt)


## Connection, top right under the map: green while all is well, amber
## when the ping is high or the race has had to wait recently, red naming
## who it is waiting for once a wait passes half a second.
func _update_net_badge(dt: float) -> void:
	if _net_badge == null:
		_net_badge = UiTheme.label("", 20, UiTheme.GREEN)
		_net_badge.name = "NetBadge"
		_net_badge.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		_net_badge.offset_left = -320
		_net_badge.offset_right = -16
		_net_badge.offset_top = 214
		_net_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_net_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hud.add_child(_net_badge)
	_net_badge_t -= dt
	if _net_badge_t > 0.0 and _net_stall_t <= 0.5:
		return
	_net_badge_t = 0.25
	var ms := Game.net.ping_ms() if Game.net != null else 0
	if _net_stall_t > 0.5:
		var who: Array = net.lockstep.waiting_for().map(func(s: int) -> String: return race.humans[s].name)
		_net_badge.text = Data.t("online.badge.waiting", ", ".join(who) if not who.is_empty() else "?")
		_net_badge.add_theme_color_override("font_color", UiTheme.RED)
	elif _net_recent_stall > 0.0 or ms > 120:
		_net_badge.text = Data.t("online.badge.weak", ms)
		_net_badge.add_theme_color_override("font_color", UiTheme.AMBER)
	else:
		_net_badge.text = Data.t("online.badge.ok", ms)
		_net_badge.add_theme_color_override("font_color", UiTheme.GREEN)


## Online the pause menu is only a way out: the race keeps running under it.
func _toggle_online_menu() -> void:
	pause_ui.visible = not pause_ui.visible
	_controls_ui.hide()
	_pause_box.show()
	for b in _pause_box.find_children("*", "Button", true, false):
		var keep: bool = b.text in [Data.t("pause.resume"), Data.t("pause.quit")]
		b.visible = keep
	input.visible = not pause_ui.visible
