extends RefCounted
## Render between fixed simulation steps without modifying the simulation itself.
## RaceScene.frame_poses() samples each car once a frame; the camera, the car
## visuals and the mirror view all read that one pose. The *_into variants
## write into a dictionary the caller keeps, so a race allocates no pose
## dictionaries per step or per frame.


static func capture(c: CarState) -> Dictionary:
	return capture_into({}, c)


static func capture_into(out: Dictionary, c: CarState) -> Dictionary:
	out.progress = c.progress
	out.s = c.s
	out.d = c.d
	out.yaw = c.yaw
	out.hop = c.hop
	out.wreck_t = c.wreck_t
	out.via = c.via
	return out


static func sample(previous: Dictionary, c: CarState, alpha: float, length: float) -> Dictionary:
	return sample_into({}, previous, c, alpha, length)


static func sample_into(out: Dictionary, previous: Dictionary, c: CarState, alpha: float, length: float) -> Dictionary:
	# Do not draw a path across the track when a car is reset or teleported.
	if previous.is_empty():
		return capture_into(out, c)
	var progress: float = previous.progress
	var d: float = previous.d
	var wreck_t: float = previous.wreck_t
	if (wreck_t > 0.0 and c.wreck_t <= 0.0) or absf(c.progress - progress) > 10.0 or absf(c.d - d) > 10.0:
		return capture_into(out, c)
	var a := clampf(alpha, 0.0, 1.0)
	out.s = fposmod(lerpf(progress, c.progress, a), length)
	out.d = lerpf(d, c.d, a)
	out.yaw = lerp_angle(float(previous.yaw), c.yaw, a)
	out.hop = lerpf(float(previous.hop), c.hop, a)
	# The frames agree where a car switches sides round an island.
	out.via = c.via
	return out


## The square's cars (ArenaScene): position, heading, hop and wreck time.
static func capture_world(c: ArenaCar) -> Dictionary:
	return capture_world_into({}, c)


static func capture_world_into(out: Dictionary, c: ArenaCar) -> Dictionary:
	out.x = c.x
	out.z = c.z
	out.h = c.h
	out.hop = c.hop
	out.wreck_t = c.wreck_t
	return out


## Empty tells the caller to use the latest state before the first tick or
## across an arena respawn.
static func sample_world(before: Dictionary, c: ArenaCar, alpha: float) -> Dictionary:
	return sample_world_into({}, before, c, alpha)


static func sample_world_into(out: Dictionary, before: Dictionary, c: ArenaCar, alpha: float) -> Dictionary:
	if before.is_empty() or (float(before.wreck_t) > 0.0 and c.wreck_t <= 0.0) \
			or Vector2(float(before.x), float(before.z)).distance_to(c.at()) > 10.0:
		out.clear()
		return out
	out.x = lerpf(float(before.x), c.x, alpha)
	out.z = lerpf(float(before.z), c.z, alpha)
	out.h = lerp_angle(float(before.h), c.h, alpha)
	out.hop = lerpf(float(before.hop), c.hop, alpha)
	return out
