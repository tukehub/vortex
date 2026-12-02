class_name ArenaScene
extends Node3D
## Points mode: the walled oval, its cars, the camera, sound and UI around
## the Arena simulation. States: countdown -> play -> over -> results.

const DT := FixedStep.DT
const RenderPose = preload("res://scripts/game/render_pose.gd")
const OVER_TIME := 3.2           # seconds between time up and the results
const ARENA_SPACE := 0.35        # reverb amount (Sfx.set_mix) inside the walled square

var city_id: String
var arena: Arena
var player: ArenaCar
var cars: Array[CarVisual] = []
var driving: FxVisual.DrivingParticles
var _driving_visuals := {}
var _wall_contacts := {}
var pads: Array[Sprite3D] = []
var cam: ArenaCamera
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
var pause_ui: PauseMenu
var state := "countdown"
var paused := false
var _step_clock := FixedStep.new()
var cd_t := 3.2
var cd_n := 4
var over_t := 0.0
var _hurry_said := false
var _sound_cooldowns := {}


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
	statue = await ArenaWorld.build(self, city_id, staged)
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
		var visual := CarVisual.spawn(self, c, c.is_player)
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
	cam = ArenaCamera.new()
	add_child(cam)
	cam.current = true
	_build_ui()
	cam.follow(player, 0.0)
	set_process(true)
	set_process_unhandled_input(true)
	is_built = true
	built.emit()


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
	pause_ui = PauseMenu.new()
	pause_ui.setup(layer, Vector2(200, 150), toggle_pause)
	pause_ui.add_quit()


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
				_step_clock.debt = 0.0
				hud.center(Data.t("race.go"), "", 1.0)
				Sfx.play("go", "UI", -2.0)
				Announcer.say("go")
		"play", "over":
			if state == "play":
				input.apply(player)
			else:
				over_t += elapsed
				elapsed *= FixedStep.finish_scale(over_t)
			for step in _step_clock.arena_ticks(elapsed):
				for i in arena.cars.size():
					RenderPose.capture_world_into(_previous[i], arena.cars[i])
				arena.step(DT)
			_events()
			if state == "play" and not _hurry_said and arena.time_limit >= 60.0 and arena.time_left() <= 30.0:
				_hurry_said = true
				Announcer.say("hurry_up")
			if state == "over" and over_t >= OVER_TIME:
				_show_results()
				return
	var alpha := clampf(_step_clock.debt / DT, 0.0, 1.0) if state in ["play", "over"] else 1.0
	var player_pose := {}
	for i in cars.size():
		# One dictionary per car, rewritten every frame (cleared: draw the state).
		while _poses.size() <= i:
			_poses.append({})
		var pose := RenderPose.sample_world_into(_poses[i], _previous[i], arena.cars[i], alpha)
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
	cam.follow(player, dt, player_pose)
	driving.update(arena.cars, _driving_visuals, cam.global_position, elapsed, state == "play", false, _wall_contacts)
	_engine_audio()
	Sfx.listener_pos = cam.global_position
	# The walled square and its grandstands give a constant, modest echo.
	Sfx.set_mix(Sfx.danger_of(player) if state != "over" else 0.0, ARENA_SPACE)


# ------------------------------------------------------------------ weapons
## Hand the square's weapons to the pools, each drawn back along its flight
## by the part of a step the cars have not reached yet.
func _draw_weapons(alpha: float) -> void:
	# world_units is the effects' reusable buffer: emptied, never swapped
	# for the shared read-only NO_UNITS.
	if arena.projs.is_empty() and arena.mines.is_empty() and arena.domes.is_empty():
		effects.world_units.clear()
		return
	var lag := (1.0 - alpha) * DT
	var units := effects.world_units
	units.clear()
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


func _engine_audio() -> void:
	var alive := player.wreck_t <= 0.0 and state != "over"
	var ratio := clampf(absf(player.v) / (float(player.def.vmax) * Arena.SPEED), 0.0, 1.3)
	Sfx.set_engine_loops(ratio, player.gas_on, alive)
	Sfx.set_contact_loops(ratio, player.drift * 0.8 if alive else 0.0, player.scrape)


func _allow_sound(key: String, gap: float) -> bool:
	return Sfx.allow_sound(_sound_cooldowns, key, Time.get_ticks_msec() * 0.001, gap)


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
					cam.add_kick(-(e.dir as Vector2), 0.35)
					Sfx.haptic("score")
				elif victim == player:
					hud.flash(UiTheme.RED, 0.3)
					hud.feed(Data.t("arena.hit_by", c.name), UiTheme.RED)
					cam.add_kick(e.dir, 0.9 if bool(e.ram) else 0.6)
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
				Sfx.play_powerup(str(e.type), _at(e), -2.0)
				if c == player:
					Sfx.haptic("fire")
			"wall":
				_wall_contacts[c] = Vector3(e.x, 0.35 + Arena.ground(Vector2(e.x, e.z)), e.z)
				if c == player and _allow_sound("wall", 0.4):
					Sfx.play("wall_impact", "Impacts", -4.0)
					cam.add_kick(e.dir, minf(0.5, float(e.imp) / 40.0))
					Sfx.haptic("wall")
			"bump":
				if (e.a == player or e.b == player) and _allow_sound("bump", 0.2):
					Sfx.play("impact_soft", "Impacts", -6.0)
			"respawn":
				if c == player:
					Sfx.play("respawn", "Pickups", -6.0)
					cam.snap = true
			"cycle":
				if c == player:
					Sfx.ui_click()
			"hit":
				var by: ArenaCar = e.by
				Sfx.play_at("impact_hard", _at(e), "Impacts", -3.0)
				if c == player:
					hud.flash(UiTheme.RED, 0.3)
					hud.feed(Data.t("arena.weapon_hit_you", [by.name if by != null else "?", Data.pw_name(str(e.kind))]), UiTheme.RED)
					cam.add_kick(e.dir, 0.6)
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
