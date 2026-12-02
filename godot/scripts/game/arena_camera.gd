class_name ArenaCamera
extends Camera3D
## Follow the player's free-world heading and bank height.

var _heading := 0.0
var snap := true
var _kick := CameraKick.new()


func _init() -> void:
	near = 0.3
	far = 900.0
	fov = 66.0


func add_kick(direction: Vector2, amount: float) -> void:
	_kick.add(direction.normalized(), amount, 13.0)


func follow(player: ArenaCar, dt: float, pose: Dictionary = {}) -> void:
	_kick.advance(dt)
	var at := Vector2(float(pose.get("x", player.x)), float(pose.get("z", player.z)))
	var heading := float(pose.get("h", player.h))
	_heading = heading if snap else lerp_angle(_heading, heading, 1.0 - exp(-dt * 4.5))
	snap = false
	var forward := Vector3(-sin(_heading), 0.0, cos(_heading))
	var car := Vector3(at.x, float(pose.get("hop", player.hop)) + Arena.ground(at), at.y)
	var boosting := player.nitro_t > 0.0 or player.ram_t > 0.0
	global_position = car - forward * (8.6 + (1.4 if boosting else 0.0)) + Vector3(_kick.offset.x, 3.5, _kick.offset.y)
	look_at(car + forward * 6.0 + Vector3.UP, Vector3.UP)
	var want := 66.0 + clampf(absf(player.v) / 40.0, 0.0, 1.0) * 10.0 + (8.0 if boosting else 0.0)
	fov = lerpf(fov, want, 1.0 - exp(-dt * 4.0))
