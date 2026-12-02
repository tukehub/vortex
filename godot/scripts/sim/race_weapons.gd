class_name RaceWeapons
extends RefCounted
## The race's weapons in flight, one tick at a time: eagles and bolts along
## the lap, mines arming and going off, storm domes. Stateless: everything
## lives in the Race (its projs, mines and domes are part of its state and
## its lockstep hash); Race.step() calls these in this order.


static func update_projs(race: Race, dt: float) -> void:
	var T := race.track
	var i := race.projs.size() - 1
	while i >= 0:
		if i >= race.projs.size():
			i = race.projs.size() - 1
			continue
		var p: Dictionary = race.projs[i]
		var dead := false
		p.life -= dt
		var tgt: CarState = p.target
		if tgt != null and (tgt.finished or tgt.wreck_t > 0.0):
			tgt = null
		if p.kind == "eagle":
			if p.dir > 0.0:
				var want: float = tgt.v + 45.0 if tgt != null else p.speed
				p.speed += clampf(want - p.speed, -40.0 * dt, 70.0 * dt)
				p.speed = maxf(p.speed, 45.0)
			p.s = T.mod_s(p.s + p.dir * p.speed * dt)
			if tgt != null:
				var ds := T.wrap_s(tgt.s - p.s)
				var rate := 24.0 if absf(ds) < 70.0 else 7.0
				p.d += clampf(tgt.d - p.d, -rate * dt, rate * dt)
		else:
			p.s = T.mod_s(p.s + p.dir * p.speed * dt)
			var best: CarState = null
			var bd := 45.0
			for o in race.cars:
				if o == p.owner or o.finished or o.wreck_t > 0.0:
					continue
				var ds: float = T.wrap_s(o.s - p.s) * float(p.dir)
				if ds > 0.0 and ds < bd and absf(o.d - p.d) < 6.0:
					bd = ds
					best = o
			# Counterplay: a bolt fired at an eagle hunting its owner leans
			# hard toward it; shooting it down is the defence against one.
			var prey := eagle_to_intercept(race, p)
			if not prey.is_empty():
				p.d += clampf(float(prey.d) - p.d, -INTERCEPT_STEER * dt, INTERCEPT_STEER * dt)
			elif best != null:
				p.d += clampf(best.d - p.d, -5.0 * dt, 5.0 * dt)
		p.d = clampf(p.d, -race.hw + 1.0, race.hw - 1.0)
		for o in race.cars:
			if o == p.owner or o.finished or o.wreck_t > 0.0:
				continue
			if absf(T.wrap_s(o.s - p.s)) < 3.2 and absf(o.d - p.d) < 2.3:
				# A shot arrives along its flight; the sideways part is where it struck.
				var blow := Vector2(o.d - p.d, 3.2 * float(p.dir)).normalized()
				if p.kind == "eagle":
					race.hit(o, p.owner, "eagle", 34.0, {"spin": true}, blow)
				else:
					race.hit(o, p.owner, "bolt", 11.0, {"slow": 0.86, "push": (1.0 if o.d - p.d >= 0.0 else -1.0) * 3.0}, blow)
				race.emit({"t": "boom", "kind": p.kind, "s": p.s, "d": p.d, "hit_car": o})
				dead = true
				break
		if not dead:
			for j in range(race.mines.size() - 1, -1, -1):
				var m: Dictionary = race.mines[j]
				if m.fly > 0.0:
					continue
				if absf(T.wrap_s(m.s - p.s)) < 2.6 and absf(m.d - p.d) < 2.6:
					race.mines.remove_at(j)
					race.emit({"t": "boom", "kind": "mine", "s": m.s, "d": m.d})
					race.emit({"t": "boom", "kind": p.kind, "s": p.s, "d": p.d})
					dead = true
					break
		if not dead:
			for j in range(race.projs.size() - 1, -1, -1):
				var q: Dictionary = race.projs[j]
				# Dictionary == compares contents; identity is what is meant here.
				if is_same(q, p) or q.dir == p.dir:
					continue
				if absf(T.wrap_s(q.s - p.s)) < 3.5 and absf(q.d - p.d) < 2.6:
					race.emit({"t": "boom", "kind": q.kind, "s": q.s, "d": q.d})
					race.emit({"t": "boom", "kind": p.kind, "s": p.s, "d": p.d})
					for pair in [[p, q], [q, p]]:
						var shot: Dictionary = pair[0]
						var eagle: Dictionary = pair[1]
						if shot.kind == "bolt" and eagle.kind == "eagle" and eagle.target == shot.owner and eagle.owner != shot.owner:
							shot.owner.fans += Race.FANS.intercept
							race.emit({"t": "intercept", "car": shot.owner, "by": eagle.owner, "s": eagle.s, "d": eagle.d})
					race.projs.remove_at(j)
					if j < i:
						i -= 1
					dead = true
					break
		if not dead and p.life <= 0.0:
			dead = true
			race.emit({"t": "fizzle", "kind": p.kind, "s": p.s, "d": p.d})
		if dead:
			for k in range(race.projs.size() - 1, -1, -1):
				if is_same(race.projs[k], p):
					race.projs.remove_at(k)
					break
		i -= 1


const INTERCEPT_STEER := 30.0   # m/s sideways: enough to cross a lane in time
const INTERCEPT_RANGE := 90.0


## The nearest eagle that hunts this bolt's owner and flies toward the bolt.
static func eagle_to_intercept(race: Race, bolt: Dictionary) -> Dictionary:
	var found := {}
	var nearest := INTERCEPT_RANGE
	for q: Dictionary in race.projs:
		if q.kind != "eagle" or q.target != bolt.owner or q.owner == bolt.owner or q.dir == bolt.dir:
			continue
		var ahead: float = race.track.wrap_s(float(q.s) - float(bolt.s)) * float(bolt.dir)
		if ahead > -3.5 and ahead < nearest:
			nearest = ahead
			found = q
	return found


static func update_mines(race: Race, dt: float) -> void:
	var T := race.track
	for i in range(race.mines.size() - 1, -1, -1):
		var m: Dictionary = race.mines[i]
		if m.fly > 0.0:
			m.fly -= dt
			m.s = T.mod_s(m.s + m.vs * dt)
			continue
		m.life -= dt
		m.arm -= dt
		if m.life <= 0.0:
			race.mines.remove_at(i)
			continue
		if m.arm > 0.0:
			continue
		for o in race.cars:
			if (o == m.owner and race.time - m.born < 2.5) or o.finished or o.wreck_t > 0.0:
				continue
			if absf(T.wrap_s(o.s - m.s)) < 2.5 and absf(o.d - m.d) < 2.1:
				race.hit(o, m.owner, "mine", 26.0, {"hop": 7.5, "slow": 0.5, "stun": 1.0}, Vector2(o.d - m.d, -2.5).normalized())
				race.emit({"t": "boom", "kind": "mine", "s": m.s, "d": m.d, "hit_car": o})
				race.mines.remove_at(i)
				break
	if race.mines.size() > 24:
		race.mines.pop_front()


static func update_domes(race: Race, dt: float) -> void:
	var T := race.track
	for i in range(race.domes.size() - 1, -1, -1):
		var dm: Dictionary = race.domes[i]
		if dm.warn > 0.0:
			dm.warn -= dt
			continue
		dm.life -= dt
		if dm.life <= 0.0:
			race.domes.remove_at(i)
			continue
		for o in race.cars:
			if dm.hit_set.has(o.id) or o.finished or o.wreck_t > 0.0:
				continue
			var ds: float = T.wrap_s(o.s - dm.s)
			var dd: float = o.d - dm.d
			if ds * ds + dd * dd < dm.r * dm.r:
				dm.hit_set[o.id] = true
				race.hit(o, dm.owner, "shock", 20.0, {"stun": 2.2, "slow": 0.6}, Vector2(dd, ds).normalized())
				race.emit({"t": "zap", "dome": dm, "car": o})
