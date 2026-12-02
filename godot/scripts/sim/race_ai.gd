class_name RaceAI
extends RefCounted
## The bots' driving and weapon use: target speed and line from the road
## ahead (re-planned every Race.PLAN_INTERVAL), pickups, hazards and
## overtakes, then when to fire what. Stateless: each bot's plan lives in
## its CarState.ai and the seeded generator in the Race, so the lockstep
## state and its hash are the Race's as before.


static func ai_drive(race: Race, c: CarState, dt: float) -> void:
	var ai := c.ai
	var T := race.track
	ai.plan_t -= dt
	ai.t -= dt
	if ai.plan_t <= 0.0:
		ai.plan_t = Race.PLAN_INTERVAL
		if race.time <= dt * 1.5:
			# Every bot plans on the first tick, then each keeps its own
			# phase of the 0.1 s cadence (by car id): the look-ahead scans
			# fall on different ticks instead of all on one. Same rate, same
			# plan; seeded and identical on every peer.
			ai.plan_t += float(c.id % Race.PLAN_PHASES) * dt
		var a_lat: float = c.def.grip * 22.0 * 0.93 * (0.93 if race.wet else 1.0)
		var v_t: float = c.def.vmax * c.vmax_mul * (1.3 if c.nitro_t > 0.0 else 1.0) * (0.55 if c.stun_t > 0.0 else 1.0)
		# The slowest bend within 240 m sets the target speed. No bend ahead
		# is sharper than `sharpest` (RaceTrack.curv_bound), so where even it
		# could not pull the target below what it is, the scan is skipped,
		# and it stops as soon as the bends left cannot either. Same answer.
		var sharpest := T.curv_bound(c.s, 240.0)
		if sharpest >= 1e-4:
			var floor_v2 := a_lat / sharpest * Race.NO_LOWER
			var x := 0.0
			while x <= 240.0 and sqrt(floor_v2 + 2.0 * 19.0 * x) * Race.NO_LOWER < v_t:
				var k := absf(T.curv(c.s + x))
				if k >= 1e-4:
					var vc := sqrt(a_lat / k)
					var allow := sqrt(vc * vc + 2.0 * 19.0 * x)
					if allow < v_t:
						v_t = allow
				x += 6.0
		ai.v_t = v_t
		var ka := 0.0
		for xx: float in Race.LINE_LOOK:
			ka += T.curv(c.s + xx)
		ka /= 5.0
		var d_t := clampf(ka * 900.0, -1.0, 1.0) * (race.hw - 3.5) * ai.line_amt + ai.lane_bias
		if c.slots.size() < 3:
			var bp = null
			var bd := 80.0
			var lap := T.L
			var cs := c.s
			for p: Dictionary in race.pickups:
				if not p.alive:
					continue
				# RaceTrack.wrap_s(p.s - c.s), inline.
				var ds := fmod(float(p.s) - cs, lap)
				if ds > lap * 0.5:
					ds -= lap
				elif ds < -lap * 0.5:
					ds += lap
				if ds > 8.0 and ds < bd:
					bd = ds
					bp = p
			if bp != null:
				d_t = bp.d
		for m in race.mines:
			if m.fly <= 0.0:
				d_t = _avoid(race, c, d_t, m.s, m.d, 3.0)
		for dm in race.domes:
			d_t = _avoid(race, c, d_t, dm.s, dm.d, dm.r + 0.5)
		for o in race.cars:
			if o == c or o.wreck_t > 0.0:
				continue
			var ds := T.wrap_s(o.s - c.s)
			if ds > 0.0 and ds < 24.0 and absf(o.d - c.d) < 2.6 and c.v > o.v + 0.5:
				d_t = o.d + (-3.6 if o.d > 0.0 else 3.6)
		# Bots keep to their own side of a roundabout; the other way round is
		# the driver's choice.
		var middle := T.crossing_join_ahead(c.s, 120.0) if c.via == 0 else 0.0
		if middle < 0.0:
			d_t = maxf(d_t, middle + 2.4)
		elif middle > 0.0:
			d_t = minf(d_t, middle - 2.4)
		var gs := T.geo(c.s, c.via)
		ai.d_t = clampf(d_t, -T.edge_left(gs) + 1.7, T.edge_right(gs) - 1.7)
		# A sprint ends at the line: past it, pull up.
		if race.track.sprint and c.finished:
			ai.v_t = 0.0
	c.ctrl.gas = c.v < ai.v_t - 0.5
	c.ctrl.brake = c.v > ai.v_t + 3.0
	var v := maxf(c.v, 3.0)
	var k := T.curv(T.geo(c.s, c.via))
	var lk := maxf(10.0, v * 0.6)
	var yaw_des := atan2(ai.d_t - c.d, lk)
	var dsdt := c.v * cos(c.yaw) / maxf(0.8, 1.0 - k * c.d)
	var c_max := minf(0.12, c.def.grip * 22.0 * (0.93 if race.wet else 1.0) / (v * v))
	var c_need := ((yaw_des - c.yaw) / 0.3 + k * dsdt + Race.BOT_ASSIST * c.yaw * minf(1.0, v / 10.0)) / v
	c.ctrl.steer = clampf(c_need / c_max, -1.0, 1.0)
	if ai.t <= 0.0:
		ai.t = (0.35 + race.rng.randf() * 0.6) * race.diff.react * ai.react
		if not c.finished and not race.tutorial:
			ai_weapons(race, c)


static func _avoid(race: Race, c: CarState, d_t: float, hs: float, hd: float, rad: float) -> float:
	var ds := race.track.wrap_s(hs - c.s)
	if ds > 0.0 and ds < 70.0 and absf(hd - d_t) < rad:
		return hd + (-rad - 1.0 if hd > 0.0 else rad + 1.0)
	return d_t


static func ai_weapons(race: Race, c: CarState) -> void:
	if c.skill_charge >= 1.0 and c.nitro_t <= 0.1 and c.v > 18.0 and absf(race.track.curv(c.s + 40.0)) < 1.0 / 160.0 and CombatRules.phase_reason(race.started, c.finished, c).is_empty():
		race.use_skill_boost(c)
	if c.slots.is_empty() or not race.started:
		return
	var it: Dictionary = c.slots[0]
	var T := race.track
	var r := race.rng.randf()
	var aim: float = race.diff.aim
	var ahead := race.car_ahead(c, 260.0)
	var behind := race.car_behind(c, 80.0)
	var fire := false
	var back := false
	match it.type:
		"eagle":
			if ahead != null and r < 0.75 * aim:
				fire = true
			elif behind != null and c.progress - behind.progress < 45.0 and r < 0.3:
				fire = true
				back = true
		"bolt":
			if ahead != null and ahead.progress - c.progress < 60.0 and absf(ahead.d - c.d) < 3.2 and r < 0.9 * aim:
				fire = true
			elif behind != null and c.progress - behind.progress < 35.0 and absf(behind.d - c.d) < 3.0 and r < 0.4:
				fire = true
				back = true
			# Shoot down an eagle that is about to arrive; better aim, more often.
			var threat := race.incoming_threat(c)
			if not fire and not threat.is_empty() and float(threat.eta) < 2.0 and not bool(threat.shielded) and r < 0.85 * aim:
				fire = true
				back = bool(threat.behind)
		"barge":
			var n := 0
			for o in race.cars:
				if o == c or o.finished:
					continue
				if Vector2(T.wrap_s(o.s - c.s), o.d - c.d).length() < 11.0:
					n += 1
			if n > 0 and r < 0.9:
				fire = true
		"mine":
			if behind != null and c.progress - behind.progress < 45.0 and r < 0.7:
				fire = true
				back = true
			elif r < 0.06:
				fire = true
				back = true
		"shock":
			var lead := race.leader()
			if lead != null and lead != c and lead.progress - c.progress > 40.0 and r < 0.6:
				fire = true
		"nitro":
			# Straight for 140 m: certain without a scan when no bend there
			# can be as sharp as the limit.
			var straight := true
			if T.curv_bound(c.s, 140.0) > 1.0 / 160.0:
				var x := 0.0
				while x <= 140.0:
					if absf(T.curv(c.s + x)) > 1.0 / 160.0:
						straight = false
						break
					x += 10.0
			if straight and c.v > c.def.vmax * 0.55 and r < 0.8:
				fire = true
		"shield":
			var threat := false
			for p in race.projs:
				if p.target == c or (p.owner != c and absf(T.wrap_s(p.s - c.s)) < 30.0):
					threat = true
			if threat or (c.health < c.max_hp * 0.5 and r < 0.25) or r < 0.04:
				fire = true
		"repair":
			if c.health < c.max_hp * 0.45:
				fire = true
	if fire:
		race.use_item(c, back)
	elif c.slots.size() >= 2 and r > 0.9:
		c.slots.push_back(c.slots.pop_front())
