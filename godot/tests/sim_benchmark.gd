extends Node
## CPU cost of the 60 Hz simulation and a determinism fingerprint of it.
##
##   godot --headless --path godot res://tests/sim_benchmark.tscn [-- --steps=3600 --cities=tirane,vlore --out=/abs/file.json]
##
## Every city's lap both ways, plus a points round in the arena: a seeded
## field of bots and a player driven by scripted packed inputs (weaving,
## braking, firing; the lockstep path), with the brake assist on so its
## look-ahead runs too. Per run: microseconds per step (mean, median, p95,
## max) split by phase (Race.profile), and `digest`, a chain of state_hash()
## over every tick. An optimisation that keeps the simulation exact keeps
## every digest; one changed float anywhere changes it.

const DT := 1.0 / 60.0
const CITIES := ["tirane", "vlore", "shkoder", "korce", "berat", "gjirokaster", "tetove", "prishtine"]


func _inputs(ticks: int, seed_value: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var out := []
	var c := CarState.Ctrl.new()
	for t in ticks:
		c.steer = sin(t * 0.021) * 0.8 + rng.randf_range(-0.15, 0.15)
		c.gas = rng.randf() > 0.05
		c.brake = rng.randf() < 0.04
		c.fire = rng.randf() < 0.02
		c.back = rng.randf() < 0.005
		c.cycle = rng.randf() < 0.005
		c.boost = rng.randf() < 0.01
		out.append(c.pack([]))
	return out


## --no-hash: timing only (state_hash() every tick costs more than the step).
var hash_ticks := true


func _run(sim, label: Dictionary, inputs: Array, steps: int) -> Dictionary:
	var times := PackedFloat64Array()
	times.resize(steps)
	var ai_ticks := PackedFloat64Array()
	ai_ticks.resize(steps)
	var digest := 0
	var player_index: int = sim.cars.find(sim.player)
	for t in steps:
		if player_index >= 0:
			sim.apply_packed(player_index, inputs[t])
		var ai0 := int(Race.profile_us.get("ai", 0))
		var t0 := Time.get_ticks_usec()
		sim.step(DT)
		times[t] = float(Time.get_ticks_usec() - t0)
		ai_ticks[t] = float(int(Race.profile_us.get("ai", 0)) - ai0)
		sim.take_events()
		if hash_ticks:
			digest = hash([digest, sim.state_hash()])
	var sorted := times.duplicate()
	sorted.sort()
	var total := 0.0
	for v in times:
		total += v
	var ai_sorted := ai_ticks.duplicate()
	ai_sorted.sort()
	var row := label.duplicate()
	# The AI's own cost per tick: planning ticks show as its p95 and max.
	row["ai_us_median"] = ai_sorted[steps / 2]
	row["ai_us_p95"] = ai_sorted[int(steps * 0.95)]
	row["ai_us_p99"] = ai_sorted[int(steps * 0.99)]
	row["ai_us_max"] = ai_sorted[-1]
	row.merge({"steps": steps, "cars": sim.cars.size(), "us_mean": snappedf(total / steps, 0.01),
		"us_median": sorted[steps / 2], "us_p95": sorted[int(steps * 0.95)], "us_max": sorted[-1], "digest": digest})
	return row


func _ready() -> void:
	var steps := 3600
	var cities: Array = CITIES
	var out_path := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--steps="):
			steps = int(a.substr(8))
		elif a.begins_with("--cities="):
			cities = Array(a.substr(9).split(","))
		elif a.begins_with("--out="):
			out_path = a.substr(6)
		elif a == "--no-hash":
			hash_ticks = false
	var inputs := _inputs(steps, 77)
	var rows := []
	Race.profile = true
	for city: String in cities:
		for reverse in [false, true]:
			var track := RaceTrack.load_city(city, reverse)
			var race := Race.new(track, {"laps": 3, "diff": 1, "seed": 42, "brake_assist": true, "handling": "arcade"})
			race.started = true
			Race.profile_us = {}
			var row := _run(race, {"mode": "race", "city": city, "reverse": reverse}, inputs, steps)
			var phases := {}
			for k: String in Race.profile_us:
				phases[k] = snappedf(float(Race.profile_us[k]) / steps, 0.01)
			row["phase_us"] = phases
			rows.append(row)
			print("SIM BENCH ", JSON.stringify(row))
	var arena := Arena.new({"seed": 8, "time": 1.0e6, "driver": 0})
	arena.started = true
	Race.profile_us = {}
	var arow := _run(arena, {"mode": "arena", "city": "arena", "reverse": false}, inputs, steps)
	var aphases := {}
	for k: String in Race.profile_us:
		aphases[k] = snappedf(float(Race.profile_us[k]) / steps, 0.01)
	arow["phase_us"] = aphases
	rows.append(arow)
	print("SIM BENCH ", JSON.stringify(arow))
	if out_path != "":
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		f.store_string(JSON.stringify({"engine": Engine.get_version_info().string, "cpu": OS.get_processor_name(),
			"steps": steps, "rows": rows}, " "))
	print("SIM BENCH: done")
	get_tree().quit()
