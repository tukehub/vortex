class_name CameraKick
extends RefCounted
## The same damped spring in both modes. Callers choose the direction and
## maximum velocity in their own coordinate system.

var offset := Vector2.ZERO
var _velocity := Vector2.ZERO


func add(direction: Vector2, amount: float, limit: float) -> void:
	_velocity = (_velocity + direction * amount * 9.0).limit_length(limit)


func advance(dt: float) -> void:
	_velocity += (-offset * 150.0 - _velocity * 9.0) * dt
	offset += _velocity * dt
