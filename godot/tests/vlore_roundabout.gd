extends Node
## Vlorë's Sheshi Pavarsia both ways round: a car on its own carriageway
## goes round the island on its own side; one on the other pass's
## carriageway at the nose goes round the other side, against that traffic,
## and is back on its own pass beyond. Both race directions; the car never
## jumps, keeps its speed, and stays off the island.

var failures := 0


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("CHECK FAILED: " + message)


func _ready() -> void:
	Quality.set_preset("medium")
	var rounds := 0
	for reverse in [false, true]:
		var track := RaceTrack.load_city("vlore", reverse)
		# One crossing per pass at Sheshi Pavarsia; none at Sheshi i Flamurit,
		# where the lap turns round its island instead of passing it twice.
		check(track.crossings.size() == 2, "Sheshi Pavarsia can be gone round either side on both passes (%d, reverse=%s)" % [track.crossings.size(), reverse])
		var skela := Vector2(track.islands[0].x, track.islands[0].y)
		for k in track.crossings.size():
			var cr: Dictionary = track.crossings[k]
			var join := float(cr.join)
			check(absf(join) > 6.0 and absf(join) < 8.0, "the joined road's middle at the nose (%.1f m)" % join)
			for far_side: bool in [false, true]:
				var race := Race.new(track, {"seed": 7})
				race.started = true
				var c: CarState = race.player
				var s0 := float(cr["in"]) * track.ds - 60.0
				var target := join * (2.0 if far_side else 0.15)
				c.progress = s0
				c.s = track.mod_s(s0)
				c.d = target
				c.v = 18.0
				var seen := 0
				var jump := 0.0
				var closest := INF
				var prev := track.pos(track.geo(c.s, c.via), c.d)
				var walls := 0
				var crossed := false
				for step in 60 * 16:
					c.ctrl.gas = c.v < 18.0
					c.ctrl.steer = clampf((target - c.d) * 0.12 - c.yaw * 2.0, -1.0, 1.0)
					race.physics(c, 1.0 / 60.0)
					for e: Dictionary in race.events:
						if str(e.t) == "wall":
							walls += 1
						if str(e.t) == "crossing":
							crossed = true
					race.events.clear()
					seen = maxi(seen, c.via)
					var now := track.pos(track.geo(c.s, c.via), c.d)
					jump = maxf(jump, Vector2(now.x - prev.x, now.z - prev.z).length())
					closest = minf(closest, Vector2(now.x, now.z).distance_to(skela))
					prev = now
					if c.progress > s0 + float(int(cr.out) - int(cr["in"])) * track.ds + 120.0:
						break
				var tag := "crossing %d, %s side, reverse=%s" % [k, "far" if far_side else "own", reverse]
				if far_side:
					check(seen == k + 1 and crossed, "on the other carriageway at the nose, it goes round the other side (%s)" % tag)
				else:
					check(seen == 0, "on its own carriageway it keeps to its side (%s)" % tag)
				check(c.via == 0, "and is back on its own pass beyond the island (%s)" % tag)
				check(jump < 0.6, "it never jumps (%.2f m in a step, %s)" % [jump, tag])
				check(c.v > 14.0 and walls == 0, "no wall on the way round (%.1f m/s, %d hits, %s)" % [c.v, walls, tag])
				check(closest > track.islands[0].z + 1.0, "it stays off the island (%.1f m from its centre, %s)" % [closest, tag])
				check(absf(c.d - target) < 3.0, "on the same side of the road after (d %.1f, %s)" % [c.d, tag])
				rounds += 1
	# A car going round the other way meets the traffic it drives against.
	var track := RaceTrack.load_city("vlore", false)
	var race := Race.new(track, {"seed": 7})
	race.started = true
	var cr: Dictionary = track.crossings[0]
	var a: CarState = race.cars[0]
	var b: CarState = race.cars[1]
	var mid := float(cr["in"]) + (float(cr.out) - float(cr["in"])) * 0.5
	a.s = mid * track.ds
	a.progress = a.s
	a.via = 1
	a.d = float(cr.join) * 2.0
	a.v = 15.0
	# Noses 0.4 m into each other, as on the first frame of a head-on.
	var w := track.pos(track.geo(a.s + 4.0, a.via), a.d)
	var there := track.locate_xz(w.x, w.z)
	b.s = there.x
	b.progress = there.x
	b.d = there.y
	b.v = 15.0
	race.collisions(1.0 / 60.0)
	check(a.v < 10.0 and b.v < 10.0, "head-on round the island stops both (%.1f, %.1f)" % [a.v, b.v])
	print("VLORE ROUNDABOUT: %d runs round Sheshi Pavarsia, failures %d" % [rounds, failures])
	get_tree().quit(1 if failures > 0 else 0)
