class_name CarVisual
extends Node3D
## Renders one CarState: GLB model (body + 4 wheel nodes), paint/glass/light
## materials, wheel spin/steer, hop/spin/wreck motion, brake lights, shield.
## Sim frame: d>0 and yaw>0 are towards the track normal N = (-tz, tx) = RIGHT,
## so Godot yaw (counter-clockwise positive) = atan2(-tx, -tz) - yaw.

static var shared: Dictionary = {}
static var _sport_checked := false
static var _sport_scene: PackedScene
static var _flame_mesh: ArrayMesh
static var _flake_normal: NoiseTexture2D
const CONTACT_SHADER := preload("res://shaders/car_contact.gdshader")
const SPORT_SHADER := preload("res://shaders/sport_car.gdshader")
const LIVERY_SHADER := preload("res://shaders/livery_overlay.gdshader")
const RIM_SHADER := preload("res://shaders/car_rim.gdshader")
const TYRE_SHADER := preload("res://shaders/car_tyre.gdshader")
const CALIPER_SHADER := preload("res://shaders/car_caliper.gdshader")
const TRIM_SHADER := preload("res://shaders/car_trim.gdshader")
const LAMP_SHADER := preload("res://shaders/car_lamp.gdshader")
const HALO_SHADER := preload("res://shaders/car_halo.gdshader")
const CombatRules = preload("res://scripts/sim/combat_rules.gd")
## Paint: a metallic base coat under a full, nearly sharp clear coat, so
## reflections read crisp without the body turning into a mirror.
const PAINT_METALLIC := 0.55
const PAINT_ROUGHNESS := 0.38
const PAINT_CLEARCOAT := 1.0
const PAINT_CLEARCOAT_ROUGHNESS := 0.06
## Lamp energies (car_lamp.gdshader): running lights by day and night, the
## dipped beam's projector glow at night, and the brake light.
const DRL_DAY := 2.2
const DRL_NIGHT := 1.2
const BEAM_NIGHT := 3.4
const TAIL_DAY := 0.6
const TAIL_NIGHT := 1.0
const BRAKE := 3.6
## Spot energy of the headlight beams. (A dipped-beam projector texture was
## tried: the Mobile renderer draws no light at all through one.)
const HEADLIGHT_ENERGY := 7.0
static var _wheel_cache: Dictionary = {}
static var _lamp_bounds: Dictionary = {}
static var _tyre_materials: Array[ShaderMaterial] = []

var profile: Dictionary
var rig_root: Node3D
var _wheel_rest := {}
## Optional rig calipers (VehicleRig.CALIPERS): lowercase wheel key -> node,
## and their rest bases. They steer with their wheel but never spin.
var rig_calipers := {}
var _caliper_rest := {}
var _front_lamps: Array[ShaderMaterial] = []
var _rear_lamps: Array[ShaderMaterial] = []
var def: Dictionary
var is_player := false
var color := Color.WHITE
var model: Node3D
var body: MeshInstance3D
var wheels: Dictionary = {}  # lowercase simulation key -> Node3D axle pivot
var mat_paint: StandardMaterial3D
var sport_paint: ShaderMaterial
var mat_rear: StandardMaterial3D
var mat_front: StandardMaterial3D
## Public model lamps (car_lamp.gdshader); null on the atlas model.
var lamp_front: ShaderMaterial
var lamp_rear: ShaderMaterial
## The four brake calipers, one non-spinning mesh (null without them).
var calipers: MeshInstance3D
var caliper_material: ShaderMaterial
## Additive glow at the lamps: [left head, right head, left tail, right tail].
var halos: Array[MeshInstance3D] = []
var braking_now := false
var shield: MeshInstance3D
var head_l: SpotLight3D
var head_r: SpotLight3D
var spin := 0.0
var steer_vis := 0.0
var night := 0.0
var nitro_jets: Array[MeshInstance3D] = []
var blink := 0.0
var wreck_roll := 0.0
## Extra body yaw (radians) while drifting; see DRIFT_ANGLE.
var drift_angle := 0.0
const DRIFT_ANGLE := 0.28
## Seconds since this car was wrecked (drawn only) and the way it rolls.
var wreck_clock := 0.0
var _wreck_dir := 0.0
## Points mode's ram charge: a glowing plough at the nose (enable_ram()).
var ram_fx: Node3D
var base_pos := Vector3.ZERO
var contact_shadow: MeshInstance3D
var visual_wheel_radius := 0.36
var visual_wheelbase := 2.7
var finish_driver: Node3D
var finish_glass: StandardMaterial3D
var damage_amount := 0.0
var rim: Dictionary             # entry from Data.RIMS
var livery: Dictionary          # entry from Data.LIVERIES
var livery_material: ShaderMaterial   # set when the car wears a livery
var _last_damage := -1.0
var _healthy_paint := Color.WHITE
var _healthy_roughness := 0.48
var _nitro_flares: Array[MeshInstance3D] = []
var _bot_beams := false


## `cosmetics`: {"rim": id in Data.RIMS, "livery": id in Data.LIVERIES}.
## Missing keys mean the free ones.
func setup(p_def: Dictionary, p_color: Color, p_is_player: bool, cosmetics := {}) -> void:
	def = p_def
	color = p_color
	is_player = p_is_player
	rim = Data.shop_item("rim", str(cosmetics.get("rim", "")))
	if rim.is_empty():
		rim = Data.RIMS[0]
	livery = Data.shop_item("livery", str(cosmetics.get("livery", "")))
	if livery.is_empty():
		livery = Data.LIVERIES[0]
	profile = def.get("visual", VehicleRig.GT)
	if not def.has("visual") and def.has("model"):
		profile = VehicleRig.GT.duplicate()
		profile.model_path = def.model
		profile.allow_private = def.model == VehicleRig.GT.model_path
	model = _instantiate_visual()
	add_child(model)
	rig_root = VehicleRig.root(model)
	model.scale *= float(profile.get("visual_scale", 1.0))
	body = rig_root.get_node_or_null("body" if _legacy() else "Body") as MeshInstance3D
	var caliper_parts := []
	for key: String in VehicleRig.WHEELS:
		var id := key.to_lower()
		var pivot := rig_root.get_node_or_null(id if _legacy() else key) as Node3D
		if pivot == null:
			continue
		wheels[id] = pivot
		if profile.get("wheel_offsets", {}).has(key):
			pivot.position = profile.wheel_offsets[key]
		_wheel_rest[id] = pivot.basis
		var caliper := rig_root.get_node_or_null(str(VehicleRig.CALIPERS[key])) as Node3D if not _legacy() else null
		if caliper != null:
			caliper.position = pivot.position
			rig_calipers[id] = caliper
			_caliper_rest[id] = caliper.basis
		if _legacy() and pivot is MeshInstance3D:
			var part := _strip_caliper(pivot)
			if not part.is_empty():
				caliper_parts.append(part)
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var wheel := false
		for pivot: Node3D in wheels.values():
			if pivot == mi or pivot.is_ancestor_of(mi):
				wheel = true
				break
		mi.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
		_override_materials(mi, wheel)
	if _legacy() and wheels.has("wheel_rl"):
		var rear: MeshInstance3D = wheels.wheel_rl
		visual_wheel_radius = maxf(.05, rear.mesh.get_aabb().size.y * .5)
		if wheels.has("wheel_fl"):
			visual_wheelbase = absf(wheels.wheel_fl.position.z - rear.position.z)
	else:
		var scale_factor := float(profile.get("visual_scale", 1.0))
		visual_wheel_radius = profile.wheel_radius * scale_factor
		visual_wheelbase = profile.wheelbase * scale_factor
	_pose_wheels()
	_apply_livery()
	if caliper_parts.size() == 4:
		_make_calipers(caliper_parts)
	_make_contact_shadow()
	_make_nitro()
	_make_shield()
	_make_damage_smoke()
	# Every car has someone at the wheel now that the glass shows the cabin.
	_make_finish_driver()
	_make_headlights()
	_make_halos()
	_apply_car_shadows()
	if not Quality.preset_changed.is_connected(_apply_car_shadows):
		Quality.preset_changed.connect(_apply_car_shadows)
	Quality.budget_changed.connect(_apply_render_budget)
	if mat_paint != null:
		_healthy_paint = mat_paint.albedo_color
		_healthy_roughness = mat_paint.roughness
	_apply_render_budget()


func _apply_render_budget() -> void:
	_apply_car_shadows()
	if sport_paint != null:
		sport_paint.set_shader_parameter("paint_flakes", bool(Quality.p.paint_flakes))
	if mat_paint != null:
		mat_paint.normal_enabled = bool(Quality.p.paint_flakes)
	# A race grants nearby bots a share after every budget/pose update.
	_bot_beams = false
	_apply_headlights()
	for flare in _nitro_flares:
		flare.visible = bool(Quality.p.fx_extras)


func _apply_damage(c: CarState) -> void:
	damage_amount = clampf(1.0 - c.health / maxf(1.0, c.max_hp), 0.0, 1.0)
	if is_equal_approx(damage_amount, _last_damage):
		return
	_last_damage = damage_amount
	if sport_paint != null:
		sport_paint.set_shader_parameter("body_damage", damage_amount)
	if mat_paint != null:
		mat_paint.albedo_color = _healthy_paint.darkened(damage_amount * 0.22)
		mat_paint.roughness = lerpf(_healthy_roughness, 0.82, damage_amount)
		mat_paint.clearcoat = lerpf(PAINT_CLEARCOAT, 0.1, damage_amount)
		mat_paint.clearcoat_roughness = lerpf(PAINT_CLEARCOAT_ROUGHNESS, 0.65, damage_amount)


func _apply_car_shadows(_preset: String = "") -> void:
	# High: every car. Medium: only the player's (one 41k-triangle shadow
	# draw instead of six); the rest keep their contact shadow.
	var casts := bool(Quality.p.car_shadows) or (is_player and bool(Quality.p.get("player_shadow", false)))
	var shadow_mode := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if casts else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for root in [model, finish_driver]:
		if root == null:
			continue
		for child in root.find_children("*", "GeometryInstance3D", true, false):
			if child is GeometryInstance3D and not child in halos and not child in nitro_jets and not child in _nitro_flares:
				child.cast_shadow = shadow_mode


func _legacy() -> bool:
	return bool(profile.get("legacy", false))


func _instantiate_visual() -> Node3D:
	var base := str(profile.model_path)
	# Optional lower-cost GLBs are chosen at spawn. Godot's imported mesh
	# LODs continue to adapt to camera distance within the selected model.
	var selected := str(profile.get("lod_models", {}).get(Quality.preset, base))
	for path in [selected, base] if selected != base else [base]:
		if ResourceLoader.exists(path):
			var scene := _load_car_scene(path, profile.get("allow_private", false))
			if scene:
				var instance := scene.instantiate() as Node3D
				if instance:
					var problems := VehicleRig.validate(VehicleRig.root(instance), profile)
					if instance is CollisionObject3D or not instance.find_children("*", "CollisionObject3D", true, false).is_empty():
						problems.append("visual contains gameplay physics objects")
					if problems.is_empty():
						return instance
					push_warning("%s: %s" % [path, "; ".join(problems)])
					instance.free()
		else:
			push_warning("Missing vehicle model " + path)
	profile = VehicleRig.GT
	return (load(profile.model_path) as PackedScene).instantiate()


static func _load_car_scene(fallback: String, allow_private := true) -> PackedScene:
	# Licensed car resources can be staged privately at build time. Load once
	# for all six vehicles; public builds retain the existing open asset.
	if allow_private and not _sport_checked:
		_sport_checked = true
		var path := "res://assets/private_car/vortex_sport.bin"
		var key_path := "res://assets/private_car/car_key.gd"
		if FileAccess.file_exists(path) and ResourceLoader.exists(key_path):
			var key_script = load(key_path)
			var file := FileAccess.open_encrypted(path, FileAccess.READ, key_script.key())
			if file != null:
				var document := GLTFDocument.new()
				var state := GLTFState.new()
				if document.append_from_buffer(file.get_buffer(file.get_length()), "", state) == OK:
					var node := document.generate_scene(state)
					if node != null:
						var packed := PackedScene.new()
						if packed.pack(node) == OK:
							_sport_scene = packed
						node.free()
	if allow_private and _sport_scene != null:
		return _sport_scene
	return load(fallback) as PackedScene


func _make_contact_shadow() -> void:
	# A small unlit road-contact shadow remains visible even on low quality,
	# where real-time car shadows are disabled. One quad per car, no light.
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.3, 4.8)
	contact_shadow = MeshInstance3D.new()
	contact_shadow.mesh = plane
	# Dark patches exactly under this model's tyres (shared per model).
	var tyres := PackedVector2Array()
	for nm in ["wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"]:
		if wheels.has(nm):
			var at := to_local((wheels[nm] as Node3D).global_position)
			tyres.append(Vector2(at.x, at.z))
	if tyres.size() != 4:
		var sz: Vector3 = def.size
		tyres = PackedVector2Array([Vector2(-sz.x * 0.42, -sz.z * 0.27), Vector2(sz.x * 0.42, -sz.z * 0.27),
			Vector2(-sz.x * 0.42, sz.z * 0.33), Vector2(sz.x * 0.42, sz.z * 0.33)])
	contact_shadow.material_override = _shared("contact_shadow_" + str(profile.model_path) + str(tyres), func():
		var material := ShaderMaterial.new()
		material.shader = CONTACT_SHADER
		material.set_shader_parameter("plane_size", plane.size)
		material.set_shader_parameter("tyres", tyres)
		return material)
	contact_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	contact_shadow.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(contact_shadow)


func _override_materials(mi: MeshInstance3D, wheel := false) -> void:
	var mesh := mi.mesh
	if mesh == null:
		return
	for i in mesh.get_surface_count():
		var m := mesh.surface_get_material(i)
		var nm := m.resource_name if m else ""
		var ov: Material = null
		match profile.get("material_slots", {}).get(nm, nm):
			"paint": ov = _paint(m)
			"sport_body":
				if m is BaseMaterial3D and m.albedo_texture != null:
					sport_paint = ShaderMaterial.new()
					sport_paint.shader = SPORT_SHADER
					sport_paint.set_shader_parameter("atlas", m.albedo_texture)
					sport_paint.set_shader_parameter("paint_color", color)
					ov = sport_paint
			"glass":
				if is_player:
					if finish_glass == null:
						finish_glass = _mk_glass()
						# Prepare the transparent shader while racing, rather than
						# switching shader variants at the finish line.
						finish_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					ov = finish_glass
				else:
					ov = _shared("glass", _mk_glass)
			"light_front": ov = _lamp(false, mesh, i)
			"light_rear": ov = _lamp(true, mesh, i)
			"trim": ov = _shared("trim", func():
				var shader_mat := ShaderMaterial.new()
				shader_mat.shader = TRIM_SHADER
				return shader_mat)
			"chrome": ov = _shared("chrome", func(): return _mk_simple(Color(0.9, 0.9, 0.92), 1.0, 0.12))
			# Seen through the glass now: charcoal rather than a black hole.
			"interior": ov = _shared("interior", func(): return _mk_simple(Color(0.085, 0.085, 0.095), 0.0, 0.82))
			"tyre": ov = _shared("tyre", func():
				var shader_mat := ShaderMaterial.new()
				shader_mat.shader = TYRE_SHADER
				_tyre_materials.append(shader_mat)
				return shader_mat)
			"rim":
				if wheel:
					ov = _shared("wheel_rim_" + str(rim.id), func():
						var shader_mat := ShaderMaterial.new()
						shader_mat.shader = RIM_SHADER
						shader_mat.set_shader_parameter("rim_color", Color.html(str(rim.color)))
						shader_mat.set_shader_parameter("rim_metal", float(rim.metal))
						shader_mat.set_shader_parameter("rim_rough", float(rim.rough))
						return shader_mat)
				else:
					ov = _shared("rim_" + str(rim.id), func(): return _mk_simple(Color.html(str(rim.color)), float(rim.metal), float(rim.rough)))
			"brake": ov = _shared("brake", func(): return _mk_simple(Color(0.75, 0.12, 0.08), 0.3, 0.5))
			"plate": ov = _shared("plate", func(): return _mk_simple(Color(0.95, 0.95, 0.9), 0.0, 0.5))
		if ov:
			mi.set_surface_override_material(i, ov)


## The second colour stands out from the paint: dark on light paint, light on dark.
static func livery_color_for(paint: Color) -> Color:
	return Color("15171c") if paint.get_luminance() > 0.55 else Color("f1f2f4")


func _apply_livery() -> void:
	var tile := int(livery.get("tile", -1))
	if tile < 0 or body == null or body.mesh == null:
		return
	var bounds := body.mesh.get_aabb()
	var atlas: Texture2D = load("res://assets/cars/livery_atlas.png")
	var targets: Array[ShaderMaterial] = []
	if sport_paint != null:
		targets.append(sport_paint)
	if mat_paint != null:
		livery_material = ShaderMaterial.new()
		livery_material.shader = LIVERY_SHADER
		mat_paint.next_pass = livery_material
		targets.append(livery_material)
	for material in targets:
		material.set_shader_parameter("livery_atlas", atlas)
		material.set_shader_parameter("livery_tile", tile)
		material.set_shader_parameter("livery_color", livery_color_for(color))
		material.set_shader_parameter("body_min", bounds.position)
		material.set_shader_parameter("body_size", bounds.size)


func _make_finish_driver() -> void:
	# Lightweight helmeted driver, revealed through the windscreen at the finish.
	finish_driver = Node3D.new()
	finish_driver.name = "FinishDriver"
	finish_driver.position = Vector3(-0.35, 0.0, -0.05) + profile.get("driver_offset", Vector3.ZERO)
	# The opaque windshield hides the driver until its alpha changes at finish.
	# Keeping these meshes active avoids introducing them during the camera move.
	finish_driver.visible = true
	add_child(finish_driver)
	var suit := _shared("driver_suit", func(): return _mk_simple(Color(0.28, 0.31, 0.35), 0.0, 0.72))
	# Rivals wear their car's colour on the helmet; the player keeps silver.
	var helmet := _shared("driver_helmet", func(): return _mk_simple(Color(0.83, 0.85, 0.88), 0.08, 0.38)) if is_player \
		else _shared("driver_helmet_" + color.to_html(false), func(): return _mk_simple(color, 0.1, 0.3))
	var visor := _shared("driver_visor", func(): return _mk_simple(Color(0.025, 0.04, 0.065), 0.2, 0.2))
	var torso_mesh := CapsuleMesh.new()
	torso_mesh.radius = 0.18
	torso_mesh.height = 0.48
	torso_mesh.radial_segments = 10
	torso_mesh.rings = 2
	var torso := MeshInstance3D.new()
	torso.mesh = torso_mesh
	torso.material_override = suit
	torso.position = Vector3(0, 0.64, 0.05)
	torso.rotation.x = -0.18
	finish_driver.add_child(torso)
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.145
	head_mesh.height = 0.30
	head_mesh.radial_segments = 12
	head_mesh.rings = 6
	var head := MeshInstance3D.new()
	head.mesh = head_mesh
	head.material_override = helmet
	head.position = Vector3(0, 0.94, 0.07)
	finish_driver.add_child(head)
	var face_mesh := BoxMesh.new()
	face_mesh.size = Vector3(0.21, 0.09, 0.06)
	var face := MeshInstance3D.new()
	face.mesh = face_mesh
	face.material_override = visor
	face.position = Vector3(0, 0.95, -0.06)
	finish_driver.add_child(face)
	for side in [-1.0, 1.0]:
		var arm_mesh := CapsuleMesh.new()
		arm_mesh.radius = 0.055
		arm_mesh.height = 0.38
		arm_mesh.radial_segments = 6
		arm_mesh.rings = 1
		var arm := MeshInstance3D.new()
		arm.mesh = arm_mesh
		arm.material_override = suit
		arm.position = Vector3(side * 0.15, 0.70, -0.12)
		arm.rotation.x = -0.85
		arm.rotation.z = side * 0.25
		finish_driver.add_child(arm)


func show_finish_driver() -> void:
	if finish_driver:
		finish_driver.visible = true
	if finish_glass:
		finish_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		finish_glass.albedo_color = Color(0.05, 0.07, 0.09, 0.22)
		finish_glass.metallic = 0.0
		finish_glass.roughness = 0.06


func _shared(key: String, maker: Callable) -> Material:
	if not shared.has(key):
		shared[key] = maker.call()
	return shared[key]


static func _mk_simple(col: Color, metal: float, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = metal
	m.roughness = rough
	return m


## Tinted laminated glass: premultiplied alpha keeps the full specular
## reflection while the dark tint lets the cabin (and driver) show through
## head-on, about 45% like real privacy glass.
static func _mk_glass() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_PREMULT_ALPHA
	m.albedo_color = Color(0.03, 0.045, 0.06, 0.55)
	m.metallic = 0.0
	m.metallic_specular = 0.55
	m.roughness = 0.04
	m.cull_mode = BaseMaterial3D.CULL_BACK
	m.render_priority = 1
	return m


func _paint(source: Material = null) -> StandardMaterial3D:
	if mat_paint == null:
		# Public GLBs use separate paint surfaces; the atlas variant uses the
		# same finish through SPORT_SHADER's body mask.
		mat_paint = source.duplicate() as StandardMaterial3D if source is StandardMaterial3D else StandardMaterial3D.new()
		# Daylight and ACES compress bright paint toward pastel; use a richer
		# base coat and restrained neutral reflections. Preserve white paint.
		var white_paint := color.s < 0.15 and color.v > 0.8
		mat_paint.albedo_color = color.darkened(0.05 if white_paint else 0.30)
		mat_paint.metallic = PAINT_METALLIC
		mat_paint.metallic_specular = 0.5
		mat_paint.roughness = PAINT_ROUGHNESS
		mat_paint.clearcoat_enabled = true
		mat_paint.clearcoat = PAINT_CLEARCOAT
		mat_paint.clearcoat_roughness = PAINT_CLEARCOAT_ROUGHNESS
		if _flake_normal == null:
			var noise := FastNoiseLite.new()
			noise.seed = 31
			noise.frequency = 0.7
			noise.fractal_type = FastNoiseLite.FRACTAL_NONE
			_flake_normal = NoiseTexture2D.new()
			_flake_normal.width = 256
			_flake_normal.height = 256
			_flake_normal.noise = noise
			_flake_normal.seamless = true
			_flake_normal.as_normal_map = true
			_flake_normal.bump_strength = 0.15
		mat_paint.normal_texture = _flake_normal
		mat_paint.normal_scale = 0.12
	return mat_paint


func _front() -> StandardMaterial3D:
	if mat_front == null:
		mat_front = StandardMaterial3D.new()
		mat_front.albedo_color = Color(0.85, 0.9, 1.0)
		mat_front.roughness = 0.15
		mat_front.metallic = 0.4
		mat_front.emission_enabled = true
		mat_front.emission = Color(0.9, 0.95, 1.0)
		mat_front.emission_energy_multiplier = 1.1
	return mat_front


func _rear() -> StandardMaterial3D:
	if mat_rear == null:
		mat_rear = StandardMaterial3D.new()
		mat_rear.albedo_color = Color(0.5, 0.03, 0.03)
		mat_rear.roughness = 0.25
		mat_rear.emission_enabled = true
		mat_rear.emission = Color(1.0, 0.08, 0.03)
		mat_rear.emission_energy_multiplier = 0.65
	return mat_rear


# ------------------------------------------------------------------ wheels
## The public wheels carry the brake caliper inside the spinning wheel mesh
## (their "trim" surface). Take it out, so it can stay put while the wheel
## turns; returns {name, position, arrays} or {} when there is none. The
## stripped wheel mesh is cached per source mesh (all six cars share it).
func _strip_caliper(w: MeshInstance3D) -> Dictionary:
	var mesh := w.mesh as ArrayMesh
	if mesh == null:
		return {}
	var key: Variant = _mesh_key(mesh, _wheel_cache)
	if not _wheel_cache.has(key):
		var trim := -1
		for i in mesh.get_surface_count():
			var m := mesh.surface_get_material(i)
			if m != null and m.resource_name == "trim":
				trim = i
		if trim < 0:
			_wheel_cache[key] = {}
		else:
			var stripped := ArrayMesh.new()
			for i in mesh.get_surface_count():
				if i == trim:
					continue
				stripped.add_surface_from_arrays(mesh.surface_get_primitive_type(i), mesh.surface_get_arrays(i))
				stripped.surface_set_material(stripped.get_surface_count() - 1, mesh.surface_get_material(i))
			_wheel_cache[key] = {"mesh": stripped, "arrays": mesh.surface_get_arrays(trim), "source": weakref(mesh)}
	var entry: Dictionary = _wheel_cache[key]
	if entry.is_empty():
		return {}
	w.mesh = entry.mesh
	return {"name": String(w.name), "position": w.position, "arrays": entry.arrays}


## One mesh for all four calipers, in car space, each placed as its wheel
## draws it (left wheels are turned half round about their upright, as
## _animate turns them). Front calipers are tagged COLOR.r = 1 and steer in
## the vertex shader.
func _make_calipers(parts: Array) -> void:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var idx := PackedInt32Array()
	var front_pivot := Vector2.ZERO
	for part: Dictionary in parts:
		var arrays: Array = part.arrays
		var pv: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var pn: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var pi: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var left := String(part.name).ends_with("l")
		var front := String(part.name).begins_with("wheel_f")
		var at: Vector3 = part.position
		if front:
			front_pivot = Vector2(absf(at.x), at.z)
		var base := v.size()
		var turn := Vector3(-1.0, 1.0, -1.0) if left else Vector3.ONE
		for i in pv.size():
			v.append(pv[i] * turn + at)
			n.append(pn[i] * turn if not pn.is_empty() else Vector3.UP)
			c.append(Color(1.0 if front else 0.0, 0.0, 0.0))
		if pi.is_empty():
			for i in pv.size():
				pi.append(i)
		for i in pi:
			idx.append(base + i)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = n
	arr[Mesh.ARRAY_COLOR] = c
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	caliper_material = ShaderMaterial.new()
	caliper_material.shader = CALIPER_SHADER
	caliper_material.set_shader_parameter("front_pivot", front_pivot)
	calipers = MeshInstance3D.new()
	calipers.name = "Calipers"
	calipers.mesh = mesh
	calipers.material_override = caliper_material
	model.add_child(calipers)


## Wet tyres (all cars share their tyre materials).
static func set_wet(w: float) -> void:
	for m in _tyre_materials:
		m.set_shader_parameter("wetness", clampf(w, 0.0, 1.0))


## A cache key for `mesh` that is the same every race: its resource path
## (a car model's meshes are reloaded for each race, with new instance ids).
## A mesh without one is keyed by its instance id, and entries whose mesh is
## gone are dropped first: keyed by id alone, these caches gained a stripped
## wheel mesh and its arrays every race and never let go.
static func _mesh_key(mesh: Mesh, cache: Dictionary) -> Variant:
	if not mesh.resource_path.is_empty():
		return mesh.resource_path
	for k in cache.keys():
		if k is int and not is_instance_id_valid(k):
			cache.erase(k)
		elif k is String and (k as String).begins_with("#"):
			var id := int((k as String).substr(1).get_slice(":", 0))
			if not is_instance_id_valid(id):
				cache.erase(k)
	return mesh.get_instance_id() if cache == _wheel_cache else "#%d" % mesh.get_instance_id()


# ------------------------------------------------------------------ lamps
static func _surface_bounds(mesh: Mesh, surface: int) -> AABB:
	var key := "%s:%d" % [str(_mesh_key(mesh, _lamp_bounds)), surface]
	if not _lamp_bounds.has(key):
		var verts: PackedVector3Array = mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
		var box := AABB(verts[0], Vector3.ZERO)
		for p in verts:
			box = box.expand(p)
		_lamp_bounds[key] = box
	return _lamp_bounds[key]


func _lamp(rear: bool, mesh: Mesh, surface: int) -> ShaderMaterial:
	var box := _surface_bounds(mesh, surface)
	var m := ShaderMaterial.new()
	m.shader = LAMP_SHADER
	m.set_shader_parameter("rear", rear)
	m.set_shader_parameter("lamp_min", box.position)
	m.set_shader_parameter("lamp_size", box.size)
	m.set_shader_parameter("lamp_color", Color(1.0, 0.05, 0.02) if rear else Color(1.0, 0.97, 0.92))
	if rear:
		lamp_rear = m
		_rear_lamps.append(m)
	else:
		lamp_front = m
		_front_lamps.append(m)
	m.set_meta("bounds", box)
	return m


## Lamp states for night and braking; only writes what changed.
func _update_lamps() -> void:
	var dark := night > 0.3
	for lamp in _front_lamps:
		lamp.set_shader_parameter("running", DRL_NIGHT if dark else DRL_DAY)
		lamp.set_shader_parameter("beam", BEAM_NIGHT if dark else 0.0)
	for lamp in _rear_lamps:
		lamp.set_shader_parameter("running", TAIL_NIGHT if dark else TAIL_DAY)
		lamp.set_shader_parameter("beam", BRAKE if braking_now else 0.0)
	if halos.size() == 4:
		for i in 2:
			halos[i].visible = dark
		var tail := 1.0 if braking_now else (0.3 if dark else 0.0)
		if braking_now and not dark:
			tail = 0.55
		for i in [2, 3]:
			halos[i].visible = tail > 0.0
		(halos[2].material_override as ShaderMaterial).set_shader_parameter("energy", 1.8 * tail)
		(halos[0].material_override as ShaderMaterial).set_shader_parameter("energy", 1.6)


static func _halo_material(tint: Color, lamp_dir: Vector3) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = HALO_SHADER
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("lamp_dir", lamp_dir)
	return m


## Glow sprites at the lamps: what an eye sees around a bright lamp at night
## and around a brake light, independent of the screen glow pass (which
## daylight skips). Billboards, additive, depth-tested, and only toward the
## way each lamp points (car_halo.gdshader).
func _light_box(role: String) -> AABB:
	var node_path: String = profile.get("light_nodes", {}).get(role, VehicleRig.LIGHTS[role])
	var anchor := rig_root.get_node(node_path) as Node3D
	var meshes := anchor.find_children("*", "MeshInstance3D", true, false)
	if anchor is MeshInstance3D:
		meshes.append(anchor)
	var box := AABB(to_local(anchor.global_position), Vector3.ZERO)
	var first := true
	for mi: MeshInstance3D in meshes:
		if mi.mesh:
			var bounds: AABB = (global_transform.affine_inverse() * mi.global_transform) * mi.get_aabb()
			box = bounds if first else box.merge(bounds)
			first = false
	return box


func _make_halos() -> void:
	var head_box: AABB = lamp_front.get_meta("bounds") if lamp_front else AABB(Vector3(-def.size.x * 0.5, def.size.y * 0.4, -def.size.z * 0.5), Vector3(def.size.x, 0.08, 0.05))
	var tail_box: AABB = lamp_rear.get_meta("bounds") if lamp_rear else AABB(Vector3(-def.size.x * 0.5, def.size.y * 0.5, def.size.z * 0.5 - 0.05), Vector3(def.size.x, 0.06, 0.05))
	if not _legacy():
		head_box = _light_box("front")
		tail_box = _light_box("rear")
	var head_mat := _halo_material(Color(0.85, 0.9, 1.0), Vector3(0, 0, -1))
	var tail_mat := _halo_material(Color(1.0, 0.05, 0.02), Vector3(0, 0, 1))
	for side in [-1.0, 1.0]:
		var q := FxVisual.glow_quad(head_mat, 0.55)
		q.position = Vector3(side * (head_box.end.x - 0.22), head_box.get_center().y, head_box.position.z - 0.08)
		q.visible = false
		if not _legacy():
			q.position = model.transform.affine_inverse() * q.position
		model.add_child(q)
		halos.append(q)
	for side in [-1.0, 1.0]:
		var q := FxVisual.glow_quad(tail_mat, 0.42)
		q.position = Vector3(side * (tail_box.end.x - 0.1), tail_box.get_center().y, tail_box.end.z + 0.06)
		q.visible = false
		if not _legacy():
			q.position = model.transform.affine_inverse() * q.position
		model.add_child(q)
		halos.append(q)
	_update_lamps()


## The shield's shell: an ellipsoid that hugs the body, drawn by
## car_shield.gdshader (rim glow, hexagon lattice, ripple where a blow struck).
const SHIELD_SHADER := preload("res://shaders/car_shield.gdshader")
const SHIELD_RIPPLE_TIME := 0.45
var _shield_hit := 2.0


func _make_shield() -> void:
	shield = MeshInstance3D.new()
	var sm := SphereMesh.new()
	var sz: Vector3 = def.size
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 32
	sm.rings = 16
	shield.mesh = sm
	var m := ShaderMaterial.new()
	m.shader = SHIELD_SHADER
	shield.material_override = m
	shield.position = Vector3(0, sz.y * 0.45, 0)
	shield.scale = Vector3(sz.x * 0.5 + 0.45, sz.y * 0.5 + 0.4, sz.z * 0.5 + 0.55)
	shield.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shield.visible = false
	add_child(shield)


## A blow the shield stopped, travelling along `world_dir` (world space):
## a ripple runs over the shell from where it struck.
func shield_hit(world_dir: Vector3) -> void:
	if shield == null:
		return
	var from := -world_dir if world_dir.length_squared() > 0.0001 else global_basis.z
	var local := (shield.global_basis.inverse() * from)
	(shield.material_override as ShaderMaterial).set_shader_parameter("hit_dir", local.normalized() if local.length_squared() > 0.0001 else Vector3.FORWARD)
	_shield_hit = 0.0


func _make_headlights() -> void:
	var sz: Vector3 = def.size
	for side in [-1.0, 1.0]:
		var l := SpotLight3D.new()
		l.position = Vector3(side * (sz.x * 0.5 - 0.3), sz.y * 0.42, -sz.z * 0.5 + 0.05)
		if not _legacy():
			var bounds := _light_box("front")
			l.position = Vector3(bounds.get_center().x + side * bounds.size.x * .39, bounds.get_center().y, bounds.position.z)
		# Dipped-beam aim: a few degrees down, so the pool reaches well down
		# the road, with soft edges instead of a hard disc.
		l.rotation = Vector3(deg_to_rad(-4.0), side * deg_to_rad(-3.0), 0)
		l.spot_range = 60.0
		l.spot_angle = 34.0
		l.spot_attenuation = 1.4
		l.light_color = Color(0.9, 0.95, 1.0)
		l.light_energy = 0.0
		l.visible = false
		l.shadow_enabled = false
		l.light_specular = 0.3
		add_child(l)
		if side < 0:
			head_l = l
		else:
			head_r = l
		# Atlas models have no separate lamp material. Keep small luminous
		# lenses even when the optional road-lighting spots are budgeted out.
		if sport_paint != null and mat_front == null:
			_front()
		if sport_paint != null:
			var lens := MeshInstance3D.new()
			var mesh := BoxMesh.new()
			mesh.size = Vector3(0.28, 0.065, 0.025)
			lens.mesh = mesh
			lens.material_override = mat_front
			lens.position = l.position
			lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(lens)


func set_night(n: float) -> void:
	night = n
	_apply_headlights()
	_update_lamps()
	if mat_front:
		mat_front.emission_energy_multiplier = 3.0 if n > 0.3 else 1.1


func _apply_headlights() -> void:
	var on := night > 0.3 and (is_player or _bot_beams)
	if head_l:
		head_l.light_energy = HEADLIGHT_ENERGY if on else 0.0
		head_r.light_energy = HEADLIGHT_ENERGY if on else 0.0
		head_l.visible = on
		head_r.visible = on


static func update_headlight_budget(visuals: Array[CarVisual], focus: Vector3) -> void:
	# Two functional player spots are reserved even on low. Bots share a
	# separate spot budget (omni combat/street lights have their own limit).
	var candidates: Array[CarVisual] = []
	for visual in visuals:
		visual._bot_beams = false
		if not visual.is_player and visual.night > 0.3 and visual.is_visible_in_tree() and visual.global_position.distance_squared_to(focus) < 70.0 * 70.0:
			candidates.append(visual)
	candidates.sort_custom(func(a: CarVisual, b: CarVisual): return a.global_position.distance_squared_to(focus) < b.global_position.distance_squared_to(focus))
	var slots := mini(int(Quality.p.fx_light_limit), Quality.SPOT_LIGHTS_PER_MESH - 2) / 2
	for i in mini(slots, candidates.size()):
		candidates[i]._bot_beams = true
	for visual in visuals:
		visual._apply_headlights()


## Wheel track (m) the median's height is read under, and what it does to
## the body: metres up, radians of roll (positive: right side up).
const WHEEL_TRACK := 1.6
var median_heave := 0.0
var median_roll := 0.0


## Heading (radians) a spinning hit adds while `spin_t` of
## CombatRules.SPIN_DURATION is left: one full turn, quick at the blow and
## settling at the end. It starts and ends at a whole turn, so the body
## never jumps when a spin begins or runs out.
static func spin_offset(spin_t: float, spin_dir: int) -> float:
	var k := clampf(1.0 - spin_t / CombatRules.SPIN_DURATION, 0.0, 1.0)
	return TAU * (1.0 - (1.0 - k) * (1.0 - k)) * float(spin_dir)


## Place and animate from the sim state. Call once per rendered frame.
## Where apply_state() last put the car on the track (its lane, before hop,
## lift or the median), and the track's direction there: the race scene
## reuses them for the reflection probe and the rain instead of asking again.
var track_point := Vector3.ZERO
var track_tangent := Vector3.FORWARD


func apply_state(c: CarState, track: RaceTrack, dt: float, pose: Dictionary = {}) -> void:
	_apply_damage(c)
	# Round an island on the other carriageway, its frame (RaceTrack.geo).
	var s := track.geo(float(pose.get("s", c.s)), int(pose.get("via", c.via)))
	var d_now := float(pose.get("d", c.d))
	var p := track.pos(s, d_now)
	var t := track.tangent(s)
	track_point = p
	track_tangent = t
	var yaw_g := atan2(-t.x, -t.z) - float(pose.get("yaw", c.yaw))
	if c.spin_t > 0.0:
		yaw_g += spin_offset(c.spin_t, c.spin_dir)
	# A drift swings the tail out: the body points further into the bend
	# than the car travels (drawn only; the simulation's heading is its path).
	var slide := c.drift * signf(c.steer) * DRIFT_ANGLE if c.wreck_t <= 0.0 else 0.0
	drift_angle = lerpf(drift_angle, slide, 1.0 - exp(-maxf(dt, 0.0) * 8.0))
	yaw_g -= drift_angle
	var roll := 0.0
	var pitch := asin(clampf(t.y, -0.5, 0.5))
	var lift := 0.0
	if c.wreck_t > 0.0:
		var thrown := _wreck_pose(c, dt)
		lift = thrown.x
		roll = thrown.y
		pitch += thrown.z
	else:
		wreck_roll = 0.0
		# lean into corners and under braking
		roll = -c.steer * 0.035 * clampf(c.v / 30.0, 0.0, 1.0) - c.drift * 0.03 * signf(c.steer)
		pitch += (-0.02 if c.gas_on else 0.0) + (0.035 if c.braking else 0.0)
	p.y += float(pose.get("hop", c.hop)) + lift
	# Lungomare's median: each side of the car rides up its own wheels' height
	# of the hump, through a stiff suspension (about 40 ms to settle).
	var lift_l := track.median_lift(s, d_now - WHEEL_TRACK * 0.5)
	var lift_r := track.median_lift(s, d_now + WHEEL_TRACK * 0.5)
	var settle := 1.0 - exp(-maxf(dt, 0.0) * 26.0)
	median_heave = lerpf(median_heave, (lift_l + lift_r) * 0.5, settle)
	median_roll = lerpf(median_roll, atan2(lift_r - lift_l, WHEEL_TRACK), settle)
	p.y += median_heave
	roll += median_roll
	base_pos = p
	var b := Basis.from_euler(Vector3(pitch, yaw_g, roll))
	global_transform = Transform3D(b, p + _wreck_pivot(c, b))
	var ground := track_point
	ground.y += 0.025 + track.median_lift(s, d_now)
	contact_shadow.global_transform = Transform3D(Basis.from_euler(Vector3(asin(clampf(t.y, -0.5, 0.5)), yaw_g, 0.0)), ground)
	contact_shadow.transparency = clampf((float(pose.get("hop", c.hop)) + lift) / 1.5, 0.0, 1.0)
	_animate(c, dt, c.def.grip * (29.0 if c.is_player and not c.autopilot else 22.0) * (1.0 + c.drift * 0.5) * (1.8 if c.hbrake_t > 0.0 else 1.0))


## Place the car on flat ground at a world position and heading (points
## mode): forward is (-sin h, cos h) in (x, z), as in the simulation.
## `pose` ({x, z, h, hop}, as ArenaScene samples it between two steps)
## overrides where the car is drawn; the state still drives everything else.
func apply_world(c: ArenaCar, dt: float, pose: Dictionary = {}) -> void:
	_apply_damage(c)
	var x := float(pose.get("x", c.x))
	var z := float(pose.get("z", c.z))
	var h := float(pose.get("h", c.h))
	var hop := float(pose.get("hop", c.hop))
	var at := Vector2(x, z)
	var yaw_g := atan2(sin(h), -cos(h))
	var roll := 0.0
	var pitch := 0.0
	var lift := 0.0
	if c.wreck_t > 0.0:
		var thrown := _wreck_pose(c, dt)
		lift = thrown.x
		roll = thrown.y
		pitch = thrown.z
	else:
		wreck_roll = 0.0
		roll = -c.steer * 0.045 * clampf(c.v / 20.0, 0.0, 1.0) - c.drift * 0.04 * signf(c.steer)
		pitch = (-0.02 if c.gas_on else 0.0) + (0.035 if c.braking else 0.0)
	# On the oval's banked edge the car sits on the slope, tilted with it.
	var ground := Arena.ground(at)
	var tilt := Basis(Quaternion(Vector3.UP, Arena.ground_normal(at)))
	var p := Vector3(x, ground + hop + lift, z)
	base_pos = p
	var b := tilt * Basis.from_euler(Vector3(pitch, yaw_g, roll))
	global_transform = Transform3D(b, p + _wreck_pivot(c, b))
	contact_shadow.global_transform = Transform3D(tilt * Basis.from_euler(Vector3(0.0, yaw_g, 0.0)), Vector3(x, ground + 0.025, z))
	contact_shadow.transparency = clampf((hop + lift) / 1.5, 0.0, 1.0)
	# The wheels show the lock the driver holds, eased off with speed.
	_animate(c, dt, 22.0 * float(c.def.grip), 0.5 / (1.0 + absf(c.v) * 0.04))


## How high (m) a wreck throws the car, and how long it takes to roll over
## once and land back on its wheels.
const WRECK_HOP := 1.3
const WRECK_ROLL_TIME := 0.85
## The roll turns about the body's middle, not the tyres' contact, so the
## roof clears the road upside down.
const WRECK_PIVOT := 0.65


func _wreck_pivot(c: CarState, b: Basis) -> Vector3:
	if c.wreck_t <= 0.0:
		return Vector3.ZERO
	var centre := Vector3.UP * WRECK_PIVOT
	return centre - b * centre


## The blow that wrecked the car, in its own frame (x to the driver's
## right): it rolls the way it was hit. Without one it rolls by its id.
func wrecked(blow: Vector2 = Vector2.ZERO) -> void:
	_wreck_dir = signf(blow.x)


## A wreck, drawn: thrown up, one full barrel roll back onto the wheels, then
## the old slight damaged tilt while it burns (FxVisual.wreck). Returns
## (lift m, roll rad, pitch rad); the simulation keeps sliding the car.
func _wreck_pose(c: CarState, dt: float) -> Vector3:
	if wreck_roll == 0.0:
		wreck_clock = 0.0
	wreck_clock += dt
	wreck_roll = minf(wreck_roll + dt * 3.0, 1.0)
	var k := clampf(wreck_clock / WRECK_ROLL_TIME, 0.0, 1.0)
	var way := _wreck_dir if _wreck_dir != 0.0 else (1.0 if c.id % 2 == 0 else -1.0)
	var turn := TAU * (1.0 - (1.0 - k) * (1.0 - k)) * way
	return Vector3(WRECK_HOP * 4.0 * k * (1.0 - k), turn + 0.12 * wreck_roll, 0.04 * wreck_roll + 0.18 * sin(PI * k))


## Below this share of its armour a car trails smoke from under the bonnet,
## so anyone can see who is one blow from a wreck.
const DAMAGE_SMOKE_HEALTH := 0.3
var damage_smoke: CPUParticles3D
static var _damage_puff: QuadMesh


func _make_damage_smoke() -> void:
	if _damage_puff == null:
		_damage_puff = QuadMesh.new()
		_damage_puff.size = Vector2.ONE * 0.9
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		mat.vertex_color_use_as_albedo = true
		mat.albedo_texture = FxVisual.DrivingParticles._smoke_texture()
		_damage_puff.material = mat
	damage_smoke = CPUParticles3D.new()
	damage_smoke.name = "DamageSmoke"
	damage_smoke.mesh = _damage_puff
	damage_smoke.amount = 10
	damage_smoke.lifetime = 1.1
	damage_smoke.local_coords = false
	damage_smoke.emitting = false
	damage_smoke.position = Vector3(0.0, def.size.y * 0.55, -def.size.z * 0.3)
	damage_smoke.direction = Vector3.UP
	damage_smoke.spread = 20.0
	damage_smoke.initial_velocity_min = 1.0
	damage_smoke.initial_velocity_max = 2.2
	damage_smoke.gravity = Vector3(0.0, 1.0, 0.0)
	damage_smoke.scale_amount_min = 0.6
	damage_smoke.scale_amount_max = 1.4
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.4))
	grow.add_point(Vector2(1.0, 1.0))
	damage_smoke.scale_amount_curve = grow
	var soot := Gradient.new()
	soot.set_color(0, Color(0.12, 0.11, 0.1, 0.0))
	soot.set_color(1, Color(0.3, 0.3, 0.3, 0.0))
	soot.add_point(0.15, Color(0.14, 0.13, 0.12, 0.6))
	damage_smoke.color_ramp = soot
	damage_smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(damage_smoke)


## Points mode: build the ram charge's plough. Shown while `ram_t` runs.
func enable_ram() -> void:
	if ram_fx != null:
		return
	var col := Data.pw_col("ram")
	var sz: Vector3 = def.size
	ram_fx = Node3D.new()
	ram_fx.name = "RamCharge"
	ram_fx.position = Vector3(0.0, 0.0, -sz.z * 0.5 - 0.25)
	ram_fx.visible = false
	add_child(ram_fx)
	# A shallow V of light across the nose, the point forward.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := sz.x * 0.5 + 0.25
	for side in [-1.0, 1.0]:
		var tip_low := Vector3(0.0, 0.2, -0.55)
		var tip_high := Vector3(0.0, 1.05, -0.55)
		var end_low := Vector3(side * half, 0.2, 0.35)
		var end_high := Vector3(side * half, 1.05, 0.35)
		for v in [tip_low, end_low, end_high, tip_low, end_high, tip_high]:
			st.set_color(Color(1, 1, 1, 0.55 if v.y > 0.5 else 0.95))
			st.add_vertex(v)
	var plough := MeshInstance3D.new()
	plough.mesh = st.commit()
	var mat := FxVisual.add_material(col, 2.2, 1.0)
	mat.vertex_color_use_as_albedo = true
	plough.material_override = mat
	plough.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	plough.name = "Plough"
	ram_fx.add_child(plough)
	var glow := FxVisual.glow_quad(FxVisual.glow_material(col, 2.0), 2.6)
	glow.position = Vector3(0.0, 0.65, -0.2)
	glow.name = "Glow"
	ram_fx.add_child(glow)
	var floor_glow := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(sz.x + 1.6, sz.z * 0.9)
	floor_glow.mesh = plane
	var floor_mat := FxVisual.glow_material(col, 1.4)
	floor_mat.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED
	floor_glow.material_override = floor_mat
	floor_glow.position = Vector3(0.0, 0.04, sz.z * 0.3)
	floor_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	floor_glow.name = "FloorGlow"
	ram_fx.add_child(floor_glow)


## Wheels, lights, nitro, shield and the respawn blink: the same in both modes.
## `full_lock` (radians) overrides the race's speed-limited wheel angle.
func _animate(c: CarState, dt: float, lateral_accel: float, full_lock := -1.0) -> void:
	# wheels
	spin += c.v * dt / visual_wheel_radius
	if spin > TAU * 100.0:
		spin -= TAU * 100.0
	# Match the simulation's speed-limited turning curvature. A fixed full-lock
	# wheel angle at highway speed makes tires appear to scrub sideways.
	var speed := maxf(absf(c.v), 1.0)
	var curvature := minf(0.12, lateral_accel / (speed * speed))
	var target_steer := -atan(c.steer * curvature * visual_wheelbase)
	if full_lock >= 0.0:
		target_steer = -c.steer * full_lock
	steer_vis = lerpf(steer_vis, target_steer, minf(1.0, dt * 12.0))
	_pose_wheels()
	if caliper_material:
		caliper_material.set_shader_parameter("steer", steer_vis)
	# lights
	var braking := c.braking or c.v < -0.1
	if braking != braking_now:
		braking_now = braking
		_update_lamps()
	if mat_rear:
		var base := 0.9 if night > 0.3 else 0.65
		mat_rear.emission_energy_multiplier = 3.5 if braking else base
	if sport_paint:
		sport_paint.set_shader_parameter("brake_light", 1.0 if (c.braking or c.v < -0.1) else (0.2 if night > 0.3 else 0.0))
	for jet in nitro_jets:
		jet.visible = c.nitro_t > 0.0 and c.wreck_t <= 0.0 and not c.finished
	shield.visible = c.shield_t > 0.0
	_shield_hit = minf(_shield_hit + dt / SHIELD_RIPPLE_TIME, 2.0)
	if shield.visible:
		# Fades in when raised; in its last 1.5 s it flickers so everyone
		# can see it is about to drop.
		var now := Time.get_ticks_msec() * 0.001
		var strength := clampf((CombatRules.SHIELD_DURATION - c.shield_t) / 0.25, 0.25, 1.0) if c.shield_t > CombatRules.SHIELD_DURATION - 0.25 else 1.0
		if c.shield_t < 1.5:
			strength *= 0.45 + 0.55 * float(fmod(now * (4.0 + (1.5 - c.shield_t) * 6.0), 1.0) < 0.6)
		var material := shield.material_override as ShaderMaterial
		material.set_shader_parameter("strength", strength)
		material.set_shader_parameter("hit_t", _shield_hit)
	var smoking := c.health < c.max_hp * DAMAGE_SMOKE_HEALTH and c.wreck_t <= 0.0 and not c.finished
	if smoking != damage_smoke.emitting:
		damage_smoke.emitting = smoking
	if ram_fx != null:
		var ram_left: float = (c as ArenaCar).ram_t if c is ArenaCar else 0.0
		ram_fx.visible = ram_left > 0.0 and c.wreck_t <= 0.0
		if ram_fx.visible:
			# Throbs while charged and shrinks away over the last 0.3 s.
			var beat := 1.0 + 0.08 * sin(Time.get_ticks_msec() * 0.02)
			ram_fx.scale = Vector3.ONE * beat * clampf(ram_left / 0.3, 0.2, 1.0)
	# respawn blink
	if c.invuln_t > 0.0:
		blink += dt
		model.visible = fmod(blink, 0.16) < 0.09
	else:
		blink = 0.0
		model.visible = true
	if finish_driver:
		finish_driver.visible = model.visible
	visible = not (c.wreck_t > 0.0 and c.wreck_t < 0.05)


func _pose_wheels() -> void:
	for nm: String in wheels:
		var pivot: Node3D = wheels[nm]
		var steer := steer_vis if nm.begins_with("wheel_f") else 0.0
		if _legacy():
			var left := nm.ends_with("l")
			pivot.rotation = Vector3(spin if left else -spin, steer + (PI if left else 0.), 0.)
		else:
			pivot.basis = Basis(Vector3.UP, steer) * Basis(Vector3.RIGHT, -spin) * _wheel_rest[nm]
			if rig_calipers.has(nm):
				(rig_calipers[nm] as Node3D).basis = Basis(Vector3.UP, steer) * _caliper_rest[nm]


## Two tapered shells in one shared surface. +Z points out of the exhaust.
static func _nitro_mesh() -> ArrayMesh:
	if _flame_mesh != null:
		return _flame_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var radii := [0.72, 1.0, 0.53, 0.02]
	var distances := [0.0, 0.17, 0.62, 1.0]
	var corners := [Vector2i.ZERO, Vector2i.DOWN, Vector2i.RIGHT, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.ONE]
	for core in [false, true]:
		var radius := 0.085 if core else 0.15
		var length_m := 0.42 if core else 1.15
		for ring in 3:
			for sector in 8:
				for corner: Vector2i in corners:
					var u := (sector + corner.x) / 8.0
					var row := ring + corner.y
					var r := float(radii[row]) * radius
					st.set_uv(Vector2(u, distances[row]))
					st.set_color(Color.WHITE if core else Color.BLACK)
					st.add_vertex(Vector3(cos(TAU * u) * r, sin(TAU * u) * r, float(distances[row]) * length_m))
	st.index()
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/nitro_flame.gdshader")
	st.set_material(mat)
	_flame_mesh = st.commit()
	return _flame_mesh


func _make_nitro() -> void:
	for side in [-1.0, 1.0]:
		var jet := MeshInstance3D.new()
		jet.mesh = _nitro_mesh()
		jet.visibility_range_end = 85.0
		jet.position = Vector3(side * def.size.x * 0.3, 0.3, def.size.z * 0.5)
		jet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		jet.visible = false
		# Bright bloom where the flame leaves the car.
		var flare := FxVisual.glow_quad(_shared("exhaust_glow", func(): return FxVisual.glow_material(Color(0.48, 0.84, 1.0), 1.35)), 0.42)
		_nitro_flares.append(flare)
		flare.visibility_range_end = 65.0
		flare.position.z = 0.04
		jet.add_child(flare)
		if _legacy():
			add_child(jet)
		else:
			var side_key := "left" if side < 0 else "right"
			var socket_path: String = profile.get("nitro_sockets", {}).get(side_key, VehicleRig.SOCKETS[side_key])
			rig_root.get_node(socket_path).add_child(jet)
			jet.position = Vector3.ZERO
		nitro_jets.append(jet)
