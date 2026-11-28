class_name Menu
extends Node3D
## Title / city / driver+car / settings / help / credits. Code-built UI over a
## small 3D garage showing the selected car.

var ui: Control
var pages := {}
var page := "title"
var back_to := "title"
var garage_car: CarVisual
var garage_pivot: Node3D
var garage_env: Environment
var garage_probe: ReflectionProbe
var garage_floor: MeshInstance3D
## The race page: the car on a turntable podium in front of a photograph
## of the chosen city (BG_CANVAS draws the layer below the 3D garage).
var garage_podium: Node3D
var backdrop_layer: CanvasLayer
var backdrop_city := ""
var _backdrops: Array[TextureRect] = []
var _backdrop_front := 0
var _backdrop_cache := {}
var _photo_credit: Label
const BACKDROP_LAYER := -1
const BACKDROP_FADE := 0.35
const GARAGE_HDRI := "res://assets/hdri/sky_dusk.hdr"
const GARAGE_SKY_ENERGY := 0.4
const GARAGE_FLOOR_ROUGHNESS := 0.12
const NO_POINTER := -2
const MOUSE_POINTER := -1
var _garage_pointer := NO_POINTER
var _garage_inspected := false
var _diff_btns: Array[Button] = []
var _lap_value: Label
var _lap_minus: Button
var _direction: Button
var _weather: Button
var _mode: Button
var _cup_button: Button
var _cup_stars: Label
var cup_cards: Array[Button] = []
## The choices the mode button steps through: a race, or points for 2 or 3 minutes.
const MODES := [{"mode": "race", "minutes": 0}, {"mode": "points", "minutes": 2}, {"mode": "points", "minutes": 3}]
var _lap_plus: Button
## Race page city picker: name, arrows, and why a locked city cannot start.
var _city_title: Label
var _city_prev: Button
var _city_next: Button
var _city_note: Label
## Race page car picker: the chosen car's name, arrows and how it drives.
var _race_car_name: Label
var _race_car_prev: Button
var _race_car_next: Button
var _race_car_bars := {}         # RACE_CAR_STATS key -> ProgressBar
var _race_car_line: Label
const RACE_CAR_STATS := ["vmax", "acc", "grip", "hp"]
var _play: Button
var _drv_name: LineEdit
var _name_chip: Button
var _lobby_status: Label
var _lobby_idle: VBoxContainer
var _lobby_room: VBoxContainer
var _lobby_address: LineEdit
var _lobby_ip: Label
var _lobby_bots_row: HBoxContainer
var _lobby_bots_value: Label
var _lobby_start: Button
var _lobby_count: Label
var _lobby_rows: Array[Label] = []
var _lobby_bots := 2
var _lobby_note := ""
var _fans_chip: Button
const ICON_PERSON := preload("res://assets/ui/icons/person.svg")
const ICON_STAR := preload("res://assets/ui/icons/star.svg")
const ICON_GEAR := preload("res://assets/ui/icons/gear.svg")
const ICON_HELP := preload("res://assets/ui/icons/help.svg")
var _fans_label: Label
var _buy_btn: Button
var _garage_tabs: HBoxContainer
var _garage_lists := {}          # tab -> its list
var _shop_btns := {}             # "kind:id" -> button
var _garage_tab := "model"
## A shop item tried on but not bought: {"kind", "id"}, or empty.
var _preview := {}
const GARAGE_TABS := ["model", "paint", "rim", "livery", "driver"]
var _model_btns := {}            # Data.MODELS id -> button
var _model_desc: Label
var _stat_bars := {}             # Data.MODEL_STATS key -> ProgressBar
var _top_speed: Label
var _car_desc: Label
var _set_rows := {}


func _ready() -> void:
	Quality.apply_viewport(get_viewport())
	_build_garage()
	_build_backdrop()
	_build_ui()
	get_window().focus_exited.connect(func(): _garage_pointer = NO_POINTER)
	# Back from a cup race, the cup is where the player was.
	show_page("cup" if not str(Game.race_opts.event).is_empty() else "title")


# ------------------------------------------------------------------ garage
func _build_garage() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	# An HDRI behind the car (3.3) instead of a flat colour: it is what the
	# paint, glass and the glossy floor reflect.
	e.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var pano := PanoramaSkyMaterial.new()
	pano.panorama = load(GARAGE_HDRI)
	pano.energy_multiplier = GARAGE_SKY_ENERGY
	sky.sky_material = pano
	sky.radiance_size = Sky.RADIANCE_SIZE_128 if Quality.preset == "low" else Sky.RADIANCE_SIZE_256
	e.sky = sky
	e.sky_rotation = Vector3(0.0, deg_to_rad(-100.0), 0.0)
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.78, 0.85, 1.0)
	e.ambient_light_energy = 0.8
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.glow_enabled = true
	e.glow_intensity = 0.5
	e.glow_bloom = 0.1
	e.glow_hdr_threshold = 1.1
	e.ssao_enabled = bool(Quality.p.ssao)
	# Forward+ only (Quality.p): the floor mirrors the car itself.
	e.ssr_enabled = bool(Quality.p.ssr)
	e.ssr_max_steps = int(Quality.p.ssr_steps)
	# The floor's far edge melts into the sky's horizon.
	e.fog_enabled = true
	e.fog_mode = Environment.FOG_MODE_DEPTH
	e.fog_light_color = Color("273445")
	e.fog_aerial_perspective = 1.0
	e.fog_depth_begin = 16.0
	e.fog_depth_end = 40.0
	e.fog_sky_affect = 0.0
	env.environment = e
	add_child(env)
	garage_env = e
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-42, 35, 0)
	key.light_energy = 2.7
	key.light_color = Color(1.0, 0.95, 0.9)
	key.shadow_enabled = true
	add_child(key)
	var rim := OmniLight3D.new()
	rim.position = Vector3(-4, 2.5, -5)
	rim.light_color = UiTheme.CYAN
	rim.light_energy = 6.0
	rim.omni_range = 14.0
	add_child(rim)
	var fill := OmniLight3D.new()
	fill.position = Vector3(5, 1.5, 4)
	fill.light_color = UiTheme.PINK
	fill.light_energy = 4.0
	fill.omni_range = 14.0
	add_child(fill)
	var ground := MeshInstance3D.new()
	ground.name = "GarageFloor"
	var pm := PlaneMesh.new()
	pm.size = Vector2(1200, 1200)
	ground.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.09, 0.11, 0.14)
	fm.roughness = GARAGE_FLOOR_ROUGHNESS
	fm.metallic = 0.0
	fm.metallic_specular = 0.5
	ground.material_override = fm
	add_child(ground)
	garage_floor = ground
	# One box-projected probe around the car: lights, floor and sky, never
	# the car (it turns, and a frozen copy would turn with it).
	garage_probe = ReflectionProbe.new()
	garage_probe.name = "GarageProbe"
	garage_probe.update_mode = ReflectionProbe.UPDATE_ONCE
	garage_probe.size = Vector3(90.0, 14.0, 90.0)
	garage_probe.blend_distance = 30.0
	garage_probe.origin_offset = Vector3(0.0, -5.0, 0.0)
	garage_probe.position = Vector3(0.0, 6.2, 0.0)
	garage_probe.box_projection = true
	garage_probe.cull_mask = RaceReflections.PROBE_MASK
	garage_probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
	garage_probe.enable_shadows = false
	garage_probe.visible = Quality.preset != "low"
	add_child(garage_probe)
	garage_pivot = Node3D.new()
	garage_pivot.rotation.y = deg_to_rad(-122.0)
	garage_pivot.position.x = 4.0
	add_child(garage_pivot)
	garage_podium = _podium()
	garage_pivot.add_child(garage_podium)
	var cam := Camera3D.new()
	add_child(cam)
	cam.position = Vector3(8.0, 3.3, 11.0)
	cam.look_at(Vector3(0.0, 0.65, 0.0))
	cam.fov = 38
	cam.current = true
	_garage_cam = cam
	_set_garage_car(str(Game.race_opts.car))


## The turntable the car stands on in front of a city photograph: a dark
## satin disc with a lit cyan rim, turning with the car.
func _podium() -> Node3D:
	var root := Node3D.new()
	root.name = "GaragePodium"
	root.visible = false
	var disc := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 2.85
	cyl.bottom_radius = 2.95
	cyl.height = 0.22
	cyl.radial_segments = 96
	disc.mesh = cyl
	disc.position.y = -0.11
	var top := StandardMaterial3D.new()
	top.albedo_color = Color(0.025, 0.03, 0.04)
	top.roughness = 0.3
	top.metallic = 0.0
	disc.material_override = top
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(disc)
	var rim := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 2.87
	torus.outer_radius = 2.94
	torus.rings = 96
	torus.ring_segments = 8
	rim.mesh = torus
	rim.position.y = -0.015
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = UiTheme.CYAN
	glow.emission_enabled = true
	glow.emission = UiTheme.CYAN
	glow.emission_energy_multiplier = 2.2
	rim.material_override = glow
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(rim)
	return root


## The photograph layer under the garage: two images to cross-fade between
## and a shade that darkens the panel's side and the foot of the frame.
func _build_backdrop() -> void:
	backdrop_layer = CanvasLayer.new()
	backdrop_layer.name = "CityBackdrop"
	backdrop_layer.layer = BACKDROP_LAYER
	backdrop_layer.visible = false
	add_child(backdrop_layer)
	garage_env.background_canvas_max_layer = BACKDROP_LAYER
	_backdrops.clear()
	for i in 2:
		var img := TextureRect.new()
		img.name = "Photo%d" % i
		img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		img.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		img.mouse_filter = Control.MOUSE_FILTER_IGNORE
		img.modulate.a = 0.0
		backdrop_layer.add_child(img)
		_backdrops.append(img)
	for shade in [_backdrop_shade(Vector2(0.0, 0.5), Vector2(1.0, 0.5), [0.0, 0.42, 0.7], [0.78, 0.35, 0.0]),
			_backdrop_shade(Vector2(0.5, 0.0), Vector2(0.5, 1.0), [0.0, 0.18, 0.62, 1.0], [0.35, 0.0, 0.0, 0.7])]:
		backdrop_layer.add_child(shade)


func _backdrop_shade(from: Vector2, to: Vector2, offsets: Array, alphas: Array) -> TextureRect:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array(offsets)
	var colors := PackedColorArray()
	for a: float in alphas:
		colors.append(Color(0.02, 0.03, 0.06, a))
	grad.colors = colors
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill_from = from
	tex.fill_to = to
	var r := TextureRect.new()
	r.texture = tex
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## The race page shows the city's photograph behind the car on its
## podium; every other page the garage, its sky and its floor.
func _show_backdrop(on: bool) -> void:
	var path := Data.backdrop_path(race_city()) if on else ""
	on = on and not path.is_empty()
	backdrop_layer.visible = on
	garage_env.background_mode = Environment.BG_CANVAS if on else Environment.BG_SKY
	garage_env.fog_enabled = not on
	garage_floor.visible = not on
	garage_podium.visible = on
	if _photo_credit != null:
		_photo_credit.visible = on
	if on:
		_set_backdrop(race_city())
	else:
		backdrop_city = ""


## Cross-fades the backdrop to city `id`'s photograph.
func _set_backdrop(id: String) -> void:
	if id == backdrop_city:
		return
	var path := Data.backdrop_path(id)
	if path.is_empty():
		return
	if not _backdrop_cache.has(id):
		_backdrop_cache[id] = load(path)
	var first := backdrop_city.is_empty()
	backdrop_city = id
	var back := _backdrops[1 - _backdrop_front]
	var front := _backdrops[_backdrop_front]
	back.texture = _backdrop_cache[id]
	# Over the old photograph, under the shades.
	backdrop_layer.move_child(back, 1)
	_backdrop_front = 1 - _backdrop_front
	if first or not is_inside_tree():
		back.modulate.a = 1.0
		front.modulate.a = 0.0
	else:
		back.modulate.a = 0.0
		var tw := create_tween().set_parallel(true)
		tw.tween_property(back, "modulate:a", 1.0, BACKDROP_FADE)
		tw.tween_property(front, "modulate:a", 0.0, BACKDROP_FADE)
	if _photo_credit != null:
		_photo_credit.text = Data.t("menu.photo_credit", Data.t("backdrop.%s" % id))


## The garage car in paint `id`, on the chosen (or tried) car.
func _set_garage_car(id: String) -> void:
	if garage_car:
		garage_car.queue_free()
	var def: Dictionary = Data.car(id, str(Game.race_opts.model))
	garage_car = CarVisual.new()
	garage_pivot.add_child(garage_car)
	garage_car.setup(def, Color.html(def.color), false, {"rim": garage_choice("rim"), "livery": garage_choice("livery")})
	garage_car.set_night(0.0)
	RaceReflections.hide_from_probes(garage_car)


## Seconds since the last touch, key or pointer move; Quality idles the
## frame rate after IDLE_AFTER of them.
const IDLE_AFTER := 4.0
var _idle_t := 0.0


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch or event is InputEventScreenDrag or event is InputEventMouse \
			or event is InputEventKey or event is InputEventJoypadButton:
		_idle_t = 0.0
		Quality.set_idle_paced(false)


func _exit_tree() -> void:
	Quality.set_idle_paced(false)


func _process(dt: float) -> void:
	_idle_t += dt
	# A LAN session keeps the chosen rate: the lobby polls its peers here.
	Quality.set_idle_paced(_idle_t > IDLE_AFTER and _garage_pointer == NO_POINTER and Game.net == null)
	_poll_lobby()
	garage_pivot.position.x = move_toward(garage_pivot.position.x, _car_x, dt * 6.0)
	garage_pivot.position.y = move_toward(garage_pivot.position.y, _car_y, dt * 3.0)
	if _garage_cam != null:
		_garage_cam.fov = move_toward(_garage_cam.fov, float(CAR_FOV.get(page, CAR_FOV_DEFAULT)), dt * 30.0)
	if not _garage_inspected and _garage_pointer == NO_POINTER:
		garage_pivot.rotate_y(dt * 0.25)


func _rotation_area() -> Control:
	var area := Control.new()
	area.name = "GarageRotation"
	area.mouse_default_cursor_shape = Control.CURSOR_DRAG
	area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var hint := UiTheme.label(Data.t("garage.rotate"), 21, UiTheme.TEXT, false, HORIZONTAL_ALIGNMENT_CENTER)
	area.add_child(hint)
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_top -= 16
	hint.offset_bottom -= 16
	area.gui_input.connect(_rotate_garage.bind(area))
	return area


func _rotate_garage(event: InputEvent, area: Control) -> void:
	# The project mirrors mouse and touch events. Use only the original pointer.
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	var pointer := MOUSE_POINTER
	var motion := 0.0
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		pointer = event.index
	if event is InputEventMouseButton and event.button_index != MOUSE_BUTTON_LEFT:
		return
	if event is InputEventMouseButton or event is InputEventScreenTouch:
		if event.pressed and not event.canceled and _garage_pointer == NO_POINTER:
			_garage_pointer = pointer
		elif (not event.pressed or event.canceled) and pointer == _garage_pointer:
			_garage_pointer = NO_POINTER
	elif event is InputEventMouseMotion or event is InputEventScreenDrag:
		motion = event.relative.x
	if pointer == _garage_pointer and motion != 0.0:
		_garage_inspected = true
		garage_pivot.rotate_y(motion * TAU / maxf(1.0, area.size.x))


# ------------------------------------------------------------------ ui
func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	ui = UiTheme.safe_area(layer)
	ui.theme = UiTheme.theme()
	pages.title = _page_title()
	pages.race = _page_race()
	pages.online = _page_online()
	pages.car = _page_car()
	pages.cup = _page_cup()
	pages.settings = _page_settings()
	pages.help = _page_help()
	pages.credits = _page_credits()
	for k in pages:
		ui.add_child(pages[k])


func show_page(name: String) -> void:
	if name == "city":
		name = "title"
	var changed := page != name
	page = name
	_garage_pointer = NO_POINTER
	for k in pages:
		pages[k].visible = (k == name)
	# The page shown is right at once; only its arrival is animated. Going
	# back to the title comes in from the left, everything else from the right.
	if changed and pages.has(name):
		UiTheme.slide_in(pages[name], Vector2(-56.0 if name == "title" else 56.0, 0.0))
	if name == "settings":
		_refresh_settings()
	if name in ["cup", "title"]:
		_refresh_cup()
	if name in ["title", "race"]:
		_refresh_city()
	if name == "race":
		_refresh_race_car()
	if name == "title":
		_refresh_title()
	if name == "online":
		_refresh_lobby()
	_place_car(name)
	_show_backdrop(name == "race")
	if name == "car":
		_refresh_car()
	elif not _preview.is_empty():
		# Leaving the garage puts back what the player owns.
		_preview = {}
		_set_garage_car(str(Game.race_opts.car))


## Where the garage car stands for each page: centre stage on the title,
## to the right of the panels elsewhere.
const CAR_X := {"title": 0.6, "online": 1.3, "race": 4.5}
const CAR_X_DEFAULT := 4.0
var _car_x := CAR_X_DEFAULT
## On the race page the car rides higher on its podium, clear of its card.
const CAR_Y := {"race": 0.35}
var _car_y := 0.0
## The title frames the car closer than the pages with panels.
const CAR_FOV := {"title": 30.0}
const CAR_FOV_DEFAULT := 38.0
var _garage_cam: Camera3D


func _place_car(name: String) -> void:
	_car_x = float(CAR_X.get(name, CAR_X_DEFAULT))
	_car_y = float(CAR_Y.get(name, 0.0))


func _page(shade_a: float) -> Control:
	var c := Control.new()
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.visible = false
	c.add_child(UiTheme.shade(shade_a))
	return c


func _margin(parent: Control, m := 36) -> MarginContainer:
	var mc := MarginContainer.new()
	mc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mc.add_theme_constant_override("margin_left", m)
	mc.add_theme_constant_override("margin_right", m)
	mc.add_theme_constant_override("margin_top", m - 10)
	mc.add_theme_constant_override("margin_bottom", m - 10)
	parent.add_child(mc)
	return mc


func _eyebrow(text: String) -> Label:
	var l := UiTheme.label(text.to_upper(), 22, UiTheme.CYAN)
	l.add_theme_constant_override("line_spacing", 0)
	return l


func _bottombar(back_cb: Callable, next_text: String, next_cb: Callable) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	var b := UiTheme.button(Data.t("common.back"), Color(0, 0, 0, 0), 160)
	b.pressed.connect(func(): Sfx.ui_back(); back_cb.call())
	h.add_child(b)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(sp)
	if next_text != "":
		var n := UiTheme.button(next_text, UiTheme.PINK.darkened(0.25), 200)
		n.pressed.connect(func(): Sfx.ui_click(); next_cb.call())
		h.add_child(n)
	return h


func _seg(options: Array, on_pick: Callable) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	for i in options.size():
		var b := UiTheme.button(str(options[i]))
		b.toggle_mode = true
		b.pressed.connect(func(): Sfx.ui_click(); on_pick.call(i))
		h.add_child(b)
	return h


func _seg_set(h: HBoxContainer, idx: int) -> void:
	for i in h.get_child_count():
		var b := h.get_child(i) as Button
		b.button_pressed = (i == idx)
		if i == idx:
			b.add_theme_stylebox_override("normal", UiTheme.flat(Color(UiTheme.CYAN, 0.3), UiTheme.CYAN, 12))
		else:
			b.remove_theme_stylebox_override("normal")


# ------------------------------------------------------------------ title
## The home screen, laid out the way big mobile racers do it: the car is the
## picture, a slim bar on top carries the badge, who you are, your fans and
## the settings, and the modes are three large cards in the corner your
## thumb rests on. Everything else lives one tap deeper.
func _page_title() -> Control:
	var c := _page(0.0)
	c.add_child(_title_gradient())
	var mc := _margin(c, 30)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	mc.add_child(column)
	# --- top bar
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	column.add_child(top)
	var badge := TextureRect.new()
	badge.texture = LoadingRing.LOGO
	badge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	badge.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	badge.custom_minimum_size = Vector2(68, 68)
	var mask := ShaderMaterial.new()
	mask.shader = LoadingRing.MASK
	badge.material = mask
	top.add_child(badge)
	var brand := VBoxContainer.new()
	brand.add_theme_constant_override("separation", -6)
	brand.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(brand)
	brand.add_child(UiTheme.headline(Data.GAME_NAME.to_upper(), 46, UiTheme.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	brand.add_child(_eyebrow(Data.t("menu.eyebrow")))
	var grow := Control.new()
	grow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(grow)
	_name_chip = _chip(ICON_PERSON, "", UiTheme.TEXT)
	_name_chip.name = "NameChip"
	_name_chip.pressed.connect(func(): Sfx.ui_click(); show_page("car"); _show_garage_tab("driver"))
	top.add_child(_name_chip)
	_fans_chip = _chip(ICON_STAR, "", UiTheme.AMBER)
	_fans_chip.name = "FansChip"
	_fans_chip.pressed.connect(func(): Sfx.ui_click(); show_page("car"))
	top.add_child(_fans_chip)
	var help := _round_button(ICON_HELP, "")
	help.name = "HelpButton"
	help.pressed.connect(func(): Sfx.ui_click(); back_to = "title"; show_page("help"))
	top.add_child(help)
	var gear := _round_button(ICON_GEAR, "")
	gear.name = "SettingsButton"
	gear.pressed.connect(func(): Sfx.ui_click(); back_to = "title"; show_page("settings"))
	top.add_child(gear)
	# --- the car shows through the middle
	var middle := _rotation_area()
	middle.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(middle)
	# --- bottom: garage on the left, modes on the right
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 14)
	column.add_child(bottom)
	var garage := _mode_card(Data.t("menu.card.garage"), Data.t("menu.card.garage_sub"), UiTheme.VIOLET, false)
	garage.name = "GarageCard"
	garage.custom_minimum_size = Vector2(230, 150)
	garage.size_flags_vertical = Control.SIZE_SHRINK_END
	garage.pressed.connect(func(): Sfx.ui_click(); show_page("car"))
	bottom.add_child(garage)
	var spread := Control.new()
	spread.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(spread)
	_cup_button = _mode_card(Data.t("menu.cup"), "", UiTheme.AMBER, false)
	_cup_button.name = "CupButton"
	_cup_button.pressed.connect(func(): Sfx.ui_click(); show_page("cup"))
	bottom.add_child(_cup_button)
	var online := _mode_card(Data.t("menu.card.online"), Data.t("menu.card.online_sub"), UiTheme.PINK, false)
	online.name = "OnlineCard"
	online.pressed.connect(func(): Sfx.ui_click(); show_page("online"))
	bottom.add_child(online)
	var race := _mode_card(Data.t("menu.card.race"), Data.t("menu.card.race_sub"), UiTheme.CYAN, true)
	race.name = "RaceCard"
	race.pressed.connect(func(): Sfx.ui_click(); show_page("race"))
	bottom.add_child(race)
	return c


## A soft dark fade behind the top bar and the cards, so text reads over any
## paint without boxing the car in.
func _title_gradient() -> TextureRect:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.22, 0.6, 1.0])
	grad.colors = PackedColorArray([Color(0.02, 0.03, 0.06, 0.75), Color(0.02, 0.03, 0.06, 0.0), Color(0.02, 0.03, 0.06, 0.0), Color(0.02, 0.03, 0.06, 0.8)])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill_from = Vector2(0.5, 0.0)
	tex.fill_to = Vector2(0.5, 1.0)
	var r := TextureRect.new()
	r.texture = tex
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## A big tappable mode card: title, one line under it, an accent bar.
## `primary` fills it with the accent, for the one mode most people want.
func _mode_card(title: String, sub: String, accent: Color, primary: bool) -> Button:
	var card := Button.new()
	card.custom_minimum_size = Vector2(290 if primary else 210, 150)
	card.size_flags_vertical = Control.SIZE_SHRINK_END
	var bg := accent.darkened(0.55) if primary else Color(0.03, 0.05, 0.09, 0.82)
	card.add_theme_stylebox_override("normal", UiTheme.flat(bg, Color(accent, 0.9 if primary else 0.35), 18))
	card.add_theme_stylebox_override("hover", UiTheme.flat(bg.lightened(0.08), accent, 18))
	card.add_theme_stylebox_override("pressed", UiTheme.flat(bg.darkened(0.2), accent, 18))
	card.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	card.button_down.connect(func(): UiTheme.press(card))
	var m := MarginContainer.new()
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 18)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_child(v)
	var bar := ColorRect.new()
	bar.color = accent
	bar.custom_minimum_size = Vector2(34, 4)
	bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(bar)
	var push := Control.new()
	push.size_flags_vertical = Control.SIZE_EXPAND_FILL
	push.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(push)
	var t := UiTheme.headline(title.to_upper(), 40 if primary else 34, UiTheme.TEXT, HORIZONTAL_ALIGNMENT_LEFT)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(t)
	var l := UiTheme.label(sub, 20, UiTheme.TEXT if primary else UiTheme.MUTED)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(l)
	card.set_meta(&"sub", l)
	return card


## A pill in the top bar: icon and a value.
func _chip(icon: Texture2D, text: String, col: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.icon = icon
	b.add_theme_constant_override("icon_max_width", 26)
	b.add_theme_constant_override("h_separation", 10)
	b.add_theme_font_size_override("font_size", 24)
	b.add_theme_color_override("font_color", col)
	b.custom_minimum_size = Vector2(0, 54)
	for st in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(st, _pill(Color(0.03, 0.05, 0.09, 0.78 if st == "normal" else 0.95)))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return b


func _pill(bg: Color) -> StyleBoxFlat:
	var st := UiTheme.flat(bg, Color(1, 1, 1, 0.14), 27, 1)
	st.content_margin_left = 18
	st.content_margin_right = 20
	return st


## A round icon button for the top bar (settings, help).
func _round_button(icon: Texture2D, text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.icon = icon
	b.expand_icon = icon != null
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_theme_font_size_override("font_size", 28)
	b.custom_minimum_size = Vector2(54, 54)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var st := UiTheme.flat(Color(0.03, 0.05, 0.09, 0.78), Color(1, 1, 1, 0.14), 27, 1)
	st.content_margin_left = 13
	st.content_margin_right = 13
	st.content_margin_top = 13
	st.content_margin_bottom = 13
	for state in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(state, st)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b


func _refresh_title() -> void:
	if _name_chip != null:
		_name_chip.text = Settings.display_name()
	if _fans_chip != null:
		_fans_chip.text = str(Progress.fans)


# ------------------------------------------------------------------ free race setup
## Everything a free race can be set to, one tap behind the race card.
func _page_race() -> Control:
	var c := _page(0.15)
	var panel := UiTheme.panel(24)
	panel.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	panel.offset_left = 28
	panel.offset_right = 592
	panel.offset_top = 24
	panel.offset_bottom = -24
	panel.add_theme_stylebox_override("panel", UiTheme.flat(Color(0.025, 0.055, 0.09, 0.9), Color(1, 1, 1, 0.16), 24))
	c.add_child(panel)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 14)
	panel.add_child(v)
	v.add_child(_eyebrow(Data.t("menu.card.race")))
	var city_row := HBoxContainer.new()
	city_row.name = "CityPicker"
	city_row.add_theme_constant_override("separation", 8)
	_city_prev = UiTheme.button("‹")
	_city_prev.name = "CityPrev"
	_city_prev.custom_minimum_size = Vector2(52, 64)
	_city_prev.pressed.connect(func(): step_city(-1))
	city_row.add_child(_city_prev)
	_city_title = UiTheme.headline("", 56, UiTheme.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	_city_title.name = "CityName"
	_city_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_city_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	city_row.add_child(_city_title)
	_city_next = UiTheme.button("›")
	_city_next.name = "CityNext"
	_city_next.custom_minimum_size = Vector2(52, 64)
	_city_next.pressed.connect(func(): step_city(1))
	city_row.add_child(_city_next)
	v.add_child(city_row)
	_city_note = UiTheme.label("", 20, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_CENTER)
	_city_note.name = "CityNote"
	_city_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_city_note)
	v.add_child(UiTheme.spacer(4))
	var lap_row := HBoxContainer.new()
	lap_row.add_theme_constant_override("separation", 8)
	var lap_title := UiTheme.label(Data.t("menu.laps"), 25, UiTheme.CYAN)
	lap_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lap_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lap_row.add_child(lap_title)
	_lap_minus = UiTheme.button("−")
	_lap_minus.custom_minimum_size = Vector2(52, 48)
	_lap_minus.pressed.connect(func(): _change_laps(-1))
	lap_row.add_child(_lap_minus)
	_lap_value = UiTheme.headline("", 30, UiTheme.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	_lap_value.custom_minimum_size = Vector2(42, 48)
	_lap_value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lap_row.add_child(_lap_value)
	_lap_plus = UiTheme.button("+")
	_lap_plus.custom_minimum_size = Vector2(52, 48)
	_lap_plus.pressed.connect(func(): _change_laps(1))
	lap_row.add_child(_lap_plus)
	v.add_child(lap_row)
	_direction = UiTheme.button("")
	_direction.name = "RaceDirection"
	_direction.custom_minimum_size.y = 48
	_direction.pressed.connect(func():
		Sfx.ui_click()
		Game.race_opts.reverse = not bool(Game.race_opts.reverse)
		_refresh_city())
	# Direction and weather share one row so the page keeps its height.
	var options_row := HBoxContainer.new()
	options_row.add_theme_constant_override("separation", 10)
	_direction.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_direction.add_theme_font_size_override("font_size", 22)
	options_row.add_child(_direction)
	_weather = UiTheme.button("")
	_weather.name = "RaceWeather"
	_weather.custom_minimum_size.y = 48
	_weather.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_weather.add_theme_font_size_override("font_size", 22)
	_weather.pressed.connect(func():
		Sfx.ui_click()
		Game.race_opts.env = "day" if str(Game.race_opts.env) == "rainy" else "rainy"
		_refresh_city())
	options_row.add_child(_weather)
	v.add_child(options_row)
	_mode = UiTheme.button("")
	_mode.name = "GameMode"
	_mode.custom_minimum_size.y = 48
	_mode.add_theme_font_size_override("font_size", 22)
	_mode.pressed.connect(func():
		Sfx.ui_click()
		var next: Dictionary = MODES[(mode_index() + 1) % MODES.size()]
		Game.race_opts.mode = next.mode
		if int(next.minutes) > 0:
			Game.race_opts.points_minutes = next.minutes
		_refresh_city())
	v.add_child(_mode)
	var names := [Data.t("diff.0"), Data.t("diff.1"), Data.t("diff.2")]
	var difficulty := _seg(names, func(i: int): Game.race_opts.diff = i; _refresh_city())
	_diff_btns.clear()
	for b in difficulty.get_children():
		b.custom_minimum_size = Vector2(150, 50)
		_diff_btns.append(b)
	v.add_child(difficulty)
	var grow := Control.new()
	grow.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(grow)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	var back := UiTheme.button(Data.t("common.back"))
	back.custom_minimum_size = Vector2(170, 70)
	back.pressed.connect(func(): Sfx.ui_back(); show_page("title"))
	row.add_child(back)
	var play := UiTheme.button(Data.t("menu.start"), UiTheme.CYAN.darkened(0.45))
	_play = play
	play.name = "StartRace"
	play.custom_minimum_size.y = 70
	play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	play.add_theme_font_size_override("font_size", 34)
	play.pressed.connect(func():
		if not race_city_open():
			return
		Sfx.ui_click()
		Game.race_opts.event = ""
		Game.start_race())
	row.add_child(play)
	c.add_child(_race_car_card())
	_photo_credit = UiTheme.label("", 15, Color(1, 1, 1, 0.62), false, HORIZONTAL_ALIGNMENT_RIGHT)
	_photo_credit.name = "PhotoCredit"
	_photo_credit.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_photo_credit.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_photo_credit.offset_right = -30
	_photo_credit.offset_top = 22
	_photo_credit.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	_photo_credit.add_theme_constant_override("outline_size", 3)
	c.add_child(_photo_credit)
	return c


## The car the race starts with, in the corner under it: arrows step through
## every car (all open from the start), four slim bars say how it drives.
func _race_car_card() -> PanelContainer:
	var card := PanelContainer.new()
	card.name = "RaceCarPicker"
	card.add_theme_stylebox_override("panel", UiTheme.flat(Color(0.025, 0.055, 0.09, 0.84), Color(1, 1, 1, 0.16), 20))
	card.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	card.offset_right = -28
	card.offset_bottom = -24
	card.custom_minimum_size = Vector2(430, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	card.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var eyebrow := _eyebrow(Data.t("garage.tab.model"))
	eyebrow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(eyebrow)
	_race_car_line = UiTheme.label("", 18, UiTheme.MUTED, false, HORIZONTAL_ALIGNMENT_RIGHT)
	_race_car_line.name = "RaceCarLine"
	head.add_child(_race_car_line)
	var pick := HBoxContainer.new()
	pick.add_theme_constant_override("separation", 8)
	v.add_child(pick)
	_race_car_prev = UiTheme.button("‹")
	_race_car_prev.name = "RaceCarPrev"
	_race_car_prev.custom_minimum_size = Vector2(54, 54)
	_race_car_prev.add_theme_font_size_override("font_size", 32)
	_race_car_prev.pressed.connect(func(): step_car(-1))
	pick.add_child(_race_car_prev)
	_race_car_name = UiTheme.headline("", 32, UiTheme.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	_race_car_name.name = "RaceCarName"
	_race_car_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_race_car_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_race_car_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	pick.add_child(_race_car_name)
	_race_car_next = UiTheme.button("›")
	_race_car_next.name = "RaceCarNext"
	_race_car_next.custom_minimum_size = Vector2(54, 54)
	_race_car_next.add_theme_font_size_override("font_size", 32)
	_race_car_next.pressed.connect(func(): step_car(1))
	pick.add_child(_race_car_next)
	var stats := HBoxContainer.new()
	stats.name = "RaceCarStats"
	stats.add_theme_constant_override("separation", 10)
	v.add_child(stats)
	_race_car_bars.clear()
	for stat: String in RACE_CAR_STATS:
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", 2)
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_child(UiTheme.label(Data.t("garage.stat.%s" % stat), 14, UiTheme.MUTED))
		var bar := ProgressBar.new()
		bar.name = "RaceStat_" + stat
		bar.min_value = 0.0
		bar.max_value = 1.0
		bar.step = 0.0
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(80, 7)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.add_theme_stylebox_override("background", UiTheme.flat(Color(1, 1, 1, 0.1), Color(0, 0, 0, 0), 4, 0))
		bar.add_theme_stylebox_override("fill", UiTheme.flat(UiTheme.CYAN, UiTheme.CYAN, 4, 0))
		cell.add_child(bar)
		stats.add_child(cell)
		_race_car_bars[stat] = bar
	return card


## Steps the race page's car through every car and keeps the choice, as the
## garage's Makina tab does.
func step_car(direction: int) -> void:
	Sfx.ui_click()
	var ids: Array = Data.MODELS.map(func(m: Dictionary) -> String: return str(m.id))
	var i := ids.find(Data.model_id(str(Game.race_opts.model)))
	_preview = {}
	_choose("model", str(ids[posmod(i + direction, ids.size())]))
	_set_garage_car(garage_choice("paint"))
	_refresh_race_car()


func _refresh_race_car() -> void:
	if _race_car_name == null:
		return
	var id := Data.model_id(str(Game.race_opts.model))
	var ids: Array = Data.MODELS.map(func(m: Dictionary) -> String: return str(m.id))
	_race_car_name.text = Data.model_name(id).to_upper()
	for stat: String in _race_car_bars:
		(_race_car_bars[stat] as ProgressBar).value = Data.model_stat(id, stat)
	_race_car_line.text = Data.t("race_car.line", [roundi(float(Data.model(id).vmax) * 3.6), ids.find(id) + 1, ids.size()])


# ------------------------------------------------------------------ online lobby
## Racing friends on the same Wi-Fi (plan 7.3). One phone creates the game
## and shows its address; the others type it and join. The host picks how
## many bots fill the grid and starts; the race uses the host's settings.
func _page_online() -> Control:
	var c := _page(0.35)
	var panel := UiTheme.panel(24)
	panel.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	panel.offset_left = 28
	panel.offset_right = 640
	panel.offset_top = 24
	panel.offset_bottom = -24
	panel.add_theme_stylebox_override("panel", UiTheme.flat(Color(0.025, 0.055, 0.09, 0.92), Color(1, 1, 1, 0.16), 24))
	c.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	panel.add_child(v)
	v.add_child(_eyebrow(Data.t("online.eyebrow")))
	v.add_child(UiTheme.headline(Data.t("online.title"), 64, UiTheme.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	_lobby_status = UiTheme.label("", 24, UiTheme.MUTED)
	_lobby_status.name = "LobbyStatus"
	_lobby_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_lobby_status)
	# Not in a game yet: create one or join one.
	_lobby_idle = VBoxContainer.new()
	_lobby_idle.add_theme_constant_override("separation", 12)
	v.add_child(_lobby_idle)
	var host := UiTheme.button(Data.t("online.host"), UiTheme.PINK.darkened(0.45))
	host.name = "HostButton"
	host.custom_minimum_size.y = 64
	host.add_theme_font_size_override("font_size", 28)
	host.pressed.connect(func(): Sfx.ui_click(); lobby_host())
	_lobby_idle.add_child(host)
	var join_row := HBoxContainer.new()
	join_row.add_theme_constant_override("separation", 10)
	_lobby_idle.add_child(join_row)
	_lobby_address = LineEdit.new()
	_lobby_address.name = "HostAddress"
	_lobby_address.placeholder_text = Data.t("online.address_hint")
	_lobby_address.custom_minimum_size = Vector2(0, 60)
	_lobby_address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lobby_address.add_theme_font_size_override("font_size", 24)
	# The number pad of many phones has a comma or nothing where the dot
	# should be; the URL keyboard always has digits and a dot.
	_lobby_address.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_URL
	_lobby_address.text_submitted.connect(func(_t: String) -> void: lobby_join())
	join_row.add_child(_lobby_address)
	var join := UiTheme.button(Data.t("online.join"), UiTheme.CYAN.darkened(0.45))
	join.name = "JoinButton"
	join.custom_minimum_size = Vector2(170, 60)
	join.pressed.connect(func(): Sfx.ui_click(); lobby_join())
	join_row.add_child(join)
	var hint := UiTheme.label(Data.t("online.hint"), 20, UiTheme.MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lobby_idle.add_child(hint)
	# In a game: the address to share, bots, start.
	_lobby_room = VBoxContainer.new()
	_lobby_room.add_theme_constant_override("separation", 12)
	v.add_child(_lobby_room)
	_lobby_ip = UiTheme.headline("", 40, UiTheme.CYAN, HORIZONTAL_ALIGNMENT_LEFT)
	_lobby_ip.name = "LobbyAddress"
	_lobby_room.add_child(_lobby_ip)
	_lobby_bots_row = HBoxContainer.new()
	_lobby_bots_row.add_theme_constant_override("separation", 8)
	_lobby_room.add_child(_lobby_bots_row)
	var bots_title := UiTheme.label(Data.t("online.bots"), 25, UiTheme.TEXT)
	bots_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bots_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lobby_bots_row.add_child(bots_title)
	var minus := UiTheme.button("−")
	minus.custom_minimum_size = Vector2(52, 48)
	minus.pressed.connect(func(): Sfx.ui_click(); _lobby_bots -= 1; _refresh_lobby())
	_lobby_bots_row.add_child(minus)
	_lobby_bots_value = UiTheme.headline("", 30, UiTheme.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	_lobby_bots_value.custom_minimum_size = Vector2(42, 48)
	_lobby_bots_row.add_child(_lobby_bots_value)
	var plus := UiTheme.button("+")
	plus.custom_minimum_size = Vector2(52, 48)
	plus.pressed.connect(func(): Sfx.ui_click(); _lobby_bots += 1; _refresh_lobby())
	_lobby_bots_row.add_child(plus)
	var grow := Control.new()
	grow.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(grow)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	var back := UiTheme.button(Data.t("common.back"))
	back.name = "LobbyBack"
	back.custom_minimum_size = Vector2(170, 70)
	back.pressed.connect(func(): Sfx.ui_back(); Game.leave_online(); show_page("title"))
	row.add_child(back)
	_lobby_start = UiTheme.button(Data.t("menu.start"), UiTheme.CYAN.darkened(0.45))
	_lobby_start.name = "LobbyStart"
	_lobby_start.custom_minimum_size.y = 70
	_lobby_start.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lobby_start.add_theme_font_size_override("font_size", 34)
	_lobby_start.pressed.connect(func(): Sfx.ui_click(); lobby_start())
	row.add_child(_lobby_start)
	# The grid, on the right.
	var list_panel := UiTheme.panel(24)
	list_panel.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	list_panel.offset_left = -440
	list_panel.offset_right = -28
	list_panel.offset_top = 24
	list_panel.offset_bottom = -24
	list_panel.add_theme_stylebox_override("panel", UiTheme.flat(Color(0.025, 0.055, 0.09, 0.92), Color(1, 1, 1, 0.16), 24))
	c.add_child(list_panel)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 10)
	list_panel.add_child(lv)
	_lobby_count = _eyebrow("")
	lv.add_child(_lobby_count)
	_lobby_rows.clear()
	for i in NetSession.MAX_PLAYERS:
		var r := UiTheme.label("", 28, UiTheme.TEXT)
		r.name = "Slot%d" % i
		r.custom_minimum_size.y = 52
		r.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lv.add_child(r)
		_lobby_rows.append(r)
	return c


## Opens a game on this phone.
func lobby_host(port := NetSession.PORT) -> void:
	Game.leave_online()
	var session := NetSession.new()
	if session.host(Settings.display_name(), port, str(Game.race_opts.car), str(Game.race_opts.model)) != OK:
		_lobby_note = Data.t("online.cannot_host")
	else:
		Game.net = session
		_lobby_note = ""
	_refresh_lobby()


## Joins the game at the typed address.
func lobby_join(port := NetSession.PORT) -> void:
	var address := normalize_address(_lobby_address.text, local_address())
	_lobby_address.text = address
	if address.is_empty():
		_lobby_note = Data.t("online.need_address")
		_refresh_lobby()
		return
	Game.leave_online()
	var session := NetSession.new()
	if session.join(Settings.display_name(), address, port, str(Game.race_opts.car), str(Game.race_opts.model)) != OK:
		_lobby_note = Data.t("online.cannot_join")
	else:
		Game.net = session
		_lobby_note = Data.t("online.connecting", address)
	_refresh_lobby()


## Host only: everyone races with this phone's settings and the bots chosen.
func lobby_start() -> void:
	if Game.net == null or not Game.net.is_host or Game.net.names.size() < 2:
		return
	# The host's race-page city, if it is open to them.
	var city := race_city() if Progress.city_open(race_city()) else Progress.HOME_CITY
	Game.net.start({
		"seed": randi() % 1000000, "city": city, "laps": Game.city_laps(city),
		"diff": int(Game.race_opts.diff), "env": str(Game.race_opts.env), "reverse": bool(Game.race_opts.reverse),
		"bots": clampi(_lobby_bots, 0, NetSession.MAX_PLAYERS - Game.net.names.size()),
		"assist": Settings.assist, "brake_assist": Settings.assist, "handling": Data.handling_id(Settings.handling),
	})
	Game.net.poll()
	Game.start_online()


## A typed host address made usable: commas, spaces and dashes count as
## dots, and a lone last number ("20") is completed with this phone's own
## network ("192.168.1." + "20"), since everyone is on the same Wi-Fi.
static func normalize_address(text: String, own: String) -> String:
	var a := text.strip_edges()
	for sep in [",", " ", "-", ";", ":", "·", "/"]:
		a = a.replace(sep, ".")
	while a.contains(".."):
		a = a.replace("..", ".")
	a = a.trim_prefix(".").trim_suffix(".")
	if a.is_valid_int() and own.get_slice_count(".") == 4:
		a = "%s.%s.%s.%s" % [own.get_slice(".", 0), own.get_slice(".", 1), own.get_slice(".", 2), a]
	return a


## This phone's address on the local network, for the host to read out.
static func local_address() -> String:
	for a in IP.get_local_addresses():
		if a.begins_with("192.168.") or a.begins_with("10.") or (a.begins_with("172.") and int(a.get_slice(".", 1)) >= 16 and int(a.get_slice(".", 1)) <= 31):
			return a
	return ""


## Pumps the lobby while this page is up; joins the race when it starts.
func _poll_lobby() -> void:
	if Game.net == null or Game.net.started and Game.net.is_host:
		return
	var changed := false
	for e in Game.net.poll():
		changed = true
		match str(e.t):
			"joined":
				_lobby_note = ""
			"refused":
				_lobby_note = {"full": Data.t("online.refused.full"), "started": Data.t("online.refused.started"),
					"version": Data.t("online.refused.version")}.get(str(e.why), Data.t("online.closed"))
				Game.leave_online()
			"closed":
				_lobby_note = Data.t("online.closed")
				Game.leave_online()
			"start":
				Game.start_online()
				return
	if changed:
		_refresh_lobby()


func _refresh_lobby() -> void:
	if _lobby_status == null:
		return
	var s := Game.net
	var in_game := s != null
	_lobby_idle.visible = not in_game
	_lobby_room.visible = in_game
	var humans := s.names.size() if in_game else 0
	_lobby_bots = clampi(_lobby_bots, 0, NetSession.MAX_PLAYERS - maxi(humans, 1))
	_lobby_bots_value.text = str(_lobby_bots)
	_lobby_bots_row.visible = in_game and s.is_host
	_lobby_start.visible = in_game and s.is_host
	_lobby_start.disabled = not in_game or humans < 2
	if in_game and s.is_host:
		var ip := local_address()
		_lobby_ip.text = ip if not ip.is_empty() else Data.t("online.no_address")
		_lobby_ip.visible = true
	else:
		_lobby_ip.visible = false
	var status := _lobby_note
	if status.is_empty():
		if not in_game:
			status = Data.t("online.as", Settings.display_name())
		elif s.is_host:
			status = Data.t("online.hosting") if humans < 2 else Data.t("online.ready_to_start")
		else:
			status = Data.t("online.waiting") if s.slot >= 0 else Data.t("online.connecting", "")
	_lobby_status.text = status
	_lobby_count.text = Data.t("online.players", [humans, NetSession.MAX_PLAYERS])
	for i in _lobby_rows.size():
		var row: Label = _lobby_rows[i]
		if i < humans:
			row.text = "%d  %s%s" % [i + 1, str(s.names[i]), Data.t("online.you_mark") if i == s.slot else ""]
			row.add_theme_color_override("font_color", Color.html(Data.DRIVERS[i].col))
		elif i < humans + _lobby_bots and in_game:
			row.text = "%d  %s" % [i + 1, Data.t("online.bot")]
			row.add_theme_color_override("font_color", UiTheme.MUTED)
		else:
			row.text = "%d  —" % (i + 1)
			row.add_theme_color_override("font_color", Color(1, 1, 1, 0.25))


# ------------------------------------------------------------------ cup
func _page_cup() -> Control:
	var c := _page(0.55)
	var mc := _margin(c, 32)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	mc.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	v.add_child(head)
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", 0)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(titles)
	titles.add_child(_eyebrow(Data.t("cup.eyebrow", Data.CUPS.tirana.size())))
	titles.add_child(UiTheme.headline(Data.t("cup.tirana.name"), 56, UiTheme.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	_cup_stars = UiTheme.headline("", 34, UiTheme.AMBER, HORIZONTAL_ALIGNMENT_RIGHT)
	_cup_stars.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_cup_stars)
	var rules := UiTheme.label(Data.t("cup.rules"), 20, UiTheme.MUTED)
	rules.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(rules)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(grid)
	cup_cards.clear()
	var number := 0
	for event: Dictionary in Data.CUPS.tirana:
		number += 1
		grid.add_child(_cup_card(number, event))
	var back := UiTheme.button(Data.t("common.back"))
	back.custom_minimum_size = Vector2(200, 52)
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	back.pressed.connect(func(): Sfx.ui_back(); show_page("title"))
	v.add_child(back)
	return c


func _cup_card(number: int, event: Dictionary) -> Button:
	var card := UiTheme.button("")
	card.name = "Cup_" + str(event.id)
	card.set_meta("event", event.id)
	card.custom_minimum_size = Vector2(380, 156)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("normal", UiTheme.flat(Color(0.03, 0.06, 0.1, 0.85), Color(1, 1, 1, 0.18), 14))
	card.pressed.connect(func():
		Sfx.ui_click()
		Game.start_event(str(event.id)))
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14 if side in ["left", "right"] else 10)
	card.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(column)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(top)
	var name_label := UiTheme.label("%d · %s" % [number, Data.t("cup.event.%s.name" % event.id)], 26, UiTheme.TEXT)
	name_label.name = "EventName"
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	top.add_child(name_label)
	var stars := StarRow.new(0, 24.0)
	stars.name = "Stars"
	stars.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(stars)
	var where := Data.t("cup.laps", int(event.laps)) + " · " + Data.env_label(str(event.env)) + " · " + Data.t("diff.%d" % int(event.diff))
	if bool(event.reverse):
		where += " · " + Data.t("cup.reverse")
	var conditions := UiTheme.label(where, 19, UiTheme.MUTED)
	conditions.name = "Conditions"
	column.add_child(conditions)
	var goal := UiTheme.label(Data.t("cup.goal", Data.cup_goal_text(event)), 19, UiTheme.AMBER)
	goal.name = "Goal"
	goal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(goal)
	for label: Label in [name_label, conditions, goal]:
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cup_cards.append(card)
	return card


func _refresh_cup() -> void:
	var earned := 0
	var possible := 0
	for card in cup_cards:
		var stars := Progress.stars(str(card.get_meta("event")))
		(card.find_child("Stars", true, false) as StarRow).earned = stars
		earned += stars
		possible += Progress.MAX_STARS
	if _cup_stars != null:
		_cup_stars.text = "%d / %d" % [earned, possible]
	if _cup_button != null:
		(_cup_button.get_meta(&"sub") as Label).text = Data.t("menu.cup_stars", [earned, possible])


func mode_index() -> int:
	for i in MODES.size():
		if MODES[i].mode == str(Game.race_opts.mode) and (MODES[i].mode == "race" or int(MODES[i].minutes) == int(Game.race_opts.points_minutes)):
			return i
	return 0


func _refresh_city() -> void:
	var points := str(Game.race_opts.mode) == "points"
	_mode.text = Data.t("menu.mode.points", int(Game.race_opts.points_minutes)) if points else Data.t("menu.mode.race")
	# The square has no laps, direction or weather to choose.
	_direction.disabled = points
	_weather.disabled = points
	_direction.text = Data.t("menu.direction.reverse") if bool(Game.race_opts.reverse) else Data.t("menu.direction.normal")
	_weather.text = Data.t("menu.weather.rain") if str(Game.race_opts.env) == "rainy" else Data.t("menu.weather.sun")
	var city := race_city()
	var open := race_city_open()
	_city_title.text = Data.city_name(city)
	if page == "race" and backdrop_layer != null and backdrop_layer.visible:
		_set_backdrop(city)
	var cities := _selectable_cities()
	_city_prev.disabled = cities.size() < 2
	_city_next.disabled = cities.size() < 2
	_city_title.modulate = Color(1, 1, 1, 1.0 if open else 0.45)
	if points and open:
		_city_note.text = Data.t("menu.city.points", Data.square_name(city))
	elif open:
		_city_note.text = Data.t("city.%s.blurb" % city)
	else:
		_city_note.text = Data.t("menu.city.locked", [int(Data.city(city).stars), Progress.total_stars()])
	_play.disabled = not open
	var laps := Game.city_laps(city)
	_lap_value.text = str(laps)
	_lap_minus.disabled = laps <= 1 or points
	_lap_plus.disabled = laps >= 9 or points
	for i in _diff_btns.size():
		var b := _diff_btns[i]
		var selected: bool = i == int(Game.race_opts.diff)
		b.button_pressed = selected
		b.add_theme_stylebox_override("normal", UiTheme.flat(Color(UiTheme.CYAN, 0.25) if selected else Color(1, 1, 1, 0.06), UiTheme.CYAN if selected else Color(1, 1, 1, 0.2), 12))


func _change_laps(amount: int) -> void:
	Sfx.ui_click()
	Game.race_opts.laps = clampi(Game.city_laps(race_city()) + amount, 1, 9)
	_refresh_city()


## The city the race page has chosen; one this build lacks reads as home.
func race_city() -> String:
	var id := str(Game.race_opts.city)
	if str(Game.race_opts.mode) == "points":
		return Data.points_city(id)
	return id if Data.city_available(id) else Progress.HOME_CITY


func _selectable_cities() -> Array[String]:
	var cities := Data.available_cities()
	if str(Game.race_opts.mode) == "points":
		cities = cities.filter(func(id: String) -> bool: return id in Data.POINTS_CITIES)
	return cities


func race_city_open() -> bool:
	return Progress.city_open(race_city())


## Steps through every city this build carries, locked ones included, so the
## player sees what the cup stars will open next.
func step_city(direction: int) -> void:
	var cities := _selectable_cities()
	if cities.is_empty():
		return
	Sfx.ui_click()
	var i := cities.find(race_city())
	Game.race_opts.city = cities[posmod(i + direction, cities.size())]
	_refresh_city()


# ------------------------------------------------------------------ paint / driver
func _page_car() -> Control:
	var c := _page(0.25)
	var mc := _margin(c, 32)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	mc.add_child(v)
	v.add_child(_eyebrow(Data.t("garage.eyebrow", Data.GAME_NAME)))
	var head := HBoxContainer.new()
	v.add_child(head)
	var title := UiTheme.headline(Data.t("garage.title"), 50, UiTheme.TEXT, HORIZONTAL_ALIGNMENT_LEFT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_fans_label = UiTheme.headline("", 34, UiTheme.AMBER, HORIZONTAL_ALIGNMENT_RIGHT)
	_fans_label.name = "GarageFans"
	_fans_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_fans_label)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(body)
	var panel := UiTheme.panel(20)
	panel.custom_minimum_size.x = 560
	body.add_child(panel)
	body.add_child(_rotation_area())
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 10)
	panel.add_child(left)
	# One tab per thing to choose; the shop items sit among the owned ones.
	var tab_names := [Data.t("garage.tab.model"), Data.t("garage.tab.paint"), Data.t("garage.tab.rim"), Data.t("garage.tab.livery"), Data.t("garage.tab.driver")]
	_garage_tabs = _seg(tab_names, func(i: int): _show_garage_tab(GARAGE_TABS[i]))
	for b in _garage_tabs.get_children():
		(b as Button).custom_minimum_size = Vector2(100, 46)
		(b as Button).add_theme_font_size_override("font_size", 20)
	left.add_child(_garage_tabs)
	_garage_lists.clear()
	_shop_btns.clear()
	_garage_lists["model"] = _model_list()
	left.add_child(_garage_lists["model"])
	for kind in Data.SHOP_KINDS:
		var grid := GridContainer.new()
		grid.name = "Shop_" + kind
		grid.columns = 3 if kind != "livery" else 2
		grid.add_theme_constant_override("h_separation", 10)
		grid.add_theme_constant_override("v_separation", 10)
		left.add_child(grid)
		_garage_lists[kind] = grid
		for item: Dictionary in Data.shop_items(kind):
			var b := _shop_button(kind, item)
			grid.add_child(b)
			_shop_btns[kind + ":" + str(item.id)] = b
	var drivers := VBoxContainer.new()
	drivers.add_theme_constant_override("separation", 10)
	left.add_child(drivers)
	_garage_lists["driver"] = drivers
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 10)
	drivers.add_child(name_row)
	name_row.add_child(UiTheme.label(Data.t("garage.driver_name"), 22, UiTheme.TEXT))
	_drv_name = LineEdit.new()
	_drv_name.name = "PlayerName"
	_drv_name.max_length = Settings.NAME_MAX
	_drv_name.placeholder_text = Data.t("player.default_name")
	_drv_name.custom_minimum_size = Vector2(260, 50)
	_drv_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_drv_name.select_all_on_focus = true
	_drv_name.add_theme_font_size_override("font_size", 24)
	_drv_name.text_changed.connect(func(text: String) -> void: rename_player(text, false))
	_drv_name.text_submitted.connect(func(text: String) -> void: rename_player(text, true))
	_drv_name.focus_exited.connect(func() -> void: rename_player(_drv_name.text, true))
	name_row.add_child(_drv_name)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(spacer)
	_car_desc = UiTheme.label("", 23, UiTheme.TEXT)
	_car_desc.name = "ItemName"
	_car_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(_car_desc)
	_buy_btn = UiTheme.button("", UiTheme.AMBER.darkened(0.45))
	_buy_btn.name = "BuyButton"
	_buy_btn.custom_minimum_size.y = 56
	_buy_btn.pressed.connect(_buy_preview)
	left.add_child(_buy_btn)
	v.add_child(_bottombar(func(): show_page("title"), Data.t("menu.start"), func():
		if not race_city_open():
			Game.race_opts.city = Progress.HOME_CITY
		Game.race_opts.event = ""
		Game.start_race()))
	_show_garage_tab("model")
	return c


## Every car, all open from the start, and how the shown one drives.
func _model_list() -> VBoxContainer:
	var box := VBoxContainer.new()
	box.name = "Models"
	box.add_theme_constant_override("separation", 10)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	box.add_child(grid)
	_model_btns.clear()
	for m: Dictionary in Data.MODELS:
		var id := str(m.id)
		var b := UiTheme.button(Data.model_name(id))
		b.name = "model_" + id
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(250, 58)
		b.add_theme_font_size_override("font_size", 21)
		b.pressed.connect(func(): Sfx.ui_click(); _pick_model(id))
		grid.add_child(b)
		_model_btns[id] = b
	_model_desc = UiTheme.label("", 20, UiTheme.MUTED)
	_model_desc.name = "ModelDesc"
	_model_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_model_desc.custom_minimum_size.x = 500
	box.add_child(_model_desc)
	var stats := GridContainer.new()
	stats.name = "ModelStats"
	stats.columns = 3
	stats.add_theme_constant_override("h_separation", 12)
	stats.add_theme_constant_override("v_separation", 6)
	box.add_child(stats)
	_stat_bars.clear()
	for stat: String in Data.MODEL_STATS:
		var label := UiTheme.label(Data.t("garage.stat.%s" % stat), 19, UiTheme.TEXT)
		label.custom_minimum_size.x = 140
		stats.add_child(label)
		var bar := ProgressBar.new()
		bar.name = "Stat_" + stat
		bar.min_value = 0.0
		bar.max_value = 1.0
		bar.step = 0.0
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(240, 16)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.add_theme_stylebox_override("background", UiTheme.flat(Color(1, 1, 1, 0.08), Color(1, 1, 1, 0.12), 6, 1))
		bar.add_theme_stylebox_override("fill", UiTheme.flat(UiTheme.CYAN, UiTheme.CYAN, 6, 0))
		stats.add_child(bar)
		_stat_bars[stat] = bar
		var value := UiTheme.label("", 17, UiTheme.MUTED)
		value.custom_minimum_size.x = 96
		if stat == "vmax":
			_top_speed = value
		stats.add_child(value)
	return box


## Every car is open: picking one takes it at once and keeps it.
func _pick_model(id: String) -> void:
	_preview = {}
	_choose("model", id)
	_set_garage_car(garage_choice("paint"))
	_refresh_car()


func _shop_button(kind: String, item: Dictionary) -> Button:
	var b := UiTheme.button("")
	b.name = "%s_%s" % [kind, item.id]
	b.toggle_mode = true
	b.custom_minimum_size = Vector2(164, 64) if kind != "livery" else Vector2(250, 64)
	b.add_theme_font_size_override("font_size", 20)
	b.tooltip_text = Data.shop_name(kind, str(item.id))
	if kind == "paint" or kind == "rim":
		# A swatch of the colour on the left of the button.
		b.icon = _swatch(Color.html(str(item.color)))
	if kind == "livery" and int(item.tile) >= 0:
		var swatch := AtlasTexture.new()
		swatch.atlas = load("res://assets/cars/livery_atlas.png")
		var side := swatch.atlas.get_height() / 2
		swatch.region = Rect2(int(item.tile) * side, side, side, side)
		b.icon = swatch
		b.add_theme_constant_override("icon_max_width", 46)
	var id := str(item.id)
	b.pressed.connect(func(): Sfx.ui_click(); _pick_item(kind, id))
	return b


func _swatch(col: Color) -> ImageTexture:
	var image := Image.create(28, 28, false, Image.FORMAT_RGBA8)
	for x in 28:
		for y in 28:
			var inside := Vector2(x - 13.5, y - 13.5).length() <= 12.5
			image.set_pixel(x, y, col if inside else Color(0, 0, 0, 0))
	return ImageTexture.create_from_image(image)


func _show_garage_tab(tab: String) -> void:
	_garage_tab = tab
	for key in _garage_lists:
		(_garage_lists[key] as Control).visible = key == tab
	_seg_set(_garage_tabs, GARAGE_TABS.find(tab))
	_refresh_car()


## The item a garage car shows for `kind`: a previewed one, or the choice.
func garage_choice(kind: String) -> String:
	if _preview.get("kind", "") == kind:
		return str(_preview.id)
	match kind:
		"model":
			return str(Game.race_opts.model)
		"paint":
			return str(Game.race_opts.car)
		"rim":
			return str(Game.cosmetics().rim)
		"livery":
			return str(Game.cosmetics().livery)
	return ""


## Owned: wear it. Not owned: show it on the car with its price.
func _pick_item(kind: String, id: String) -> void:
	if Progress.owns(kind, id):
		_preview = {}
		_choose(kind, id)
	else:
		_preview = {"kind": kind, "id": id}
	_set_garage_car(garage_choice("paint"))
	_refresh_car()


func _choose(kind: String, id: String) -> void:
	match kind:
		"model":
			Game.race_opts.model = Data.model_id(id)
			Settings.model_id = Game.race_opts.model
			Settings.save()
		"paint":
			Game.race_opts.car = id
		"rim":
			Settings.rim_id = id
			Settings.save()
		"livery":
			Settings.livery_id = id
			Settings.save()


func _buy_preview() -> void:
	if _preview.is_empty():
		return
	var kind := str(_preview.kind)
	var id := str(_preview.id)
	if not Progress.buy(kind, id):
		Sfx.play("denied", "UI", -6.0)
		return
	Sfx.play("pickup", "UI", -4.0)
	_preview = {}
	_choose(kind, id)
	_set_garage_car(garage_choice("paint"))
	_refresh_car()


## The player's typed name; `commit` (enter, leaving the field) saves it and
## shows the cleaned name, or the default when left empty.
func rename_player(text: String, commit: bool) -> void:
	Settings.set_player_name(text)
	if commit:
		Settings.save()
		if _drv_name != null:
			_drv_name.text = Settings.player_name


func _refresh_car() -> void:
	if _drv_name == null:
		return
	if not _drv_name.has_focus():
		_drv_name.text = Settings.player_name
	for key in _shop_btns:
		var b: Button = _shop_btns[key]
		var kind: String = key.get_slice(":", 0)
		var id: String = key.get_slice(":", 1)
		var owned := Progress.owns(kind, id)
		var shown := garage_choice(kind) == id
		var worn := owned and shown
		b.button_pressed = shown
		var label := Data.shop_name(kind, id) if kind != "paint" else ""
		if not owned:
			label = (label + " · " if not label.is_empty() else "") + Data.t("garage.price", Data.shop_price(kind, id))
		b.text = label
		var border := UiTheme.CYAN if worn else (UiTheme.AMBER if shown else Color(1, 1, 1, 0.2 if owned else 0.1))
		b.add_theme_stylebox_override("normal", UiTheme.flat(Color(UiTheme.CYAN, 0.2) if worn else Color(1, 1, 1, 0.06 if owned else 0.02), border, 12, 2 if shown else 1))
		b.add_theme_color_override("font_color", UiTheme.TEXT if owned else UiTheme.AMBER)
	_fans_label.text = Data.t("garage.fans", Progress.fans)
	# The cars: the chosen one lit, and how it drives.
	var shown_model := Data.model_id(str(Game.race_opts.model))
	for id: String in _model_btns:
		var b: Button = _model_btns[id]
		var chosen := id == shown_model
		b.button_pressed = chosen
		b.add_theme_stylebox_override("normal", UiTheme.flat(Color(UiTheme.CYAN, 0.2) if chosen else Color(1, 1, 1, 0.06), UiTheme.CYAN if chosen else Color(1, 1, 1, 0.2), 12, 2 if chosen else 1))
	_model_desc.text = Data.t("model.%s.desc" % shown_model)
	for stat: String in _stat_bars:
		(_stat_bars[stat] as ProgressBar).value = Data.model_stat(shown_model, stat)
	_top_speed.text = Data.t("garage.top_speed", roundi(float(Data.model(shown_model).vmax) * 3.6))
	# What is shown, and whether it can be bought.
	if _preview.is_empty():
		_buy_btn.visible = false
		var kind := _garage_tab if not _garage_tab in ["driver", "model"] else "paint"
		_car_desc.text = "%s · %s" % [Data.model_name(shown_model), Data.shop_name(kind, garage_choice(kind))]
	else:
		var kind := str(_preview.kind)
		var id := str(_preview.id)
		var price := Data.shop_price(kind, id)
		_car_desc.text = Data.t("garage.preview", Data.shop_name(kind, id))
		_buy_btn.visible = true
		_buy_btn.disabled = price > Progress.fans
		_buy_btn.text = Data.t("garage.buy", price) if price <= Progress.fans else Data.t("garage.need", price - Progress.fans)


# ------------------------------------------------------------------ settings
func _page_settings() -> Control:
	var c := _page(0.75)
	var mc := _margin(c)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	mc.add_child(v)
	v.add_child(UiTheme.headline(Data.t("settings.title"), 44, UiTheme.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	sc.add_child(list)
	list.add_child(preload("res://scripts/ui/control_settings.gd").new())
	list.add_child(UiTheme.spacer(12))
	var no_yes := [Data.t("common.no"), Data.t("common.yes")]
	_set_row(list, "assist", Data.t("settings.assist"), no_yes, func(i): Settings.assist = (i == 1))
	_set_row(list, "handling", Data.t("settings.handling"), [Data.t("settings.handling.arcade"), Data.t("settings.handling.pro")], func(i):
		Settings.handling = Data.HANDLING.keys()[i])
	_set_row(list, "weather", Data.t("settings.weather"), no_yes, func(i): Settings.dynamic_weather = (i == 1))
	_set_row(list, "haptics", Data.t("settings.haptics"), no_yes, func(i): Settings.haptics = (i == 1))
	_set_row(list, "announcer", Data.t("settings.announcer"), no_yes, func(i): Settings.announcer = (i == 1))
	_set_row(list, "quality", Data.t("settings.quality"), [Data.t("quality.auto"), Data.t("quality.low"), Data.t("quality.medium"), Data.t("quality.high")], func(i):
		Settings.quality = ["auto", "low", "medium", "high"][i]
		Quality.configure_from_settings()
		Quality.apply_viewport(get_viewport()))
	_set_row(list, "frame_target", Data.t("settings.frame_target"), [Data.t("settings.fps_60"), Data.t("settings.fps_30")], func(i):
		Settings.frame_target = 60 if i == 0 else 30
		Quality.configure_from_settings()
		Quality.apply_viewport(get_viewport()))
	_set_row(list, "adaptive_quality", Data.t("settings.adaptive"), no_yes, func(i):
		Settings.adaptive_quality = i == 1
		Quality.configure_from_settings()
		Quality.apply_viewport(get_viewport()))
	_set_row(list, "fps", Data.t("settings.show_fps"), no_yes, func(i): Settings.show_fps = (i == 1))
	# Frame times only exist in development builds.
	(_set_rows.fps as Control).get_parent().visible = OS.is_debug_build()
	_set_slider(list, "master", Data.t("settings.volume.master"), func(x): Settings.vol_master = x)
	_set_slider(list, "engine", Data.t("settings.volume.engine"), func(x): Settings.vol_engine = x)
	_set_slider(list, "tyres", Data.t("settings.volume.tyres"), func(x): Settings.vol_tyres = x)
	_set_slider(list, "impacts", Data.t("settings.volume.impacts"), func(x): Settings.vol_impacts = x)
	_set_slider(list, "pickups", Data.t("settings.volume.pickups"), func(x): Settings.vol_pickups = x)
	_set_slider(list, "voice", Data.t("settings.volume.voice"), func(x): Settings.vol_voice = x)
	var done := UiTheme.button(Data.t("settings.done"), UiTheme.PINK.darkened(0.25), 200)
	done.pressed.connect(func():
		Sfx.ui_click()
		Settings.save()
		Sfx.apply_volumes()
		show_page(back_to))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	var credits := UiTheme.button(Data.t("credits.button"), Color(0, 0, 0, 0), 180)
	credits.pressed.connect(func(): Sfx.ui_click(); Settings.save(); Sfx.apply_volumes(); back_to = "settings"; show_page("credits"))
	h.add_child(credits)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(sp)
	h.add_child(done)
	v.add_child(h)
	return c


func _set_row(list: VBoxContainer, key: String, title: String, options: Array, on_pick: Callable) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	var l := UiTheme.label(title, 25)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(l)
	var seg := _seg(options, func(i: int):
		on_pick.call(i)
		_refresh_settings())
	h.add_child(seg)
	list.add_child(h)
	_set_rows[key] = seg


func _set_slider(list: VBoxContainer, key: String, title: String, on_change: Callable) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	var l := UiTheme.label(title, 25)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(l)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.custom_minimum_size = Vector2(320, 36)
	s.focus_mode = Control.FOCUS_NONE
	s.value_changed.connect(func(x: float): on_change.call(x); Sfx.apply_volumes())
	s.drag_ended.connect(func(_c): Sfx.ui_click())
	h.add_child(s)
	list.add_child(h)
	_set_rows[key] = s


func _refresh_settings() -> void:
	_seg_set(_set_rows.weather, 1 if Settings.dynamic_weather else 0)
	_seg_set(_set_rows.assist, 1 if Settings.assist else 0)
	_seg_set(_set_rows.handling, maxi(0, Data.HANDLING.keys().find(Settings.handling)))
	_seg_set(_set_rows.haptics, 1 if Settings.haptics else 0)
	_seg_set(_set_rows.announcer, 1 if Settings.announcer else 0)
	_seg_set(_set_rows.quality, maxi(0, ["auto", "low", "medium", "high"].find(Settings.quality)))
	_seg_set(_set_rows.fps, 1 if Settings.show_fps else 0)
	_seg_set(_set_rows.frame_target, 1 if Settings.frame_target == 30 else 0)
	_seg_set(_set_rows.adaptive_quality, 1 if Settings.adaptive_quality else 0)
	(_set_rows.master as HSlider).set_value_no_signal(Settings.vol_master)
	(_set_rows.engine as HSlider).set_value_no_signal(Settings.vol_engine)
	(_set_rows.tyres as HSlider).set_value_no_signal(Settings.vol_tyres)
	(_set_rows.impacts as HSlider).set_value_no_signal(Settings.vol_impacts)
	(_set_rows.pickups as HSlider).set_value_no_signal(Settings.vol_pickups)
	(_set_rows.voice as HSlider).set_value_no_signal(Settings.vol_voice)
	var qb: Button = _set_rows.quality.get_child(0)
	qb.text = Data.t("quality.auto_detected", Data.t("quality.%s" % Quality.detected).to_lower())


# ------------------------------------------------------------------ help
func _page_help() -> Control:
	var c := _page(0.8)
	var mc := _margin(c, 60)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	mc.add_child(v)
	v.add_child(UiTheme.headline(Data.t("help.title"), 44, UiTheme.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	var inner := VBoxContainer.new()
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.add_theme_constant_override("separation", 10)
	sc.add_child(inner)
	var rt := RichTextLabel.new()
	rt.bbcode_enabled = true
	rt.fit_content = true
	rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rt.add_theme_font_override("normal_font", UiTheme.body())
	rt.add_theme_font_override("bold_font", UiTheme.body_bold())
	rt.add_theme_font_size_override("normal_font_size", 25)
	rt.add_theme_font_size_override("bold_font_size", 25)
	var cy := "#" + UiTheme.CYAN.to_html(false)
	rt.text = "\n\n".join(PackedStringArray([Data.t("help.goal"), Data.t("help.steering", cy), Data.t("help.setup"),
		Data.t("help.powers", [cy, cy]), Data.t("help.inventory"), Data.t("help.warnings"),
		Data.t("help.drift"), Data.t("help.keyboard")]))
	inner.add_child(rt)
	inner.add_child(_eyebrow(Data.t("help.powers_title")))
	var grid := GridContainer.new()
	grid.columns = 1
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 6)
	inner.add_child(grid)
	for k in Data.PW_KEYS:
		var pw: Dictionary = Data.PW[k]
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 10)
		var dot := ColorRect.new()
		dot.color = Color.html(pw.col)
		dot.custom_minimum_size = Vector2(14, 14)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(dot)
		var l := UiTheme.label("%s — %s" % [Data.pw_name(k), Data.pw_desc(k)], 24, UiTheme.TEXT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 900
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(l)
		grid.add_child(h)
	var done := UiTheme.button(Data.t("help.done"), UiTheme.PINK.darkened(0.25), 200)
	done.pressed.connect(func(): Sfx.ui_click(); show_page(back_to))
	var hb := HBoxContainer.new()
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(sp)
	hb.add_child(done)
	v.add_child(hb)
	return c


# ------------------------------------------------------------------ credits
func _page_credits() -> Control:
	var c := _page(0.8)
	var mc := _margin(c, 60)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	mc.add_child(v)
	v.add_child(UiTheme.headline(Data.t("credits.title"), 44, UiTheme.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	var rt := RichTextLabel.new()
	rt.bbcode_enabled = true
	rt.fit_content = true
	rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rt.add_theme_font_override("normal_font", UiTheme.body())
	rt.add_theme_font_override("bold_font", UiTheme.body_bold())
	rt.add_theme_font_size_override("normal_font_size", 23)
	rt.add_theme_font_size_override("bold_font_size", 23)
	rt.text = FileAccess.get_file_as_string("res://assets/CREDITS.txt") if FileAccess.file_exists("res://assets/CREDITS.txt") else "—"
	rt.text += "\n\n" + Data.t("credits.engine_license") + "\n" + Engine.get_license_text()
	for license_path in ["res://assets/fonts/OFL-BigShouldersDisplay.txt", "res://assets/fonts/OFL-ChakraPetch.txt"]:
		rt.text += "\n\n" + FileAccess.get_file_as_string(license_path)
	sc.add_child(rt)
	var done := UiTheme.button(Data.t("common.back"), Color(0, 0, 0, 0), 200)
	done.pressed.connect(func(): Sfx.ui_back(); show_page(back_to))
	var hb := HBoxContainer.new()
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(sp)
	hb.add_child(done)
	v.add_child(hb)
	return c


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if page == "title":
			return
		Sfx.ui_back()
		match page:
			"city": show_page("title")
			"car": show_page("title")
			"cup": show_page("title")
			_: show_page(back_to)
		get_viewport().set_input_as_handled()
