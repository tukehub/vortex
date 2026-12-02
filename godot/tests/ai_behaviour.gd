extends Node
## How the bots race, in numbers: for judging an AI change that is meant to
## leave their driving as good as it was (tools: compare two runs' JSON).
##
##   godot --headless --path godot res://tests/ai_behaviour.tscn -- --out=/abs/file.json [--seeds=6]
##
## Full bot-only races (two laps, or the sprint) in every city, at every
## difficulty, over several seeds. Per race: the winner's and the field's
## finishing times, the spread, overtakes (place changes while racing),
## pickups, weapons fired, hits, wrecks, wall and car contacts.

const DT := 1.0 / 60.0
const CITIES := ["tirane", "vlore", "shkoder", "korce", "berat", "gjirokaster", "tetove", "prishtine"]
const LIMIT_S := 900.0


func _race(city: String, diff: int, seed_value: int) -> Dictionary:
	var track := RaceTrack.load_city(city, seed_value % 2 == 1)
	var race := Race.new(track, {"laps": 2, "diff": diff, "seed": seed_value, "no_player": true})
	race.started = true
	var counts := {}
	var places := {}
	var overtakes := 0
	while race.time < LIMIT_S and not race.all_finished():
		race.step(DT)
		for e: Dictionary in race.take_events():
			counts[e.t] = int(counts.get(e.t, 0)) + 1
		for c in race.cars:
			if not c.finished and places.has(c.id) and c.place < int(places[c.id]):
				overtakes += 1
			places[c.id] = c.place
	var times := []
	for c in race.cars:
		times.append(c.finish_time if c.finished else LIMIT_S)
	times.sort()
	var total := 0.0
	for t in times:
		total += float(t)
	return {"city": city, "diff": diff, "seed": seed_value, "winner_s": times[0], "mean_s": total / times.size(),
		"spread_s": float(times[-1]) - float(times[0]), "overtakes": overtakes,
		"pickups": int(counts.get("pickup", 0)), "fired": int(counts.get("fire", 0)) + int(counts.get("shot", 0)),
		"hits": int(counts.get("hit", 0)), "wrecks": int(counts.get("wreck", 0)), "walls": int(counts.get("wall", 0)),
		"bumps": int(counts.get("bump", 0)), "booms": int(counts.get("boom", 0)), "events": counts}


func _ready() -> void:
	var seeds := 6
	var out_path := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seeds="):
			seeds = int(a.substr(8))
		elif a.begins_with("--out="):
			out_path = a.substr(6)
	var rows := []
	for city: String in CITIES:
		for diff in 3:
			for k in seeds:
				var row := _race(city, diff, 1000 + k * 17 + diff)
				rows.append(row)
				print("AI RACE %s diff=%d seed=%d winner %.1f s mean %.1f s overtakes %d hits %d" % [
					city, diff, row.seed, row.winner_s, row.mean_s, row.overtakes, row.hits])
	if out_path != "":
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		f.store_string(JSON.stringify({"rows": rows}, " "))
	print("AI BEHAVIOUR: done %d races" % rows.size())
	get_tree().quit()
