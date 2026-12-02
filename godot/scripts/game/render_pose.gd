extends RefCounted
## Render between fixed simulation steps without modifying the simulation itself.
## RaceScene.frame_poses() samples each car once a frame; the camera, the car
## visuals and the mirror view all read that one pose.


static func capture(c: CarState) -> Dictionary:
	return {"progress": c.progress, "s": c.s, "d": c.d, "yaw": c.yaw,
		"hop": c.hop, "wreck_t": c.wreck_t, "via": c.via}


static func sample(previous: Dictionary, c: CarState, alpha: float, length: float) -> Dictionary:
	# Do not draw a path across the track when a car is reset or teleported.
	if previous.is_empty():
		return capture(c)
	var progress: float = previous.progress
	var d: float = previous.d
	var wreck_t: float = previous.wreck_t
	if (wreck_t > 0.0 and c.wreck_t <= 0.0) or absf(c.progress - progress) > 10.0 or absf(c.d - d) > 10.0:
		return capture(c)
	var a := clampf(alpha, 0.0, 1.0)
	return {
		"s": fposmod(lerpf(progress, c.progress, a), length),
		"d": lerpf(d, c.d, a),
		"yaw": lerp_angle(float(previous.yaw), c.yaw, a),
		"hop": lerpf(float(previous.hop), c.hop, a),
		# The frames agree where a car switches sides round an island.
		"via": c.via,
	}


static func capture_world(c: ArenaCar) -> Dictionary:
	return {"x": c.x, "z": c.z, "h": c.h, "hop": c.hop, "wreck_t": c.wreck_t}


## Empty tells the caller to use the latest state before the first tick or
## across an arena respawn.
static func sample_world(before: Dictionary, c: ArenaCar, alpha: float) -> Dictionary:
	if before.is_empty() or (float(before.wreck_t) > 0.0 and c.wreck_t <= 0.0) \
			or Vector2(float(before.x), float(before.z)).distance_to(c.at()) > 10.0:
		return {}
	return {"x": lerpf(float(before.x), c.x, alpha), "z": lerpf(float(before.z), c.z, alpha),
		"h": lerp_angle(float(before.h), c.h, alpha), "hop": lerpf(float(before.hop), c.hop, alpha)}
