class_name WreckPool
extends RefCounted
## Reuses a small set of smoke, fire and debris emitters in both modes.

const SMOKE_LIFETIME := 2.2
const DrivingParticles = preload("res://scripts/game/driving_particles.gd")


class Slot extends RefCounted:
	var root: Node3D
	var smoke: GPUParticles3D
	var fire: GPUParticles3D
	var debris: CPUParticles3D
	var target: Node3D
	var remaining := 0.0
	var tail := 0.0
	var active := false


var slots: Array[Slot] = []
var _next := 0
static var _chunk: BoxMesh


func build(owner: Node3D, capacity: int) -> void:
	for i in capacity:
		slots.append(_make_slot(owner))


func apply_budget() -> void:
	var full := bool(Quality.p.fx_extras)
	for slot in slots:
		slot.smoke.amount_ratio = 1.0 if full else 0.5
		slot.fire.amount_ratio = 1.0 if full else 0.6


func start(target: Node3D, duration: float) -> void:
	var slot := slots[_next]
	_next = (_next + 1) % slots.size()
	slot.root.global_position = target.global_position
	slot.root.show()
	slot.target = target
	slot.remaining = duration
	slot.tail = SMOKE_LIFETIME
	slot.active = true
	slot.smoke.restart()
	slot.smoke.emitting = true
	slot.fire.restart()
	slot.fire.emitting = true
	slot.debris.restart()
	slot.debris.emitting = true


func update(dt: float) -> void:
	for slot in slots:
		if not slot.active:
			continue
		if is_instance_valid(slot.target) and slot.target.is_inside_tree():
			slot.root.global_position = slot.target.global_position
		slot.remaining -= dt
		if slot.remaining > 0.0:
			continue
		if slot.smoke.emitting:
			slot.smoke.emitting = false
			slot.fire.emitting = false
		slot.tail -= dt
		if slot.tail <= 0.0:
			slot.active = false
			slot.target = null
			slot.root.hide()


func reset() -> void:
	for slot in slots:
		slot.active = false
		slot.target = null
		slot.smoke.emitting = false
		slot.fire.emitting = false
		slot.debris.emitting = false
		slot.root.hide()


## One wreck's fire: a burst of wreckage, then flames and a smoke column
## that ride with the car until it is back in play. Built once, reused.
func _make_slot(owner: Node3D) -> Slot:
	var root := Node3D.new()
	root.visible = false
	owner.add_child(root)
	var smoke := GPUParticles3D.new()
	smoke.amount = 24
	smoke.lifetime = SMOKE_LIFETIME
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
	var flame_mat := FxVisual.glow_material(Color.WHITE, 1.0)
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
	debris.mesh = _debris_mesh()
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
	var slot := Slot.new()
	slot.root = root
	slot.smoke = smoke
	slot.fire = fire
	slot.debris = debris
	return slot


static func _debris_mesh() -> BoxMesh:
	if _chunk == null:
		var metal := StandardMaterial3D.new()
		metal.albedo_color = Color(0.09, 0.09, 0.1)
		metal.metallic = 0.6
		metal.roughness = 0.5
		_chunk = BoxMesh.new()
		_chunk.size = Vector3(0.24, 0.07, 0.32)
		_chunk.material = metal
	return _chunk
