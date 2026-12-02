class_name FxVisual
extends Node3D
## Visuals for the sim's transient objects: projectiles (eagle/bolt), mines
## and shock domes. Nodes are pooled per id so the sim stays visual-free.
## Also spawns short-lived explosion flashes from "boom"/"zap" events and the
## fire and smoke of a wreck. Points mode draws its weapons with the same
## pools (setup_world + world_units), adding cluster darts and oil slicks.

var race: Race
var track: RaceTrack
var _nodes: Dictionary = {}  # id -> Node3D
var _flashes: Array = []     # [{unit, t, ttl, r}]
var _t := 0.0
var _skid_car: CarVisual
var _skid_previous := {}
var _skid_next := 0
var _skid_count := 0
var _skids: MultiMesh
const MAX_SKIDS := 320
const FLASH_POOL := 8
const RING_POOL := 6
const POOL_CAPS := {"bolt": 54, "eagle": 18, "mine": 24, "dome": 3,
	"smoke": 6, "exhaust": 3, "spray": 6, "scrape": 3, "debris": 1}
const COMBAT_KINDS := ["bolt", "eagle", "mine", "dome"]
## Points mode: what one round can have out at once (Arena keeps at most 21
## mines and slicks; a cluster throws five darts).
const ARENA_CAPS := {"bolt": 18, "eagle": 12, "cluster": 25, "mine": 20, "oil": 10, "dome": 6}
## Wrecks burning at once; a further wreck takes over the oldest fire.
const WRECK_POOL := 3
const WRECK_FIRE := Color(1.0, 0.42, 0.1)
const WRECK_SMOKE_LIFETIME := 2.2
## One simulation tick (Race and Arena both step at 60 Hz).
const SIM_DT := 1.0 / 60.0
const DrivingParticles = preload("res://scripts/game/driving_particles.gd")
var driving: DrivingParticles
var _driving_visuals := {}
const CORE_DISTANCE := 210.0
# Sparks outlive the flash itself; the unit stays visible until they are gone.
const FLASH_SPARK_TAIL := 0.35
var _flash_pool: Array = []   # [{root, core, halo, ring, light, sparks}]
var _flash_next := 0
var _ring_pool: Array = []   # fixed activation-ring slots and animation state
var _ring_next := 0
var _free: Dictionary = {}   # kind -> hidden nodes ready for reuse
var _node_key: Dictionary = {}  # id -> kind
var _pools_ready := false
var _allocated_units := 0
var _peak_active := 0
var _saturated_frames := 0
var _overflow_samples := 0
var _lights_left := 0
var _focus := Vector3.ZERO
var _caps: Dictionary = POOL_CAPS
var _kinds: Array = COMBAT_KINDS
var _wreck_pool: Array = []  # [{root, smoke, fire, debris, target, t, tail, active}]
var _wreck_next := 0
## Where this frame falls between the last two simulation steps (0: the
## step before, 1: the latest), as RenderPose draws the cars. Weapons are
## drawn back along their flight by the part of a tick not yet reached.
var alpha := 1.0
## True while the sky draws no glow (bright daylight skips the bloom pass to
## save the phone the work): the additive halos then stand in for bloom,
## brighter and wider, so combat effects still read as light.
var bloomless := false:
	set(value):
		if value != bloomless:
			bloomless = value
			_apply_halo_gain()
const BLOOMLESS_GAIN := 1.7
const BLOOMLESS_SPREAD := 1.25
var _halo_gain := 1.0
var _halo_mats: Array = []   # [[material, colour at full bloom]] of the pooled halos and trails
## Points mode: the weapons to draw this frame, built by the arena scene.
## Each is {id, key (a kind in ARENA_CAPS), pos, fwd, up, threat, armed, warn, r}.
var world_units: Array = []

static var _mats: Dictionary = {}
static var _glow_tex: GradientTexture2D
static var _quad: QuadMesh


## Soft round falloff shared by every glow.
static func _glow_texture() -> GradientTexture2D:
	if _glow_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.35, Color(1, 1, 1, 0.4))
		_glow_tex = GradientTexture2D.new()
		_glow_tex.gradient = g
		_glow_tex.width = 64
		_glow_tex.height = 64
		_glow_tex.fill = GradientTexture2D.FILL_RADIAL
		_glow_tex.fill_from = Vector2(0.5, 0.5)
		_glow_tex.fill_to = Vector2(1.0, 0.5)
	return _glow_tex


## Camera-facing additive glow: the neon halo behind the combat effects.
## Colours above 1.0 are intentional so the halo feeds the bloom pass.
static func glow_material(col: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_texture = _glow_texture()
	m.albedo_color = Color(col.r * energy, col.g * energy, col.b * energy, 1.0)
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.billboard_keep_scale = true
	m.disable_fog = true
	return m


static func glow_quad(mat: Material, size: float) -> MeshInstance3D:
	if _quad == null:
		_quad = QuadMesh.new()
	var q := MeshInstance3D.new()
	q.mesh = _quad
	q.material_override = mat
	q.scale = Vector3(size, size, size)
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	q.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	return q


## Additive solid colour for shockwave rings, cores and trails.
static func add_material(col: Color, energy: float, alpha: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(col.r * energy, col.g * energy, col.b * energy, alpha)
	m.disable_fog = true
	return m


static func _tint(node: MeshInstance3D, col: Color, energy: float, alpha: float) -> void:
	(node.material_override as StandardMaterial3D).albedo_color = Color(col.r * energy, col.g * energy, col.b * energy, alpha)


static func _set_alpha(node: MeshInstance3D, alpha: float) -> void:
	(node.material_override as StandardMaterial3D).albedo_color.a = alpha


static func _mat(key: String, col: Color, energy: float, alpha: float = 1.0) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col, alpha)
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mats[key] = m
	return m


func setup(p_race: Race, p_track: RaceTrack, p_car: CarVisual = null, p_cars: Array[CarVisual] = []) -> void:
	race = p_race
	track = p_track
	_skid_car = p_car
	_driving_visuals.clear()
	for i in mini(p_cars.size(), race.cars.size()):
		_driving_visuals[race.cars[i]] = p_cars[i]
	if p_car != null:
		_driving_visuals[race.player] = p_car
	if _pools_ready:
		_reset_visuals()
		return
	var plane := PlaneMesh.new()
	plane.size = Vector2(0.18, 1.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.07, 0.065, 0.06, 0.34)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	# Instance colour fades a mark as newer ones replace it.
	mat.vertex_color_use_as_albedo = true
	plane.material = mat
	_skids = MultiMesh.new()
	_skids.transform_format = MultiMesh.TRANSFORM_3D
	_skids.use_colors = true
	_skids.mesh = plane
	_skids.instance_count = MAX_SKIDS
	_skids.visible_instance_count = 0
	var marks := MultiMeshInstance3D.new()
	marks.multimesh = _skids
	marks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(marks)
	_build_pools()
	driving = DrivingParticles.new(self, POOL_CAPS, _glow_texture())
	_allocated_units += driving.allocated
	Quality.budget_changed.connect(_apply_driving_budget)


## Points mode: the same pools without a race or a track; the arena hands
## its weapons over in `world_units` every frame.
func setup_world(caps: Dictionary = ARENA_CAPS) -> void:
	race = null
	track = null
	if _pools_ready:
		_reset_visuals()
		return
	_caps = caps
	_kinds = caps.keys()
	_build_pools()


func _apply_driving_budget() -> void:
	# Hide existing tails immediately, including when quality drops mid-drift.
	driving.reset()


func _collect_halos(n: Node) -> void:
	for child in n.get_children():
		if child.has_meta("decorative") and child is MeshInstance3D:
			var m := (child as MeshInstance3D).material_override as StandardMaterial3D
			if m != null and m.blend_mode == BaseMaterial3D.BLEND_MODE_ADD and not _mats.values().has(m):
				_halo_mats.append([m, m.albedo_color])
		_collect_halos(child)


func _apply_halo_gain() -> void:
	_halo_gain = BLOOMLESS_GAIN if bloomless else 1.0
	for pair: Array in _halo_mats:
		var base: Color = pair[1]
		(pair[0] as StandardMaterial3D).albedo_color = Color(base.r * _halo_gain, base.g * _halo_gain, base.b * _halo_gain, base.a)


func _apply_wreck_budget() -> void:
	var full := bool(Quality.p.fx_extras)
	for unit: Dictionary in _wreck_pool:
		(unit.smoke as GPUParticles3D).amount_ratio = 1.0 if full else 0.5
		(unit.fire as GPUParticles3D).amount_ratio = 1.0 if full else 0.6


## Everything combat spawns is created once here, hidden, and reused, so no
## node, mesh or material is allocated when something fires or blows up.
func _build_pools() -> void:
	if _pools_ready:
		return
	_pools_ready = true
	var sph := SphereMesh.new()
	sph.radius = 1.0
	sph.height = 2.0
	# Each explosion is a hot core, a soft halo, a shockwave ring along the
	# ground, a light and a burst of sparks.
	var wave := TorusMesh.new()
	wave.inner_radius = 0.9
	wave.outer_radius = 1.0
	wave.rings = 32
	wave.ring_segments = 4
	var spark_mesh := QuadMesh.new()
	spark_mesh.size = Vector2(0.22, 0.22)
	var spark_mat := glow_material(Color.WHITE, 2.5)
	spark_mat.vertex_color_use_as_albedo = true
	spark_mesh.material = spark_mat
	var shrink := Curve.new()
	shrink.add_point(Vector2(0.0, 1.0))
	shrink.add_point(Vector2(1.0, 0.0))
	for i in FLASH_POOL:
		var root := Node3D.new()
		root.visible = false
		add_child(root)
		var core := _mk(sph, add_material(Color.WHITE, 1.0, 0.8))
		root.add_child(core)
		var halo := glow_quad(glow_material(Color.WHITE, 1.0), 1.0)
		root.add_child(halo)
		var ring := _mk(wave, add_material(Color.WHITE, 1.0, 0.9))
		ring.position.y = -0.55
		root.add_child(ring)
		var light := OmniLight3D.new()
		light.shadow_enabled = false
		root.add_child(light)
		var sparks := CPUParticles3D.new()
		sparks.emitting = false
		sparks.one_shot = true
		sparks.explosiveness = 1.0
		sparks.amount = 18
		sparks.lifetime = 0.55
		sparks.mesh = spark_mesh
		sparks.direction = Vector3.UP
		sparks.spread = 180.0
		sparks.initial_velocity_min = 5.0
		sparks.initial_velocity_max = 15.0
		sparks.gravity = Vector3(0.0, -16.0, 0.0)
		sparks.damping_min = 1.5
		sparks.damping_max = 3.0
		sparks.scale_amount_curve = shrink
		sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(sparks)
		_flash_pool.append({"root": root, "core": core, "halo": halo, "ring": ring, "light": light, "sparks": sparks, "index": i})
		_allocated_units += 1
	var torus := TorusMesh.new()
	torus.inner_radius = 0.88
	torus.outer_radius = 1.0
	torus.rings = 24
	torus.ring_segments = 8
	for i in RING_POOL:
		var material := add_material(Color.WHITE, 1.0, 0.8)
		var root := Node3D.new()
		root.visible = false
		add_child(root)
		var node := _mk(torus, material)
		root.add_child(node)
		var halo := glow_quad(glow_material(Color.WHITE, 1.0), 1.5)
		root.add_child(halo)
		_ring_pool.append({"root": root, "node": node, "mat": material, "halo": halo,
			"active": false, "elapsed": 0.0, "duration": 0.4, "stretch": Vector3.ONE,
			"from": Vector3.ZERO, "to": Vector3.ZERO, "index": i})
		_allocated_units += 1
	for kind in _kinds:
		for i in int(_caps[kind]):
			var unit: Node3D
			if kind == "dome":
				unit = _make_dome()
			elif kind == "mine":
				unit = _make_mine({})
			elif kind == "oil":
				unit = _make_oil()
			else:
				unit = _make_proj({"kind": kind})
			_release(kind, unit)
			_allocated_units += 1
	for i in WRECK_POOL:
		_wreck_pool.append(_make_wreck())
		_allocated_units += 1
	_collect_halos(self)
	_apply_halo_gain()
	Quality.budget_changed.connect(_apply_wreck_budget)
	_apply_wreck_budget()


## The decoration/light budget each pooled unit was last set to (see _sync_units).
var _budget_of := {}


func _acquire(key: String) -> Node3D:
	var pool: Array = _free.get(key, [])
	if pool.is_empty():
		return null
	var n: Node3D = pool.pop_back()
	n.visible = true
	return n


func _release(key: String, n: Node3D) -> void:
	n.visible = false
	_budget_of.erase(n)
	if not _free.has(key):
		_free[key] = []
	_free[key].append(n)


func _mk(mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	return mi


func _make_proj(p: Dictionary) -> Node3D:
	var root := Node3D.new()
	add_child(root)
	if p.kind == "eagle":
		# Keep Shqiponja recognizable after firing, as in the Three.js version.
		var icon := Sprite3D.new()
		icon.name = "Icon"
		icon.texture = PowerupIcons.texture("eagle")
		icon.pixel_size = 0.0085
		icon.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		icon.shaded = false
		icon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(icon)
		var l := OmniLight3D.new()
		l.light_color = Color.html(Data.PW.eagle.col)
		l.light_energy = 2.0
		l.omni_range = 7.0
		l.shadow_enabled = false
		root.add_child(l)
		var halo := glow_quad(glow_material(Color.html(Data.PW.eagle.col), 1.6), 3.2)
		halo.set_meta("decorative", true)
		root.add_child(halo)
		root.add_child(_trail(Color.html(Data.PW.eagle.col), 0.24, 9.0))
	elif p.kind == "cluster":
		# A cluster's darts: thinner and shorter than a bolt, in its own colour.
		var col := Data.pw_col("cluster")
		var dart := CylinderMesh.new()
		dart.top_radius = 0.05
		dart.bottom_radius = 0.1
		dart.height = 1.6
		dart.radial_segments = 6
		var beam := _mk(dart, _mat("cluster", col.lerp(Color.WHITE, 0.35), 2.6))
		beam.rotation.x = PI * 0.5
		root.add_child(beam)
		var l := OmniLight3D.new()
		l.light_color = col
		l.light_energy = 1.2
		l.omni_range = 5.0
		l.shadow_enabled = false
		root.add_child(l)
		var halo := glow_quad(glow_material(col, 1.8), 1.3)
		halo.set_meta("decorative", true)
		root.add_child(halo)
		root.add_child(_trail(col, 0.09, 4.5))
	else:
		var bolt := CylinderMesh.new()
		bolt.top_radius = 0.08
		bolt.bottom_radius = 0.16
		bolt.height = 3.2
		bolt.radial_segments = 8
		var beam := _mk(bolt, _mat("bolt", Color(0.70, 0.88, 1.0), 2.6))
		beam.rotation.x = PI * 0.5
		root.add_child(beam)
		var l := OmniLight3D.new()
		l.light_color = Color.html(Data.PW.bolt.col)
		l.light_energy = 1.6
		l.omni_range = 6.0
		l.shadow_enabled = false
		root.add_child(l)
		var halo := glow_quad(glow_material(Color(0.55, 0.8, 1.0), 1.8), 1.9)
		halo.set_meta("decorative", true)
		root.add_child(halo)
		root.add_child(_trail(Color(0.6, 0.85, 1.0), 0.13, 6.0))
	return root


func _make_mine(_m: Dictionary) -> Node3D:
	var root := Node3D.new()
	add_child(root)
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.55
	cyl.bottom_radius = 0.7
	cyl.height = 0.35
	root.add_child(_mk(cyl, _mat("mine", Color(0.25, 0.26, 0.3), 0.3)))
	var dot := SphereMesh.new()
	dot.radius = 0.14
	dot.height = 0.28
	var d := _mk(dot, _mat("mine_dot", Color.html(Data.PW.mine.col), 3.5))
	d.position.y = 0.22
	d.name = "dot"
	# The warning light blinks with its own halo once the mine is armed.
	var halo := glow_quad(glow_material(Color.html(Data.PW.mine.col), 1.8), 1.3)
	halo.set_meta("decorative", true)
	d.add_child(halo)
	root.add_child(d)
	# A dark puck on dark asphalt is easy to miss: once armed, a ring pulses
	# out over the ground around it.
	var ring := TorusMesh.new()
	ring.inner_radius = 0.9
	ring.outer_radius = 1.0
	ring.rings = 24
	ring.ring_segments = 4
	var warn := _mk(ring, _mat("mine_ring", Color.html(Data.PW.mine.col), 2.2, 0.75))
	warn.name = "warn"
	warn.position.y = -0.15
	root.add_child(warn)
	return root


## Points mode's oil: a glossy black slick inside a pulsing violet rim, so it
## reads as a hazard and not as a hole in the paving.
func _make_oil() -> Node3D:
	var root := Node3D.new()
	add_child(root)
	var disc := CylinderMesh.new()
	disc.top_radius = 3.0
	disc.bottom_radius = 3.0
	disc.height = 0.02
	disc.radial_segments = 24
	disc.rings = 1
	if not _mats.has("oil"):
		var slick := StandardMaterial3D.new()
		slick.albedo_color = Color(0.03, 0.025, 0.05)
		slick.metallic = 0.85
		slick.roughness = 0.08
		_mats["oil"] = slick
	root.add_child(_mk(disc, _mats["oil"]))
	var torus := TorusMesh.new()
	torus.inner_radius = 0.93
	torus.outer_radius = 1.0
	torus.rings = 32
	torus.ring_segments = 4
	var ring := _mk(torus, _mat("oil_ring", Data.pw_col("oil"), 2.0, 0.8))
	ring.name = "ring"
	ring.position.y = 0.03
	ring.scale = Vector3(3.05, 0.3, 3.05)
	root.add_child(ring)
	return root


## One wreck's fire: a burst of wreckage, then flames and a smoke column
## that ride with the car until it is back in play. Built once, reused.
func _make_wreck() -> Dictionary:
	var root := Node3D.new()
	root.visible = false
	add_child(root)
	var smoke := GPUParticles3D.new()
	smoke.amount = 24
	smoke.lifetime = WRECK_SMOKE_LIFETIME
	smoke.local_coords = false
	smoke.fixed_fps = 30
	smoke.interpolate = true
	smoke.emitting = false
	smoke.position.y = 0.8
	smoke.visibility_aabb = AABB(Vector3(-8, -2, -8), Vector3(16, 14, 16))
	smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var puff := QuadMesh.new()
	puff.size = Vector2.ONE * 1.6
	var puff_mat := StandardMaterial3D.new()
	puff_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	puff_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	puff_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	puff_mat.vertex_color_use_as_albedo = true
	puff_mat.albedo_texture = DrivingParticles._smoke_texture()
	puff.material = puff_mat
	smoke.draw_pass_1 = puff
	var rise := ParticleProcessMaterial.new()
	rise.direction = Vector3.UP
	rise.spread = 14.0
	rise.initial_velocity_min = 2.0
	rise.initial_velocity_max = 4.0
	rise.gravity = Vector3(0.0, 1.2, 0.0)
	rise.damping_min = 0.6
	rise.damping_max = 1.2
	rise.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	rise.emission_box_extents = Vector3(0.5, 0.15, 0.9)
	rise.angle_min = -180.0
	rise.angle_max = 180.0
	rise.scale_min = 0.8
	rise.scale_max = 1.3
	var grow := CurveTexture.new()
	grow.curve = Curve.new()
	grow.curve.add_point(Vector2(0.0, 0.45))
	grow.curve.add_point(Vector2(1.0, 1.0))
	rise.scale_curve = grow
	var soot := Gradient.new()
	soot.set_color(0, Color(0.07, 0.065, 0.06, 0.0))
	soot.set_color(1, Color(0.32, 0.31, 0.3, 0.0))
	soot.add_point(0.1, Color(0.08, 0.075, 0.07, 0.78))
	soot.add_point(0.6, Color(0.2, 0.19, 0.18, 0.45))
	var soot_ramp := GradientTexture1D.new()
	soot_ramp.gradient = soot
	rise.color_ramp = soot_ramp
	smoke.process_material = rise
	root.add_child(smoke)
	var fire := GPUParticles3D.new()
	fire.amount = 16
	fire.lifetime = 0.55
	fire.local_coords = false
	fire.fixed_fps = 30
	fire.interpolate = true
	fire.emitting = false
	fire.position.y = 0.75
	fire.visibility_aabb = AABB(Vector3(-4, -2, -4), Vector3(8, 8, 8))
	fire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var flame := QuadMesh.new()
	flame.size = Vector2.ONE * 0.95
	var flame_mat := glow_material(Color.WHITE, 1.0)
	flame_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	flame_mat.vertex_color_use_as_albedo = true
	flame.material = flame_mat
	fire.draw_pass_1 = flame
	var lick := ParticleProcessMaterial.new()
	lick.direction = Vector3.UP
	lick.spread = 18.0
	lick.initial_velocity_min = 1.2
	lick.initial_velocity_max = 2.6
	lick.gravity = Vector3(0.0, 2.0, 0.0)
	lick.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	lick.emission_box_extents = Vector3(0.45, 0.1, 0.8)
	lick.scale_min = 0.6
	lick.scale_max = 1.2
	var burn := Gradient.new()
	burn.set_color(0, Color(3.0, 2.3, 0.9, 0.0))
	burn.set_color(1, Color(0.6, 0.08, 0.02, 0.0))
	burn.add_point(0.12, Color(3.0, 2.0, 0.7, 0.95))
	burn.add_point(0.5, Color(2.4, 0.75, 0.15, 0.7))
	var burn_ramp := GradientTexture1D.new()
	burn_ramp.gradient = burn
	lick.color_ramp = burn_ramp
	fire.process_material = lick
	root.add_child(fire)
	var debris := CPUParticles3D.new()
	debris.emitting = false
	debris.one_shot = true
	debris.explosiveness = 1.0
	debris.amount = 14
	debris.lifetime = 0.95
	debris.position.y = 0.7
	var chunk := BoxMesh.new()
	chunk.size = Vector3(0.24, 0.07, 0.32)
	if not _mats.has("wreckage"):
		var metal := StandardMaterial3D.new()
		metal.albedo_color = Color(0.09, 0.09, 0.1)
		metal.metallic = 0.6
		metal.roughness = 0.5
		_mats["wreckage"] = metal
	chunk.material = _mats["wreckage"]
	debris.mesh = chunk
	debris.direction = Vector3.UP
	debris.spread = 70.0
	debris.initial_velocity_min = 5.0
	debris.initial_velocity_max = 11.0
	debris.gravity = Vector3(0.0, -18.0, 0.0)
	debris.angle_min = -180.0
	debris.angle_max = 180.0
	debris.angular_velocity_min = -540.0
	debris.angular_velocity_max = 540.0
	debris.particle_flag_rotate_y = true
	debris.scale_amount_min = 0.6
	debris.scale_amount_max = 1.4
	debris.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(debris)
	return {"root": root, "smoke": smoke, "fire": fire, "debris": debris, "target": null, "t": 0.0, "tail": 0.0, "active": false}


## A takedown: a fireball, wreckage thrown out, then fire and smoke that
## ride with `target` (the wrecked car's visual) for `seconds`.
func wreck(target: Node3D, seconds: float = 2.4) -> void:
	if _wreck_pool.is_empty() or target == null or not target.is_inside_tree():
		return
	var unit: Dictionary = _wreck_pool[_wreck_next % _wreck_pool.size()]
	_wreck_next = (_wreck_next + 1) % _wreck_pool.size()
	var at := target.global_position
	boom(at + Vector3.UP * 0.9, WRECK_FIRE, 3.2, 0.6)
	var root: Node3D = unit.root
	root.global_position = at
	root.visible = true
	unit.target = target
	unit.t = seconds
	unit.tail = WRECK_SMOKE_LIFETIME
	unit.active = true
	for key in ["smoke", "fire"]:
		var emitter: GPUParticles3D = unit[key]
		emitter.restart()
		emitter.emitting = true
	var debris: CPUParticles3D = unit.debris
	debris.restart()
	debris.emitting = true


func _animate_wrecks(dt: float) -> void:
	for unit: Dictionary in _wreck_pool:
		if not unit.active:
			continue
		var root: Node3D = unit.root
		var target: Variant = unit.target
		if is_instance_valid(target) and (target as Node3D).is_inside_tree():
			root.global_position = (target as Node3D).global_position
		unit.t = float(unit.t) - dt
		if float(unit.t) > 0.0:
			continue
		var smoke: GPUParticles3D = unit.smoke
		if smoke.emitting:
			smoke.emitting = false
			(unit.fire as GPUParticles3D).emitting = false
		unit.tail = float(unit.tail) - dt
		if float(unit.tail) <= 0.0:
			unit.active = false
			unit.target = null
			root.hide()


func _make_dome() -> Node3D:
	var root := Node3D.new()
	add_child(root)
	var sph := SphereMesh.new()
	sph.radius = 1.0
	sph.height = 2.0
	var mi := _mk(sph, _mat("dome", Color.html(Data.PW.shock.col), 1.2, 0.22))
	mi.name = "shell"
	(mi.material_override as StandardMaterial3D).blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	root.add_child(mi)
	var ring := TorusMesh.new()
	ring.inner_radius = 0.95
	ring.outer_radius = 1.05
	var r := _mk(ring, _mat("dome_ring", Color.html(Data.PW.shock.col), 3.0))
	r.position.y = 0.1
	r.name = "ring"
	root.add_child(r)
	return root


func powerup_used(c: CarState, kind: String, back: bool) -> void:
	# Small, short-lived energy geometry; the established projectile, shield,
	# nitro and mine visuals continue to show the ability after activation.
	if not Data.PW.has(kind) or get_tree() == null or _ring_pool.is_empty() or int(Quality.p.fx_ring_limit) <= 0:
		return
	var color := Color.html(Data.PW[kind].col)
	# Reuse the oldest ring when every pooled one is still animating.
	var slot: Dictionary = _ring_pool[_ring_next % int(Quality.p.fx_ring_limit)]
	_ring_next = (_ring_next + 1) % int(Quality.p.fx_ring_limit)
	var root: Node3D = slot.root
	var node: MeshInstance3D = slot.node
	var material: StandardMaterial3D = slot.mat
	root.transform = Transform3D.IDENTITY
	node.transform = Transform3D.IDENTITY
	root.position = _wpos(track.geo(c.s, c.via), c.d, 0.35)
	var tan := track.tangent(track.geo(c.s, c.via))
	if tan.length_squared() > 0.001:
		root.look_at(root.position + tan, Vector3.UP)
	material.albedo_color = Color(color.r * 2.0, color.g * 2.0, color.b * 2.0, 0.8)
	var halo: MeshInstance3D = slot.halo
	_tint(halo, color, 2.0, 1.0)
	halo.scale = Vector3.ONE * 1.5
	var stretch := Vector3.ONE
	var duration := 0.4
	match kind:
		"eagle":
			node.rotation.x = PI * 0.5
			stretch = Vector3(1.4, 1.4, 1.4)
		"bolt":
			node.rotation.x = PI * 0.5
			stretch = Vector3(0.7, 0.7, 0.7)
			duration = 0.22
		"barge": stretch = Vector3(4.0, 1.0, 4.0)
		"mine":
			root.position -= tan * (4.0 if back else -4.0)
			stretch = Vector3(1.5, 1.0, 1.5)
		"shock": stretch = Vector3(3.0, 1.0, 3.0)
		"nitro":
			root.position -= tan * 2.0
			node.rotation.x = PI * 0.5
			stretch = Vector3(1.0, 1.0, 2.0)
		"shield": stretch = Vector3(1.8, 1.8, 1.8)
		"repair":
			root.position.y += 0.8
			stretch = Vector3(1.6, 1.0, 1.6)
	root.visible = true
	slot.active = true
	# The chase camera sits right behind the player: a 5 m halo round their
	# own car washed it in colour on every shot. Rivals keep it.
	slot.quiet = race != null and c == race.player
	slot.elapsed = 0.0
	slot.duration = duration
	slot.stretch = stretch
	slot.from = root.position
	slot.to = root.position
	if kind == "repair":
		slot.to += Vector3.UP * 1.5
	elif kind in ["eagle", "bolt", "nitro"]:
		slot.to += tan * (-3.0 if back else 3.0)
	_animate_ring(slot, 0.0)


## A pickup taken at `pos`: a ring in its colour flashes out over the ground.
func pickup_burst(pos: Vector3, color: Color) -> void:
	if _ring_pool.is_empty() or int(Quality.p.fx_ring_limit) <= 0:
		return
	var slot: Dictionary = _ring_pool[_ring_next % int(Quality.p.fx_ring_limit)]
	_ring_next = (_ring_next + 1) % int(Quality.p.fx_ring_limit)
	var root: Node3D = slot.root
	var node: MeshInstance3D = slot.node
	root.transform = Transform3D.IDENTITY
	node.transform = Transform3D.IDENTITY
	root.position = pos + Vector3.UP * 0.4
	(slot.mat as StandardMaterial3D).albedo_color = Color(color.r * 2.0, color.g * 2.0, color.b * 2.0, 0.8)
	_tint(slot.halo, color, 2.0 * _halo_gain, 1.0)
	root.visible = true
	slot.active = true
	slot.elapsed = 0.0
	slot.quiet = false
	slot.duration = 0.35
	slot.stretch = Vector3(2.6, 1.0, 2.6)
	slot.from = root.position
	slot.to = root.position + Vector3.UP * 1.2
	_animate_ring(slot, 0.0)


func _animate_ring(slot: Dictionary, dt: float) -> void:
	slot.elapsed += dt
	var k := clampf(float(slot.elapsed) / float(slot.duration), 0.0, 1.0)
	var eased := 1.0 - pow(1.0 - k, 3.0)
	(slot.node as Node3D).scale = Vector3.ONE * 0.35 + ((slot.stretch as Vector3) - Vector3.ONE * 0.35) * eased
	(slot.mat as StandardMaterial3D).albedo_color.a = 0.8 * (1.0 - k)
	(slot.root as Node3D).position = (slot.from as Vector3).lerp(slot.to, eased)
	(slot.halo as Node3D).scale = Vector3.ONE * lerpf(1.5, 5.5, eased)
	_set_alpha(slot.halo, 0.0 if bool(slot.get("quiet", false)) else 1.0 - k)
	slot.active = k < 1.0
	(slot.root as Node3D).visible = bool(slot.active) and int(slot.index) < int(Quality.p.fx_ring_limit)


func boom(pos: Vector3, col: Color, r: float = 3.0, ttl: float = 0.45) -> void:
	if _flash_pool.is_empty():
		return
	# Reuse the oldest flash when every pooled one is still fading.
	var unit: Dictionary = _flash_pool[_flash_next % int(Quality.p.fx_flash_limit)]
	_flash_next = (_flash_next + 1) % int(Quality.p.fx_flash_limit)
	for i in range(_flashes.size() - 1, -1, -1):
		if _flashes[i].unit == unit:
			_flashes.remove_at(i)
	_tint(unit.core, col.lerp(Color.WHITE, 0.55), 2.2, 0.8)
	_tint(unit.halo, col, 2.0 * _halo_gain, 1.0)
	_tint(unit.ring, col, 2.5, 0.9)
	var light: OmniLight3D = unit.light
	light.light_color = col
	light.omni_range = r * 3.0
	var sparks: CPUParticles3D = unit.sparks
	sparks.color = col.lerp(Color.WHITE, 0.3)
	var root: Node3D = unit.root
	root.position = pos
	root.visible = true
	if bool(Quality.p.fx_sparks):
		sparks.restart()
	sparks.emitting = bool(Quality.p.fx_sparks)
	var flash := {"unit": unit, "t": 0.0, "ttl": ttl, "r": r}
	_flashes.append(flash)


func _animate_flash(f: Dictionary) -> void:
	var unit: Dictionary = f.unit
	var k := clampf(float(f.t) / float(f.ttl), 0.0, 1.0)
	var grow := 1.0 - (1.0 - k) * (1.0 - k)
	var fade := (1.0 - k) * (1.0 - k)
	var r := float(f.r)
	var core: MeshInstance3D = unit.core
	core.scale = Vector3.ONE * (0.3 + r * 0.8 * grow)
	_set_alpha(core, 0.8 * fade)
	var halo: MeshInstance3D = unit.halo
	halo.scale = Vector3.ONE * r * (1.4 + 2.2 * grow) * (BLOOMLESS_SPREAD if bloomless else 1.0)
	_set_alpha(halo, fade)
	halo.visible = bool(Quality.p.fx_extras)
	var ring: MeshInstance3D = unit.ring
	var spread := 0.6 + r * 2.4 * grow
	ring.scale = Vector3(spread, 0.25, spread)
	_set_alpha(ring, 0.9 * (1.0 - k))
	ring.visible = bool(Quality.p.fx_extras)
	var light: OmniLight3D = unit.light
	light.visible = k < 1.0 and _lights_left > 0 and (unit.root as Node3D).position.distance_squared_to(_focus) < 70.0 * 70.0
	light.light_energy = 6.0 * (1.0 - k) if light.visible else 0.0
	if light.visible:
		_lights_left -= 1
	if not bool(Quality.p.fx_sparks):
		(unit.sparks as CPUParticles3D).emitting = false


## Tapered additive streak behind a projectile, whose root faces -Z.
func _trail(col: Color, radius: float, length: float) -> MeshInstance3D:
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = radius
	cone.height = length
	cone.radial_segments = 6
	cone.cap_top = false
	cone.cap_bottom = false
	var streak := _mk(cone, add_material(col, 1.6, 0.45))
	streak.set_meta("decorative", true)
	streak.rotation.x = PI * 0.5
	streak.position.z = length * 0.5 + 0.8
	return streak


func _wpos(s: float, d: float, y: float) -> Vector3:
	var p := track.pos(s, d)
	p.y += y
	return p


const REAR_SIDES: Array[int] = [-1, 1]
## Rivals this close to the camera leave marks too (not on Low).
const RIVAL_SKID_DISTANCE := 60.0
## Seconds between re-fading every mark by its age.
const SKID_FADE_STEP := 0.25
var _rival_skid_previous := {}   # car id -> {side: last tyre point}
var _skid_fade_clock := 0.0


func _update_skids(dt: float) -> void:
	_skid_marks(race.player, _skid_car, _skid_previous, dt)
	var rivals := bool(Quality.p.fx_extras)
	for c: CarState in race.cars:
		if c == race.player:
			continue
		var visual: CarVisual = _driving_visuals.get(c)
		var near := rivals and is_instance_valid(visual) and visual.global_position.distance_squared_to(_focus) < RIVAL_SKID_DISTANCE * RIVAL_SKID_DISTANCE
		if not near:
			_rival_skid_previous.erase(c.id)
			continue
		if not _rival_skid_previous.has(c.id):
			_rival_skid_previous[c.id] = {}
		_skid_marks(c, visual, _rival_skid_previous[c.id], dt)
	_skid_fade_clock += dt
	if _skid_fade_clock >= SKID_FADE_STEP:
		_skid_fade_clock = 0.0
		for i in _skid_count:
			var age := posmod(_skid_next - 1 - i, MAX_SKIDS)
			_skids.set_instance_color(i, Color(1.0, 1.0, 1.0, 1.0 - 0.85 * float(age) / float(MAX_SKIDS)))


## Rear-tyre marks of car `c` while it drifts or brakes hard. `previous`
## keeps each tyre's last point (side -1 left, 1 right) between frames.
func _skid_marks(c: CarState, visual: CarVisual, previous_points: Dictionary, dt: float) -> void:
	if c == null or c.wreck_t > 0.0 or c.hop > 0.15 or absf(c.v) <= 10.0 or not (c.drift > 0.25 or c.braking):
		previous_points.clear()
		return
	var gs := track.geo(c.s, c.via)
	var road := track.pos(gs, c.d)
	var tangent := track.tangent(gs)
	var flat := Vector3(tangent.x, 0.0, tangent.z).normalized()
	var normal := track.normal(gs)
	for side: int in REAR_SIDES:
		var wheel_name := "wheel_rl" if side < 0 else "wheel_rr"
		var pos: Vector3
		if is_instance_valid(visual) and visual.wheels.has(wheel_name):
			# The wheel mesh pivot follows the rendered car, including heading/yaw.
			pos = (visual.wheels[wheel_name] as Node3D).global_position
		else:
			# Tests and callers without a visual use the same approximate rear axle.
			var forward := flat * cos(c.yaw) + normal * sin(c.yaw)
			var right := normal * cos(c.yaw) - flat * sin(c.yaw)
			pos = road - forward * float(c.def.size.z) * 0.33 + right * float(side) * float(c.def.size.x) * 0.36
		pos.y = road.y + (pos - road).dot(flat) * tangent.y + 0.045
		if previous_points.has(side):
			var previous: Vector3 = previous_points[side]
			var delta := pos - previous
			var length := delta.length()
			# Break after a teleport or long stall rather than drawing across the map.
			if length >= 0.3 and length <= maxf(3.0, absf(c.v) * dt * 2.5 + 1.0):
				var basis := Basis.looking_at(-delta.normalized(), Vector3.UP) * Basis.from_scale(Vector3(1.0, 1.0, length))
				_skids.set_instance_transform(_skid_next, Transform3D(basis, (previous + pos) * 0.5))
				_skids.set_instance_color(_skid_next, Color.WHITE)
				_skid_next = (_skid_next + 1) % MAX_SKIDS
				_skid_count = mini(_skid_count + 1, MAX_SKIDS)
				_skids.visible_instance_count = _skid_count
			elif length < 0.3:
				continue
		previous_points[side] = pos


func _reset_visuals() -> void:
	if driving != null:
		driving.reset()
	for id in _nodes:
		_release(_node_key[id], _nodes[id])
	_nodes.clear()
	_node_key.clear()
	_flashes.clear()
	for unit: Dictionary in _flash_pool:
		(unit.root as Node3D).hide()
		(unit.sparks as CPUParticles3D).emitting = false
	for slot: Dictionary in _ring_pool:
		slot.active = false
		(slot.root as Node3D).hide()
	for unit: Dictionary in _wreck_pool:
		unit.active = false
		unit.target = null
		(unit.smoke as GPUParticles3D).emitting = false
		(unit.fire as GPUParticles3D).emitting = false
		(unit.debris as CPUParticles3D).emitting = false
		(unit.root as Node3D).hide()
	world_units = []
	_skid_previous.clear()
	_rival_skid_previous.clear()
	_skid_count = 0
	_skid_next = 0
	if _skids != null:
		_skids.visible_instance_count = 0


func snapshot() -> Dictionary:
	return {"capacities": _caps.duplicate(), "allocated_units": _allocated_units,
		"driving_emitters": driving.snapshot() if driving != null else {},
		"active_units": _nodes.size(), "peak_active": _peak_active,
		"saturated_frames": _saturated_frames, "overflow_samples": _overflow_samples,
		"flash_limit": Quality.p.fx_flash_limit, "light_limit": Quality.p.fx_light_limit}


## Which units keep a pooled node when there are more than the pool holds:
## anything homing on the player first, then the nearest to the camera.
func _priority(a: Dictionary, b: Dictionary) -> bool:
	var a_threat := bool(a.get("threat", false))
	var b_threat := bool(b.get("threat", false))
	if a_threat != b_threat:
		return a_threat
	var da := (a.pos as Vector3).distance_squared_to(_focus)
	var db := (b.pos as Vector3).distance_squared_to(_focus)
	return int(a.id) < int(b.id) if is_equal_approx(da, db) else da < db


func _unit_budget(n: Node, extras: bool, lit: bool) -> void:
	for child in n.get_children():
		if child.has_meta("decorative"):
			(child as Node3D).visible = extras
		if child is Light3D:
			(child as Light3D).visible = lit
		if child.get_child_count() > 0:
			_unit_budget(child, extras, lit)


func _process(dt: float) -> void:
	if not _pools_ready:
		return
	_t += dt
	var cam := get_viewport().get_camera_3d()
	if race != null:
		_update_skids(dt)
		_focus = cam.global_position if cam != null else (track.pos(race.player.s, race.player.d) if race.player != null else Vector3.ZERO)
		driving.update(race.cars, _driving_visuals, _focus, dt, race.started and (race.player == null or not race.player.finished), race.wet)
	elif cam != null:
		_focus = cam.global_position
	_lights_left = int(Quality.p.fx_light_limit)
	for i in range(_flashes.size() - 1, -1, -1):
		var f: Dictionary = _flashes[i]
		f.t += dt
		if int(f.unit.index) >= int(Quality.p.fx_flash_limit) or float(f.t) >= float(f.ttl) + FLASH_SPARK_TAIL:
			(f.unit.root as Node3D).hide()
			(f.unit.sparks as CPUParticles3D).emitting = false
			_flashes.remove_at(i)
		else:
			_animate_flash(f)
	for slot: Dictionary in _ring_pool:
		if slot.active:
			_animate_ring(slot, dt)
	_animate_wrecks(dt)
	_sync_units(_race_units() if race != null else world_units)


## Shared, never written: what _race_units() returns when nothing flies.
const NO_UNITS: Array = []


## The race's weapons as units to draw. Cars are drawn `alpha` of a tick
## after the previous step (RenderPose); weapons are drawn back along their
## flight by the rest of the tick, so both move together between steps.
func _race_units() -> Array:
	if race.projs.is_empty() and race.mines.is_empty() and race.domes.is_empty():
		return NO_UNITS
	var units: Array = []
	var lag := (1.0 - clampf(alpha, 0.0, 1.0)) * SIM_DT
	var me: CarState = race.player
	for p: Dictionary in race.projs:
		var key := "eagle" if p.kind == "eagle" else "bolt"
		var dir := float(p.dir)
		var s := track.mod_s(float(p.s) - dir * float(p.speed) * lag)
		units.append({"id": p.id, "key": key, "pos": _wpos(s, float(p.d), 0.9 if key == "eagle" else 0.7),
			"fwd": track.tangent(s) * dir, "threat": me != null and p.get("target") == me})
	for m: Dictionary in race.mines:
		var s := float(m.s)
		var height := 0.18
		if float(m.fly) > 0.0 and float(m.fly0) > 0.0:
			var fly := minf(float(m.fly0), float(m.fly) + lag)
			s = track.mod_s(s - float(m.vs) * lag)
			height += sin((1.0 - fly / float(m.fly0)) * PI) * 2.5
		units.append({"id": m.id, "key": "mine", "pos": _wpos(s, float(m.d), height), "armed": float(m.fly) <= 0.0 and float(m.arm) <= 0.0})
	for dm: Dictionary in race.domes:
		units.append({"id": dm.id, "key": "dome", "pos": _wpos(float(dm.s), float(dm.d), 0.0), "warn": float(dm.warn), "r": float(dm.r)})
	return units


## Select before acquiring and reclaim before reuse. Legal inventory bursts
## fit the fixed pools; out-of-spec stress favors nearby/player threats.
func _sync_units(units: Array) -> void:
	# Nothing in flight and nothing drawn: no work, nothing allocated.
	if units.is_empty() and _nodes.is_empty():
		return
	var grouped := {}
	for key in _kinds:
		grouped[key] = []
	for u: Dictionary in units:
		if grouped.has(u.key):
			grouped[u.key].append(u)
	var wanted := {}
	var saturated := false
	for key in _kinds:
		var rows: Array = grouped[key]
		var cap := int(_caps[key])
		if rows.size() > cap:
			saturated = true
			_overflow_samples += rows.size() - cap
			rows.sort_custom(_priority)
		for i in mini(rows.size(), cap):
			wanted[rows[i].id] = rows[i]
	if saturated:
		_saturated_frames += 1
	for id in _nodes.keys():
		if not wanted.has(id) or _node_key[id] != wanted[id].key:
			_release(_node_key[id], _nodes[id])
			_nodes.erase(id)
			_node_key.erase(id)
	for id in wanted:
		var u: Dictionary = wanted[id]
		var key: String = u.key
		var n: Node3D = _nodes.get(id)
		if n == null:
			n = _acquire(key)
			if n == null:
				continue
			_nodes[id] = n
			_node_key[id] = key
		n.position = u.pos
		var distance := n.position.distance_squared_to(_focus)
		n.visible = distance <= CORE_DISTANCE * CORE_DISTANCE or bool(u.get("threat", false))
		var lit := n.visible and _lights_left > 0 and distance < 70.0 * 70.0 and key in ["eagle", "bolt", "cluster"]
		if lit:
			_lights_left -= 1
		# Decorations and lights switch only when the unit's budget changes.
		var budget := (2 if bool(Quality.p.fx_extras) and distance < 100.0 * 100.0 else 0) + (1 if lit else 0)
		if int(_budget_of.get(n, -1)) != budget:
			_budget_of[n] = budget
			_unit_budget(n, budget >= 2, lit)
		var phase := float(int(id) % 7) * 0.13
		match key:
			"bolt", "cluster", "eagle":
				var fwd: Vector3 = u.get("fwd", Vector3.ZERO)
				if fwd.length_squared() > 0.001:
					n.look_at(n.position + fwd, Vector3.UP)
				if key == "eagle":
					(n.get_node(^"Icon") as Sprite3D).rotation.z = sin(_t * 15.0) * 0.15
			"mine":
				n.basis = _tilt(u) * Basis(Vector3.UP, _t * 2.0)
				var armed := bool(u.get("armed", true))
				(n.get_node(^"dot") as Node3D).visible = armed and fmod(_t * 3.0, 1.0) < 0.5
				var warn := n.get_node(^"warn") as Node3D
				warn.visible = armed
				var pulse := 1.3 + 0.9 * fmod(_t * 1.4 + phase, 1.0)
				warn.scale = Vector3(pulse, 0.25, pulse)
			"oil":
				n.basis = _tilt(u)
				var rim := 3.05 + 0.18 * sin(_t * 4.0 + phase * 10.0)
				(n.get_node(^"ring") as Node3D).scale = Vector3(rim, 0.3, rim)
			"dome":
				var radius := maxf(0.1, float(u.get("r", 4.8)))
				n.scale = Vector3.ONE * radius
				var warn_left := float(u.get("warn", 0.0))
				var warning := warn_left > 0.0
				var shell := n.get_node(^"shell") as Node3D
				shell.visible = not warning
				shell.scale = Vector3.ONE * (1.0 + 0.04 * sin(_t * 9.0))
				var ring := n.get_node(^"ring") as Node3D
				ring.position.y = 0.1 / radius
				ring.scale = Vector3.ONE * (0.4 + 0.6 * (1.0 - minf(warn_left, 1.0)) if warning else 1.0)
				ring.visible = not warning or fmod(_t * 6.0, 1.0) < 0.5
	_peak_active = maxi(_peak_active, _nodes.size())


## Ground-hugging units stand on the arena's bank: tilt them with it.
static func _tilt(u: Dictionary) -> Basis:
	var up: Vector3 = u.get("up", Vector3.UP)
	return Basis.IDENTITY if up.is_equal_approx(Vector3.UP) else Basis(Quaternion(Vector3.UP, up.normalized()))
