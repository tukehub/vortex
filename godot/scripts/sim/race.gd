class_name Race
extends RefCounted
## Race simulation: physics on the (s, d) track frame, collisions, power-ups,
## bot AI, laps and standings. Pure logic, no nodes. Port of src/03_sim.js.
## Events are dictionaries with key "t" consumed by the presentation layer.

const FANS := {"eagle": 100, "bolt": 35, "barge": 50, "mine": 60, "shock": 70, "wreck": 150, "place": 15, "intercept": 40}
const BOT_ASSIST := 1.4
const RACE_ACCEL_MULT := 1.08
const BRAKE_DECEL := 11.5
const BRAKE_RESPONSE := 8.0
const DRIFT_GRIP_BONUS := 0.35
const RACE_RESTITUTION := 0.08
const WALL_SCRAPE_FREE_SPEED := 3.0
const WALL_DRAG_GAIN := 1.2
const WALL_MAX_DRAG := 18.0
## On the median's slopes (rise per metre up to ~0.27): m/s^2 of speed lost
## and of sideways shove per unit slope.
const MEDIAN_DRAG := 9.0
const MEDIAN_PUSH := 14.0
const PickupDirector = preload("res://scripts/sim/pickup_director.gd")
const CombatRules = preload("res://scripts/sim/combat_rules.gd")

var track: RaceTrack
var L := 0.0
var hw := 10.0
## Metres from the start to the chequered flag: laps * L, or on a sprint
## (RaceTrack.sprint: Vlorë, out and back with no turn at the line) one run
## from the start line to the finish line beside it.
var distance: float:
	get:
		return track.finish_s if track.sprint else laps * L
var opt := {}
var laps := 2
var diff: Dictionary
var rng := RandomNumberGenerator.new()
var wet := false
var assist := 1.6
# Corner assist gives the human driver a light speed trim before tight bends.
# Leave most of the corner speed choice to the driver while both thumbs hold
# gas and steering.
var brake_assist := false
# Entry from Data.HANDLING: scales the human driver's aids. Bots ignore it.
var handling: Dictionary = Data.HANDLING[Data.HANDLING_DEFAULT]
# Tutorial: bots never fire and every station carries a set pickup.
var tutorial := false
# 1.0 is what the tyres hold on the centreline; the wide road lets a driver
# cut the bend, so a little more still clears the walls.
## Corner brake assist, tuned like an arcade racer's: it expects the car to
## take a corner fast (generous grip), lets a few km/h of extra speed through,
## only starts close to the corner (planned as if braking hard, so the zone is
## short) and then trims lightly. Earlier it planned a long, gentle slowdown
## it never finished, so it kept braking through the bend and out of it.
const CORNER_ASSIST_GRIP := 1.4
const CORNER_ASSIST_PLAN_DECEL := 16.0
const CORNER_ASSIST_DECEL := 1.6
## Overspeed (m/s) left alone; the steering assist and drift absorb it.
const CORNER_ASSIST_TOLERANCE := 1.5
const CORNER_ASSIST_MIN_SPEED := 10.0
const FINISH_ASSIST_OFF_DISTANCE := 150.0
const UNASSISTED_STEERING_DAMPING := 0.9
var _assist_noted := false
var time := 0.0
var events: Array = []
var next_id := 1
var cars: Array[CarState] = []
var pickups: Array = []
var projs: Array = []
var mines: Array = []
var domes: Array = []
var order: Array[CarState] = []
var started := false
var player: CarState = null
## Human-driven cars in lobby order (online races; empty otherwise).
var humans: Array[CarState] = []
var pickup_director: PickupDirector
## Left out of state_hash(): static data, presentation queues and references
## written separately.
## tests/sim_benchmark: microseconds spent in each phase of step(), summed
## while `profile` is on. Static, so never part of the state or its hash.
## A bound on a bend's speed is shrunk by this before it may end a scan, so
## rounding can never make a scan stop short of a bend that would count.
const NO_LOWER := 1.0 - 1e-9
## How often a bot re-plans its speed and line, and over how many ticks
## the field's plans are spread. 1: every bot plans on the same tick, as
## always. 6 spreads them (AI p95 per tick about halves) but moves when each
## bot sees a bend by up to 5 ticks; over whole races that shifts results
## enough to flip the hard difficulty's rubber-band check (tests/rubber_band),
## so it stays off until the difficulty tuning is re-checked with it on.
const PLAN_INTERVAL := 0.1
const PLAN_PHASES := 1
## Where the bots read the road's general direction for their line.
const LINE_LOOK: Array[float] = [15.0, 25.0, 35.0, 45.0, 55.0]
static var profile := false
static var profile_us := {}
const SKIP_HASH := ["track", "events", "player", "humans", "cars", "order", "opt", "pickup_director", "diff", "handling",
	"_frame"]
## Scratch for physics(): one track sample reused every call (not state).
var _frame := RaceTrack.Sample.new()


## opt keys: laps, diff (0..2), seed, wet, assist (bool), brake_assist (bool),
## handling (id in Data.HANDLING, default "arcade"), driver (index),
## player_car (paint id), player_model (Data.MODELS id; default: the paint's
## rival car), player_slot, no_player, bot_cars (optional Array of ids),
## adaptive_pickups (default true; false retains the original fixed stations),
## tutorial (bool).
func _init(p_track: RaceTrack, p_opt: Dictionary) -> void:
	track = p_track
	L = track.L
	hw = track.half_w
	opt = p_opt
	laps = int(opt.get("laps", 2))
	if track.sprint:
		laps = 1
	diff = Data.DIFFS[clampi(int(opt.get("diff", 1)), 0, 2)]
	rng.seed = int(opt.get("seed", 1234))
	wet = bool(opt.get("wet", false))
	assist = UNASSISTED_STEERING_DAMPING if opt.get("assist", true) == false else 1.6
	brake_assist = bool(opt.get("brake_assist", false))
	handling = Data.HANDLING[Data.handling_id(str(opt.get("handling", Data.HANDLING_DEFAULT)))]
	tutorial = bool(opt.get("tutorial", false))
	if opt.has("humans"):
		var list: Array = opt.humans
		_grid_for_humans(list, int(opt.get("bots", Data.DRIVERS.size() - list.size())))
	else:
		_grid_for_player()
	_stations_and_director()


## The usual grid: one player (or none) and bots.
func _grid_for_player() -> void:
	var no_player := bool(opt.get("no_player", false))
	var pi := -1 if no_player else int(opt.get("driver", 0))
	var rivals := Data.rivals_of(pi, rng)
	var n := rivals.size() if no_player else rivals.size() + 1
	var pslot := int(opt.get("player_slot", n - 2))
	var bot_cars: Array = opt.get("bot_cars", [])
	var bi := 0
	var player_def: Dictionary = Data.car(str(opt.get("player_car", Data.CARS[0].id)), str(opt.get("player_model", "")))
	for i in n:
		var row := i / 2
		var col := i % 2
		var c: CarState
		if i == pslot and not no_player:
			var drv: Dictionary = Data.DRIVERS[clampi(pi, 0, Data.DRIVERS.size() - 1)]
			var player_name := str(opt.get("player_name", ""))
			c = CarState.new(i, player_def, Data.PLAYER_FALLBACK_NAME if player_name.is_empty() else player_name, true, Color.html(drv.col))
			player = c
		else:
			var drv: Dictionary = rivals[bi]
			var cdef: Dictionary
			if bi < bot_cars.size():
				cdef = Data.car(bot_cars[bi])
			else:
				cdef = _pick_bot_car(player_def, bi)
			bi += 1
			c = CarState.new(i, cdef, drv.name, false, Color.html(drv.col))
		c.progress = -9.0 - row * 9.0 - col * 3.5
		c.s = track.mod_s(c.progress)
		c.d = grid_d() if col == 1 else -grid_d()
		c.ai.t = 1.0 + rng.randf()
		c.ai.plan_t = 0.0
		c.ai.v_t = 0.0
		c.ai.d_t = c.d
		c.ai.lane_bias = (rng.randf() - 0.5) * 4.0
		c.ai.line_amt = 0.6 + rng.randf() * 0.35
		c.ai.skill = 0.975 + rng.randf() * 0.05
		c.ai.react = 0.8 + rng.randf() * 0.5
		cars.append(c)


## Grid columns either side of the centreline: 4 m, or less on a narrow road
## (Vlorë's one-way carriageways are 9 m wide).
func grid_d() -> float:
	return minf(4.0, hw - 1.6)


## Pick-up stations and the adaptive director; the same for every grid.
func _stations_and_director() -> void:
	var n_st := clampi(roundi(distance / laps / 300.0), 5, 10)
	var wsum := 0.0
	for k in Data.PW_KEYS:
		wsum += Data.PW[k].w
	for k in n_st:
		var st := (k + 0.55) * distance / laps / n_st + (rng.randf() - 0.5) * 30.0
		for lane in pickup_lanes(st):
			var kind: String = Data.TUTORIAL_PICKUPS[k % Data.TUTORIAL_PICKUPS.size()] if tutorial else _pick_type(wsum)
			pickups.append({"id": _nid(), "s": track.mod_s(st), "d": lane, "type": kind, "alive": true, "t": 0.0})
	compute_order()
	if bool(opt.get("adaptive_pickups", true)) and not tutorial:
		pickup_director = PickupDirector.new(int(opt.get("seed", 1234)))
		pickup_director.setup(self)


## Three pickup lanes across the road at `s`: across this carriageway, or
## where the other pass runs alongside as one road (Vlorë), spread over both
## carriageways, so each way of the out-and-back finds pickups on either.
func pickup_lanes(s: float) -> Array[float]:
	var side := minf(6.5, hw - 2.0)
	if not track.joined(s):
		return [-side, 0.0, side]
	var lo := -track.edge_left(s) + 2.2
	var hi := track.edge_right(s) - 2.2
	return [lo, (lo + hi) * 0.5, hi]


## Bots drive every car except the player's, each at most twice.
func _pick_bot_car(player_def: Dictionary, bi: int) -> Dictionary:
	var pool: Array = []
	for c in Data.CARS:
		if c.id != player_def.id:
			pool.append(c)
	if pool.is_empty():
		return Data.CARS[0]
	return pool[(bi + int(rng.randi() % 2)) % pool.size()]


func _pick_type(wsum: float) -> String:
	var x := rng.randf() * wsum
	for k in Data.PW_KEYS:
		x -= Data.PW[k].w
		if x <= 0.0:
			return k
	return "nitro"


func _nid() -> int:
	next_id += 1
	return next_id - 1


func emit(e: Dictionary) -> void:
	events.append(e)


## A grid for an online race (plan 7.3): `humans` is [{name, car, model}] in the
## order every peer agrees on, `bots` fills the rest. Humans take the first
## colours and the back of the grid, bots the other colours and rival names.
## `player` is the first human on every peer, so everything the simulation
## measures against "the player" (rubber band, help pickups) is the same
## everywhere; each scene finds its own car in `humans`.
func _grid_for_humans(list: Array, bots: int) -> void:
	var h := clampi(list.size(), 1, Data.DRIVERS.size())
	var n := clampi(h + maxi(bots, 0), h, Data.DRIVERS.size())
	var used := []
	for i in h:
		used.append(Data.DRIVERS[i].col)
	var rivals := []
	for r: Dictionary in Data.rivals_of(-1, rng):
		if not r.col in used:
			rivals.append(r)
	var human_slots := []
	for k in [n - 2, n - 1, n - 3, n - 4, n - 5, n - 6]:
		if k >= 0 and human_slots.size() < h:
			human_slots.append(k)
	var bot_def: Dictionary = Data.car(str(list[0].get("car", Data.CARS[0].id)))
	var bi := 0
	humans.resize(h)
	for i in n:
		var row := i / 2
		var col := i % 2
		var c: CarState
		var hi := human_slots.find(i)
		if hi >= 0:
			var entry: Dictionary = list[hi]
			var human_name := str(entry.get("name", ""))
			var human_def: Dictionary = Data.car(str(entry.get("car", Data.CARS[0].id)), str(entry.get("model", "")))
			c = CarState.new(i, human_def, Data.PLAYER_FALLBACK_NAME if human_name.is_empty() else human_name, true, Color.html(Data.DRIVERS[hi].col))
			humans[hi] = c
		else:
			var drv: Dictionary = rivals[bi]
			c = CarState.new(i, _pick_bot_car(bot_def, bi), drv.name, false, Color.html(drv.col))
			bi += 1
		c.progress = -9.0 - row * 9.0 - col * 3.5
		c.s = track.mod_s(c.progress)
		c.d = grid_d() if col == 1 else -grid_d()
		c.ai.t = 1.0 + rng.randf()
		c.ai.plan_t = 0.0
		c.ai.v_t = 0.0
		c.ai.d_t = c.d
		c.ai.lane_bias = (rng.randf() - 0.5) * 4.0
		c.ai.line_amt = 0.6 + rng.randf() * 0.35
		c.ai.skill = 0.975 + rng.randf() * 0.05
		c.ai.react = 0.8 + rng.randf() * 0.5
		cars.append(c)
	player = humans[0]


## Lockstep desync check (plan 7.1): a digest of everything the next tick
## depends on. Peers with the same inputs must agree on it every tick.
func state_hash() -> int:
	var buf := StreamPeerBuffer.new()
	StateHash.expand(buf, self, SKIP_HASH)
	for c in cars:
		StateHash.expand(buf, c, ["def"])
		StateHash.write(buf, str(c.def.get("id", "")))
	for c in order:
		buf.put_64(c.id)
	StateHash.expand(buf, pickup_director)
	return StateHash.digest(buf)


## Applies one tick of input to car `index` from Ctrl.pack() bytes, as a
## lockstep peer would; local input goes through the same path so every peer
## sees the same quantised values.
func apply_packed(index: int, bytes: PackedByteArray) -> void:
	var c: CarState = cars[index]
	c.ctrl.unpack(bytes, c.slots)


func take_events() -> Array:
	var ev := events
	events = []
	return ev


static func _order_cmp(a: CarState, b: CarState) -> bool:
	if a.finished and b.finished:
		return a.finish_time < b.finish_time
	if a.finished:
		return true
	if b.finished:
		return false
	return a.progress > b.progress


func compute_order() -> void:
	# Places rarely change between two ticks. When the standing order is
	# still strictly sorted (no two cars level) it is the only sorted order,
	# exactly what sorting a fresh copy would give, so it is kept as is.
	# Otherwise (an overtake, or cars level on the grid) it is sorted anew,
	# as always, from the grid order.
	if not _order_still_sorted():
		order = cars.duplicate()
		order.sort_custom(_order_cmp)
	for i in order.size():
		var c := order[i]
		var np := i + 1
		if started and c.place > 0 and np < c.place and not c.finished:
			c.fans += FANS.place * (c.place - np)
		c.place = np


func _order_still_sorted() -> bool:
	if order.size() != cars.size() or order.is_empty():
		return false
	for i in order.size() - 1:
		var a := order[i]
		var b := order[i + 1]
		if not _order_cmp(a, b) or _order_cmp(b, a):
			return false
	return true


func leader() -> CarState:
	for o in order:
		if not o.finished:
			return o
	return null


func all_finished() -> bool:
	for o in cars:
		if not o.finished:
			return false
	return true


func car_ahead(c: CarState, range_m: float) -> CarState:
	var best: CarState = null
	var bd := INF
	for o in cars:
		if o == c or o.finished:
			continue
		var g := o.progress - c.progress
		if g > 0.0 and g < range_m and g < bd:
			bd = g
			best = o
	return best


func car_behind(c: CarState, range_m: float) -> CarState:
	var best: CarState = null
	var bd := INF
	for o in cars:
		if o == c or o.finished:
			continue
		var g := c.progress - o.progress
		if g > 0.0 and g < range_m and g < bd:
			bd = g
			best = o
	return best


func step(dt: float) -> void:
	var t0 := Time.get_ticks_usec() if profile else 0
	time += dt
	if pickup_director != null:
		pickup_director.advance(self, dt)
	if profile:
		t0 = _lap("director", t0)
	for c in cars:
		if not c.is_player or c.finished or c.autopilot:
			ai_drive(c, dt)
	if profile:
		t0 = _lap("ai", t0)
	for c in cars:
		physics(c, dt)
	if profile:
		t0 = _lap("physics", t0)
	collisions(dt)
	if profile:
		t0 = _lap("collisions", t0)
	for c in cars:
		if not c.ctrl.discard.is_empty():
			if not discard_item(c, c.ctrl.discard):
				emit({"t": "denied", "car": c, "why": "inventory_changed"})
			c.ctrl.discard = {}
			# Discard and fire cannot accidentally consume the item that shifts in.
			c.ctrl.fire = false
			c.ctrl.back = false
			c.ctrl.cycle = false
			c.ctrl.select = 0
		if c.ctrl.cycle:
			c.ctrl.cycle = false
			if c.slots.size() > 1:
				c.slots.push_back(c.slots.pop_front())
				emit({"t": "cycle", "car": c})
		if c.ctrl.select > 0:
			var k := c.ctrl.select
			c.ctrl.select = 0
			if k < c.slots.size():
				var it = c.slots[k]
				c.slots.remove_at(k)
				c.slots.push_front(it)
				emit({"t": "cycle", "car": c})
		if c.ctrl.fire:
			c.ctrl.fire = false
			use_item(c, false)
		if c.ctrl.back:
			c.ctrl.back = false
			use_item(c, true)
		if c.ctrl.boost:
			c.ctrl.boost = false
			use_skill_boost(c)
	if profile:
		t0 = _lap("items_input", t0)
	update_pickups(dt)
	if profile:
		t0 = _lap("pickups", t0)
	update_projs(dt)
	update_mines(dt)
	update_domes(dt)
	if profile:
		t0 = _lap("weapons", t0)
	# laps
	for c in cars:
		var li := int(floor(c.progress / L))
		if track.sprint and c.progress >= distance:
			li = maxi(li, 1)
		if li > c.lap:
			c.lap = li
			if li >= 1 and not c.finished:
				var lt := time - c.lap_start
				c.lap_times.append(lt)
				c.best_lap = minf(c.best_lap, lt)
				c.lap_start = time
				if li >= laps:
					c.finished = true
					c.finish_time = time
					# Last place earns one step; every place gained adds another.
					c.fans += (cars.size() + 1 - c.place) * 60
					emit({"t": "finish", "car": c})
				else:
					emit({"t": "lap", "car": c, "lap": li + 1})
	compute_order()
	# rubber band + difficulty (bots only)
	# The first two still racing, found once for every bot's rubber band.
	var lead := _racing_front()
	for c in cars:
		c.vmax_mul = 1.0 if c.is_player else diff.speed * c.ai.skill * _band(c, lead[0], lead[1])
	if profile:
		_lap("laps_order", t0)


static func _lap(phase: String, t0: int) -> int:
	var now := Time.get_ticks_usec()
	profile_us[phase] = int(profile_us.get(phase, 0)) + now - t0
	return now


## Speed factor that keeps the field together, from the numbers in Data.DIFFS.
## A bot behind the player gains a little, a bot ahead of the player or far
## clear of second place loses a little. The player's own car is never touched.
func rubber_band(c: CarState) -> float:
	var lead := _racing_front()
	return _band(c, lead[0], lead[1])


## The first and second cars still racing in `order` (null when none).
func _racing_front() -> Array[CarState]:
	var first: CarState = null
	var second: CarState = null
	for o in order:
		if o.finished:
			continue
		if first == null:
			first = o
		else:
			second = o
			break
	return [first, second]


func _band(c: CarState, first: CarState, second: CarState) -> float:
	if c.is_player or c.finished:
		return 1.0
	var mul := 1.0
	if player != null and not player.finished:
		var behind := (player.progress - c.progress) / maxf(1.0, float(diff.band))
		mul += clampf(behind, 0.0, 1.0) * float(diff.catch_up) - clampf(-behind, 0.0, 1.0) * float(diff.lead_drag)
	# `order` is current: finished cars first, then by progress.
	if second != null and first == c:
		var gap := float(diff.runaway_gap)
		var clear: float = c.progress - second.progress
		mul -= clampf((clear - gap) / maxf(1.0, gap), 0.0, 1.0) * float(diff.runaway_drag)
	return mul


func _near_finish(c: CarState) -> bool:
	# Use total race progress so earlier laps and the starting grid keep the
	# selected assistance. This also works with the reversed track frame.
	return c.finished or distance - c.progress <= FINISH_ASSIST_OFF_DISTANCE


func physics(c: CarState, dt: float) -> void:
	var T := track
	var def := c.def
	# The player's tuned response (firmer grip, brake beats gas), in every city.
	var human_driver := c.is_player and not c.autopilot
	var near_finish := _near_finish(c)
	c.invuln_t = maxf(0.0, c.invuln_t - dt)
	c.recovery_t = maxf(0.0, c.recovery_t - dt)
	c.shield_t = maxf(0.0, c.shield_t - dt)
	c.nitro_t = maxf(0.0, c.nitro_t - dt)
	c.stun_t = maxf(0.0, c.stun_t - dt)
	c.hbrake_t = maxf(0.0, c.hbrake_t - dt)
	c.scrape = maxf(0.0, c.scrape - dt * 3.0)
	if c.hop > 0.0 or c.hop_v > 0.0:
		c.hop_v -= 30.0 * dt
		c.hop += c.hop_v * dt
		if c.hop <= 0.0:
			c.hop = 0.0
			c.hop_v = 0.0
	if c.wreck_t > 0.0:
		c.wreck_t -= dt
		c.v *= exp(-3.0 * dt)
		c.progress += c.v * dt
		c.s = T.mod_s(c.progress)
		if c.wreck_t <= 0.0:
			c.health = c.max_hp
			c.yaw = 0.0
			c.lat_v = 0.0
			c.v = 10.0
			c.invuln_t = 2.5
			c.recovery_t = 0.0
			c.spin_t = 0.0
			c.stun_t = 0.0
			c.d = clampf(c.d, -minf(5.0, hw - 1.2), minf(5.0, hw - 1.2))
			c.via = 0
			emit({"t": "respawn", "car": c})
		return
	var steer_in := c.ctrl.steer
	var gas := c.ctrl.gas
	var brake := c.ctrl.brake
	var v_before := c.v
	if not started:
		gas = false
		brake = true
		steer_in = 0.0
	if c.spin_t > 0.0:
		c.spin_t -= dt
		steer_in = 0.0
		gas = false
		brake = false
		c.v *= exp(-1.3 * dt)
	var vmax: float = def.vmax * c.vmax_mul
	if c.nitro_t > 0.0:
		vmax *= 1.3
	if c.stun_t > 0.0:
		vmax *= 0.55
	if c.health < c.max_hp * 0.25:
		vmax *= 0.95
	var acc: float = def.acc * RACE_ACCEL_MULT * (2.1 if c.nitro_t > 0.0 else 1.0)
	# Ramp pressure so braking takes effect progressively rather than as a jolt.
	c.brake_force = move_toward(c.brake_force, 1.0 if brake else 0.0, BRAKE_RESPONSE * dt)
	var drifting := brake and absf(c.steer) > 0.35 and c.v > 18.0
	c.drift = minf(1.0, c.drift + dt * 4.0) if drifting else maxf(0.0, c.drift - dt * 3.0)
	c.braking = brake and (not drifting or human_driver) and c.v > 1.0
	c.gas_on = gas and not (brake and human_driver)
	# On the Tirana pilot, braking takes priority even with both pedals held.
	if gas and not (brake and (human_driver or not drifting)):
		if c.v < vmax:
			var r := c.v / vmax
			c.v = minf(vmax, c.v + acc * (1.0 - 0.8 * r * r) * dt)
		else:
			c.v = maxf(vmax, c.v - 10.0 * dt)
	elif not brake:
		if c.v > 0.0:
			c.v = maxf(0.0, c.v - (1.5 + c.v * 0.025) * dt)
		else:
			c.v = minf(0.0, c.v + 3.0 * dt)
	if brake:
		if drifting:
			# Steering while braking should still slow the car decisively; retain
			# the pressure ramp so there is no one-frame braking jolt.
			if human_driver:
				c.v = maxf(0.0, c.v - 7.5 * c.brake_force * dt)
			else:
				c.v -= 4.5 * dt
		elif c.v > 0.5:
			c.v = maxf(0.0, c.v - BRAKE_DECEL * c.brake_force * dt)
		elif started:
			c.v = maxf(-9.0, c.v - 10.0 * dt)
	if c.v > vmax * 1.02 and c.nitro_t <= 0.0:
		c.v -= (c.v - vmax) * 1.5 * dt
	var trim := CORNER_ASSIST_DECEL * float(handling.brake_assist)
	if brake_assist and trim > 0.0 and not near_finish and started and c.is_player and not c.autopilot and c.v > 8.0:
		var corner_grip: float = def.grip * (29.0 if human_driver else 22.0) * (0.93 if wet else 1.0) * CORNER_ASSIST_GRIP
		var v_corner := maxf(CORNER_ASSIST_MIN_SPEED, corner_speed(c.s, corner_grip, CORNER_ASSIST_PLAN_DECEL, c.v * c.v / (2.0 * CORNER_ASSIST_PLAN_DECEL) + 8.0))
		# On the way out of a bend (it opens up ahead) there is nothing left
		# to brake for: let the driver power out.
		var here := absf(track.curv(c.s))
		var exiting := here > 1e-4 and absf(track.curv(c.s + 6.0)) < here * 0.9 and absf(track.curv(c.s + 12.0)) < here * 0.8
		if c.v > v_corner + CORNER_ASSIST_TOLERANCE and not exiting:
			if c.v - v_corner > 0.5:
				# Brake lights and tyre noise show that the assist is working.
				c.braking = true
				if not _assist_noted:
					_assist_noted = true
					emit({"t": "assist_brake", "car": c})
			# Trim speed gently even with gas or nitro held; manual braking
			# remains available when the driver wants a stronger slowdown.
			c.v = maxf(v_corner + CORNER_ASSIST_TOLERANCE, minf(c.v, v_before) - trim * dt)
	# steering
	var rate := 12.0 if (c.is_player and not c.autopilot) else 8.0
	c.steer += clampf(steer_in - c.steer, -rate * dt, rate * dt)
	var v := c.v
	var av := maxf(absf(v), 1.0)
	# The dense Tirana street circuit has several very tight junctions. Give
	# the human driver a little more arcade cornering authority there while
	# keeping the existing speed and lateral-displacement bounds intact.
	var grip_accel := 29.0 if human_driver else 22.0
	var human := c.is_player and not c.autopilot
	var drift_grip := DRIFT_GRIP_BONUS * (float(handling.drift_grip) if human else 1.0)
	var a_lat: float = def.grip * grip_accel * (1.0 + c.drift * drift_grip) * (1.8 if c.hbrake_t > 0.0 else 1.0) * (0.93 if wet else 1.0)
	var c_max := minf(0.12, a_lat / (av * av))
	var cc := c.steer * c_max
	# Round an island on the other carriageway, the frame is that road's.
	var g := T.geo(c.s, c.via) - c.s
	# One lookup of the frame under the car: curvature now, and the start of
	# this tick's move (position, tangent, normal) below.
	var here := T.sample(_frame, c.s + g, c.d)
	var k := here.curv
	# Tight inside bends must not turn a small steering offset into a
	# near-threefold burst of track progress and camera speed.
	var dsdt := v * cos(c.yaw) / maxf(0.8, 1.0 - k * c.d)
	var asst: float
	if human:
		asst = assist * float(handling.assist) * (1.5 if absf(c.steer) < 0.05 else 1.0)
	else:
		asst = BOT_ASSIST
	c.yaw += (cc * v - k * dsdt - asst * c.yaw * minf(1.0, av / 10.0)) * dt
	c.yaw = clampf(c.yaw, -1.25, 1.25)
	# Keep the car's direction and velocity aligned during ordinary turning.
	# A fixed 8 m/s lateral cap made the body point into a bend while its motion
	# was forced mostly straight ahead. Bound extreme headings instead, with a
	# speed-relative lateral limit; collisions may still add bounded tyre slip.
	var lateral_limit := maxf(1.0, absf(v) * 0.75)
	var max_motion_yaw := asin(minf(1.0, lateral_limit / maxf(absf(v), 0.001)))
	c.yaw = clampf(c.yaw, -max_motion_yaw, max_motion_yaw)
	var lateral_speed := clampf(v * sin(c.yaw) + c.lat_v, -lateral_limit, lateral_limit)
	var longitudinal_step := v * cos(c.yaw) * dt
	var s_step := longitudinal_step / maxf(0.8, 1.0 - k * c.d)
	var lateral_step := lateral_speed * dt
	# The stored curvature is smoothed, but the rendered offset road uses raw
	# sample normals. At a few sharp bends its local geometry can differ enough
	# to multiply world speed or even fold backwards at the road edge. Measure
	# the actual segment and constrain progress to the intended forward travel.
	var origin := here.point
	var tangent3 := here.tangent
	var normal3 := here.normal
	var tangent := Vector2(tangent3.x, tangent3.z).normalized()
	var normal := Vector2(normal3.x, normal3.z).normalized()
	var base_delta := Vector2.ZERO
	for i in 4:
		var next := T.pos(c.s + g + s_step, c.d)
		base_delta = Vector2(next.x - origin.x, next.z - origin.z)
		var forward := base_delta.dot(tangent)
		if forward * longitudinal_step <= 0.0:
			s_step = 0.0
			base_delta = Vector2.ZERO
			break
		if absf(absf(forward) - absf(longitudinal_step)) <= 0.0001:
			break
		# The inside lane is shorter than the centreline. Match actual road
		# displacement in both directions, so a bend cannot make a car crawl.
		# A finite bound also protects against malformed or very tight routes.
		var ratio := clampf(absf(longitudinal_step / forward), 0.25, 3.0)
		s_step = clampf(s_step * ratio, -absf(longitudinal_step) * 4.0, absf(longitudinal_step) * 4.0)
	if not is_zero_approx(s_step):
		var refined := T.pos(c.s + g + s_step, c.d)
		base_delta = Vector2(refined.x - origin.x, refined.z - origin.z)
		if base_delta.dot(tangent) * longitudinal_step <= 0.0:
			s_step = 0.0
			base_delta = Vector2.ZERO
	# Cancel sideways motion caused by normal interpolation itself, subject to
	# the same lateral bound as steering and impacts.
	lateral_step = clampf(lateral_step - base_delta.dot(normal), -lateral_limit * dt, lateral_limit * dt)
	var end := T.pos(c.s + g + s_step, c.d + lateral_step)
	var actual_distance := Vector2(end.x - origin.x, end.z - origin.z).length()
	var intended_distance := Vector2(longitudinal_step, lateral_speed * dt).length()
	if actual_distance > intended_distance + 0.00001:
		var scale := intended_distance / actual_distance
		s_step *= scale
		lateral_step *= scale
	c.d += lateral_step
	c.lat_v *= exp(-4.0 * dt)
	var s_was := c.s
	c.progress += s_step
	c.s = T.mod_s(c.progress)
	_update_via(c, s_was)
	g = T.geo(c.s, c.via) - c.s
	# Lungomare's rounded median: the tyres climb a 10 cm hump, which scrubs a
	# little speed and tips the car off its slopes.
	var slope := T.median_slope(c.s, c.d)
	if slope != 0.0:
		c.v = move_toward(c.v, 0.0, MEDIAN_DRAG * absf(slope) * dt)
		c.lat_v -= slope * MEDIAN_PUSH * dt
	# walls; where the other carriageway runs alongside with nothing between
	# (Vlorë), the road reaches its far edge
	var lim_r := T.edge_right(c.s + g) - 1.1
	var lim_l := T.edge_left(c.s + g) - 1.1
	if c.d > lim_r or c.d < -lim_l:
		# Which wall: round an island on the other carriageway the road lies
		# wholly to one side of the frame's line, so not the sign of d.
		var sd := 1.0 if c.d > lim_r else -1.0
		c.d = lim_r if sd > 0.0 else -lim_l
		var into := (v * sin(c.yaw) + c.lat_v) * sd
		if into > 0.0:
			# Slide along the barrier instead of reflecting the heading and
			# lateral velocity in a single fixed tick. Bound drag per second so
			# sustained contact cannot repeatedly apply a full collision impulse.
			var wall_drag := clampf((into - WALL_SCRAPE_FREE_SPEED) * WALL_DRAG_GAIN, 0.0, WALL_MAX_DRAG)
			c.v = move_toward(c.v, 0.0, wall_drag * dt)
			if v * sin(c.yaw) * sd > 0.0:
				c.yaw = move_toward(c.yaw, 0.0, 2.0 * dt)
			if c.lat_v * sd > 0.0:
				c.lat_v = move_toward(c.lat_v, 0.0, 12.0 * dt)
			if into > 9.0 and c.scrape <= 0.05:
				damage(c, (into - 9.0) * 0.9, null, "wall", Vector2(-sd, 0.0))
			c.scrape = maxf(c.scrape, minf(1.0, into / 14.0 + 0.25))
			if into > 5.0:
				emit({"t": "wall", "car": c, "imp": into, "side": sd})
	# drift fans
	if c.drift > 0.6 and c.v > 25.0 and started:
		c.drift_t += dt
		if c.drift_t > 0.5:
			c.drift_t -= 0.5
			c.fans += 5
	CombatRules.advance_drift(self, c, dt, s_step)


# Collision footprint follows the actual GLB body (about 4.39 x 1.96 m).
# Clipped corners approximate the tapered bumpers and avoid invisible box corners.
const CAR_HALF_LENGTH := 2.18
const CAR_HALF_WIDTH := 0.98
const CAR_CORNER := 0.30


## Round a roundabout both ways: a car that reaches an island's nose on the
## other pass's carriageway goes round on that side (RaceTrack crossings),
## and is back on its own pass where the two meet again.
func _update_via(c: CarState, s_was: float) -> void:
	if track.crossings.is_empty():
		return
	if c.via > 0:
		if not track.in_crossing(c.via - 1, c.s):
			c.via = 0
		return
	var k := track.crossing_taken(s_was, c.s, c.d)
	if k >= 0:
		c.via = k + 1
		emit({"t": "crossing", "car": c})


## Highest speed from which a car at `s` can still slow, at `decel`, to what
## `a_lat` of lateral grip carries through every bend within `reach` metres.
func corner_speed(s: float, a_lat: float, decel: float, reach: float) -> float:
	var v_t := INF
	# As in ai_drive: stop once no bend left within reach could go lower.
	var sharpest := track.curv_bound(s, reach)
	if sharpest < 1e-4:
		return v_t
	var floor_v2 := a_lat / sharpest * NO_LOWER
	var x := 0.0
	while x <= reach and sqrt(floor_v2 + 2.0 * decel * x) * NO_LOWER < v_t:
		var k := absf(track.curv(s + x))
		if k >= 1e-4:
			var allow := sqrt(a_lat / k + 2.0 * decel * x)
			if allow < v_t:
				v_t = allow
		x += 6.0
	return v_t


func _footprint_radius(axis: Vector2, forward: Vector2, side: Vector2) -> float:
	var along := absf(axis.dot(forward))
	var across := absf(axis.dot(side))
	return CAR_HALF_LENGTH * along + CAR_HALF_WIDTH * across - CAR_CORNER * minf(along, across)


func collisions(dt: float = 1.0 / 60.0) -> void:
	var T := track
	var n := cars.size()
	# Whether each car's s lies where the passes are joined, looked up once
	# per car and s (a contact moves s, and then it is looked up again).
	var joined_at := PackedFloat64Array()
	var joined := PackedByteArray()
	joined_at.resize(n)
	joined_at.fill(NAN)
	joined.resize(n)
	for i in n:
		var a := cars[i]
		if a.finished or a.wreck_t > 0.0:
			continue
		for j in range(i + 1, n):
			var b := cars[j]
			if b.finished or b.wreck_t > 0.0:
				continue
			# This is only a broad phase; the actual contact test below uses
			# rendered world positions and both cars' headings, even on bends.
			# Where the two passes share one road, a car on the far side can
			# meet one from the other pass, far away along the lap.
			var across_passes := false
			if absf(T.wrap_s(b.s - a.s)) > 8.0 or absf(b.d - a.d) > 8.0 or a.via != b.via:
				# Round an island the wrong way, a car meets the other pass's.
				if a.via == 0 and b.via == 0:
					if joined_at[i] != a.s:
						joined_at[i] = a.s
						joined[i] = 1 if T.joined(a.s) else 0
					if joined[i] == 0:
						continue
					if joined_at[j] != b.s:
						joined_at[j] = b.s
						joined[j] = 1 if T.joined(b.s) else 0
					if joined[j] == 0:
						continue
				across_passes = true
			var ga := T.geo(a.s, a.via)
			var gb := T.geo(b.s, b.via)
			var ap := T.pos(ga, a.d)
			var bp := T.pos(gb, b.d)
			var delta := Vector2(bp.x - ap.x, bp.z - ap.z)
			if across_passes and delta.length_squared() > 36.0:
				continue
			var at3 := T.tangent(ga)
			var bt3 := T.tangent(gb)
			var an3 := T.normal(ga)
			var bn3 := T.normal(gb)
			var at := Vector2(at3.x, at3.z).normalized()
			var bt := Vector2(bt3.x, bt3.z).normalized()
			var an := Vector2(an3.x, an3.z).normalized()
			var bn := Vector2(bn3.x, bn3.z).normalized()
			var af := at * cos(a.yaw) + an * sin(a.yaw)
			var bf := bt * cos(b.yaw) + bn * sin(b.yaw)
			var ar := an * cos(a.yaw) - at * sin(a.yaw)
			var br := bn * cos(b.yaw) - bt * sin(b.yaw)
			var contact_axis := Vector2.ZERO
			var penetration := INF
			# Eight axes cover the four edge directions of each clipped box.
			for axis in [af, ar, (af + ar).normalized(), (af - ar).normalized(), bf, br, (bf + br).normalized(), (bf - br).normalized()]:
				var overlap := _footprint_radius(axis, af, ar) + _footprint_radius(axis, bf, br) - absf(delta.dot(axis))
				if overlap <= 0.0:
					penetration = -1.0
					break
				if overlap < penetration:
					penetration = overlap
					contact_axis = axis if delta.dot(axis) >= 0.0 else -axis
			if penetration <= 0.0:
				continue
			var ma: float = a.def.mass
			var mb: float = b.def.mass
			var tot := ma + mb
			# Limit correction in metres/second, so overlap cannot teleport cars.
			var separation_limit := (2.0 + minf(1.0, maxf(absf(a.v), absf(b.v)) * 0.1)) * dt
			var correction := contact_axis * minf(penetration, separation_limit)
			a.d -= correction.dot(an) * (mb / tot)
			b.d += correction.dot(bn) * (ma / tot)
			a.progress -= correction.dot(at) * (mb / tot) / maxf(0.8, 1.0 - T.curv(ga) * a.d)
			b.progress += correction.dot(bt) * (ma / tot) / maxf(0.8, 1.0 - T.curv(gb) * b.d)
			a.s = T.mod_s(a.progress)
			b.s = T.mod_s(b.progress)
			if across_passes:
				_contact_across(a, b, contact_axis, af, an, bf, bn)
				continue
			var side_contact := absf(contact_axis.dot(an)) > absf(contact_axis.dot(at))
			if side_contact:
				var sg := 1.0 if contact_axis.dot(an) >= 0.0 else -1.0
				var closing := (a.v * sin(a.yaw) + a.lat_v - b.v * sin(b.yaw) - b.lat_v) * sg
				var impulse := clampf(closing * 0.5, 0.0, 4.0)
				a.lat_v -= sg * impulse * (mb / tot)
				b.lat_v += sg * impulse * (ma / tot)
				if closing > 0.0:
					# Stop sustained steering into another body from producing
					# repeated sliding impulses; let the player steer away.
					if a.yaw * sg > 0.0:
						a.yaw = move_toward(a.yaw, 0.0, 2.0 * dt)
					if b.yaw * sg < 0.0:
						b.yaw = move_toward(b.yaw, 0.0, 2.0 * dt)
				emit({"t": "bump", "a": a, "b": b, "side": true})
			else:
				var front := b if contact_axis.dot(at) > 0.0 else a
				var rear := a if front == b else b
				var dv := rear.v - front.v
				if dv > 0.0:
					var rear_mass: float = rear.def.mass
					var front_mass: float = front.def.mass
					var impulse := (1.0 + RACE_RESTITUTION) * dv / (1.0 / rear_mass + 1.0 / front_mass)
					rear.v -= impulse / rear_mass
					front.v += impulse / front_mass
					if dv > 14.0:
						damage(rear, (dv - 14.0) * 0.6, front, "bump", Vector2(0.0, -1.0))
						damage(front, (dv - 14.0) * 0.4, rear, "bump", Vector2(0.0, 1.0))
					if dv > 3.0:
						emit({"t": "bump", "a": rear, "b": front, "dv": dv, "side": false})


## Two cars from opposite passes of a shared road touch: often head-on, so
## exchange momentum in world space (`axis` points from a to b) instead of
## along one lap direction. Closing speed beyond 14 m/s damages both.
func _contact_across(a: CarState, b: CarState, axis: Vector2, af: Vector2, an: Vector2, bf: Vector2, bn: Vector2) -> void:
	var va := af * a.v + an * a.lat_v
	var vb := bf * b.v + bn * b.lat_v
	var closing := (va - vb).dot(axis)
	if closing <= 0.0:
		return
	var ma: float = a.def.mass
	var mb: float = b.def.mass
	var impulse := (1.0 + RACE_RESTITUTION) * closing / (1.0 / ma + 1.0 / mb)
	va -= axis * (impulse / ma)
	vb += axis * (impulse / mb)
	a.v = va.dot(af)
	b.v = vb.dot(bf)
	a.lat_v = clampf((va - af * a.v).dot(an), -6.0, 6.0)
	b.lat_v = clampf((vb - bf * b.v).dot(bn), -6.0, 6.0)
	if closing > 14.0:
		# Blow directions in each car's frame (x right, y forward).
		damage(a, (closing - 14.0) * 0.6, b, "bump", Vector2(-axis.dot(an), -axis.dot(af)))
		damage(b, (closing - 14.0) * 0.6, a, "bump", Vector2(axis.dot(bn), axis.dot(bf)))
	if closing > 3.0:
		emit({"t": "bump", "a": a, "b": b, "dv": closing, "side": false})


func damage(c: CarState, dmg: float, by: CarState, kind: String, dir := Vector2.ZERO) -> void:
	if c.wreck_t > 0.0 or c.finished or c.invuln_t > 0.0:
		return
	c.health -= dmg
	if c.health <= 0.0:
		wreck(c, by, kind, dir)


## `dir` on "hit" and "wreck" events is the way the blow travelled in the
## struck car's road frame: x to the driver's right, y forward. Unit length,
## or zero when the blow has no direction.
func wreck(c: CarState, by: CarState, kind: String, dir := Vector2.ZERO) -> void:
	c.health = 0.0
	c.wreck_t = 2.4
	c.spin_t = 0.0
	c.wrecks += 1
	c.nitro_t = 0.0
	c.shield_t = 0.0
	c.recovery_t = 0.0
	c.chain_hits = 0
	if by != null and by != c:
		by.fans += FANS.wreck
		by.takedowns += 1
	emit({"t": "wreck", "car": c, "by": by, "kind": kind, "dir": dir})


func hit(o: CarState, by: CarState, kind: String, dmg: float, fx: Dictionary, dir := Vector2.ZERO) -> bool:
	if o.finished or o.wreck_t > 0.0:
		return false
	if o.shield_t > 0.0 or o.invuln_t > 0.0:
		emit({"t": "blocked", "car": o, "by": by, "kind": kind, "why": "shield" if o.shield_t > 0.0 else "respawn"})
		return false
	var recovering := o.recovery_t > 0.0
	if recovering:
		dmg *= CombatRules.RECOVERY_DAMAGE_SCALE
		o.chain_hits += 1
	o.health -= dmg
	if pickup_director != null:
		pickup_director.note_hit(o, time)
	if not recovering and not fx.is_empty():
		o.recovery_t = CombatRules.RECOVERY_DURATION
		o.chain_hits = 0  # counts softened hits inside this window only
		emit({"t": "recovery", "car": o})
	if not recovering and fx.get("spin", false):
		o.spin_t = CombatRules.SPIN_DURATION
		o.spin_dir = -1 if rng.randf() < 0.5 else 1
		o.v *= 0.35
		o.hop_v = maxf(o.hop_v, 7.0)
	if not recovering and fx.has("slow"):
		o.v *= fx.slow
	if not recovering and fx.has("stun"):
		o.stun_t = maxf(o.stun_t, fx.stun)
	if not recovering and fx.has("hop"):
		o.hop_v = maxf(o.hop_v, fx.hop)
	if not recovering and fx.has("push"):
		o.lat_v += fx.push
	if by != null and by != o:
		by.fans += FANS.get(kind, 0)
		by.hits += 1
	emit({"t": "hit", "car": o, "by": by, "kind": kind, "dmg": dmg, "recovering": recovering, "dir": dir})
	if o.health <= 0.0:
		wreck(o, by, kind, dir)
	return true


func use_item(c: CarState, back: bool) -> void:
	var status := item_status(c, back)
	if not bool(status.ready):
		emit({"t": "denied", "car": c, "why": status.reason})
		return
	var it: Dictionary = c.slots[0]
	var T := track
	var type: String = it.type
	var used := true
	match type:
		"eagle":
			var tgt: CarState = status.target
			projs.append({"id": _nid(), "kind": "eagle", "owner": c, "s": T.mod_s(c.s + (-5.0 if back else 4.0)), "d": c.d,
				"dir": -1.0 if back else 1.0, "speed": 32.0 if back else maxf(c.v + 25.0, 55.0), "target": tgt, "life": 3.2 if back else 7.0, "born": time})
		"bolt":
			projs.append({"id": _nid(), "kind": "bolt", "owner": c, "s": T.mod_s(c.s + (-4.0 if back else 4.0)), "d": c.d,
				"dir": -1.0 if back else 1.0, "speed": 75.0 if back else maxf(c.v, 0.0) + 85.0, "target": null, "life": 1.5, "born": time})
			it.ammo -= 1
			used = it.ammo <= 0
		"barge":
			for o in cars:
				if o == c or o.finished or o.wreck_t > 0.0:
					continue
				var ds := T.wrap_s(o.s - c.s)
				var dd := o.d - c.d
				var dist := sqrt(ds * ds + dd * dd)
				if dist < 15.0:
					var f := 1.0 - dist / 15.0
					hit(o, c, "barge", 12.0 + 12.0 * f, {"slow": 0.85 - 0.2 * f, "push": (1.0 if dd >= 0.0 else -1.0) * (9.0 + 9.0 * f)}, Vector2(dd, ds).normalized())
			emit({"t": "barge", "car": c})
		"mine":
			if back:
				mines.append({"id": _nid(), "owner": c, "s": T.mod_s(c.s - 6.0), "d": c.d, "fly": 0.0, "fly0": 0.0, "vs": 0.0, "life": 45.0, "arm": 0.4, "born": time})
			else:
				mines.append({"id": _nid(), "owner": c, "s": T.mod_s(c.s + 4.0), "d": c.d, "fly": 0.7, "fly0": 0.7, "vs": maxf(c.v, 10.0) + 40.0, "life": 45.0, "arm": 0.4, "born": time})
		"shock":
			var lead: CarState = status.target
			var lanes := [-minf(7.0, hw - 1.0), 0.0, minf(7.0, hw - 1.0)]
			for i in range(2, 0, -1):
				var j := rng.randi_range(0, i)
				var tmp = lanes[i]
				lanes[i] = lanes[j]
				lanes[j] = tmp
			for k in 3:
				domes.append({"id": _nid(), "owner": c, "s": T.mod_s(lead.s + 110.0 + k * 45.0), "d": lanes[k] + (rng.randf() - 0.5) * 2.0,
					"r": 4.8, "warn": 1.0, "life": 9.0, "hit_set": {}})
			emit({"t": "shock", "car": c, "target": lead})
		"nitro":
			c.nitro_t = CombatRules.NITRO_DURATION
			c.nitro_duration = CombatRules.NITRO_DURATION
			c.nitro_from_drift = false
			emit({"t": "nitro", "car": c, "back": false})
		"shield":
			c.shield_t = CombatRules.SHIELD_DURATION
			emit({"t": "shield", "car": c})
		"repair":
			c.health = c.max_hp
			emit({"t": "repair", "car": c})
	if used or type == "bolt":
		if pickup_director != null:
			pickup_director.note_use(c, type, time)
		emit({"t": "fire", "car": c, "type": type, "back": back})
	if used:
		c.slots.pop_front()


func item_status(c: CarState, back := false, kind := "") -> Dictionary:
	return CombatRules.item_status(self, c, back, kind)


## Whether an item can be used backwards (the lower fire button).
func has_back(kind: String) -> bool:
	return kind in CombatRules.DIRECTIONAL


func boost_status(c: CarState) -> String:
	return CombatRules.boost_status(self, c)


func incoming_threat(c: CarState) -> Dictionary:
	return CombatRules.incoming(self, c)


func has_pickup_room(c: CarState) -> bool:
	return c.slots.size() < 3 or CombatRules.replaceable_slot(self, c) >= 0


func pickup_slot(c: CarState, kind: String) -> int:
	return CombatRules.pickup_slot(self, c, kind)


func discard_item(c: CarState, item: Dictionary) -> bool:
	if not CombatRules.phase_reason(self, c).is_empty():
		return false
	for i in c.slots.size():
		if is_same(item, c.slots[i]):
			var kind: String = item.type
			c.slots.remove_at(i)
			emit({"t": "discard", "car": c, "type": kind})
			return true
	return false


func use_skill_boost(c: CarState) -> bool:
	var why := CombatRules.boost_status(self, c)
	if not why.is_empty():
		emit({"t": "denied", "car": c, "why": why})
		return false
	c.skill_charge = 0.0
	c.skill_boosts += 1
	c.nitro_t = CombatRules.DRIFT_BOOST_DURATION
	c.nitro_duration = CombatRules.DRIFT_BOOST_DURATION
	c.nitro_from_drift = true
	if pickup_director != null:
		pickup_director.note_mastery_boost(c, time)
	emit({"t": "drift_boost", "car": c})
	return true


func update_pickups(dt: float) -> void:
	var T := track
	var lap := T.L
	var half := lap * 0.5
	# Who can collect this tick, and where: none of it changes while pickups
	# are taken (taking one changes slots only), so it is read once per car
	# instead of once per car per pickup. Where a pass runs alongside the
	# other, the car's world position is found the first time it is needed.
	var n := cars.size()
	var open := PackedByteArray()
	var cs := PackedFloat64Array()
	var cd := PackedFloat64Array()
	open.resize(n)
	cs.resize(n)
	cd.resize(n)
	var world: Array = []
	world.resize(n)
	for ci in n:
		var c := cars[ci]
		open[ci] = 0 if (c.wreck_t > 0.0 or c.finished) else 1
		cs[ci] = c.s
		cd[ci] = c.d
	for p: Dictionary in pickups:
		if not bool(p.get("active", true)):
			continue
		if not p.alive:
			if not bool(p.get("respawn", true)):
				continue
			p.t -= dt
			if p.t <= 0.0:
				p.alive = true
				emit({"t": "pickup_back", "p": p})
			continue
		var ps: float = p.s
		var pd: float = p.d
		# On a joined road a pickup may lie on the other carriageway, where the
		# cars of the other pass run at their own s: they meet it in the world.
		var at := Vector3.INF
		if absf(pd) > hw and T.joined(ps):
			at = T.pos(ps, pd)
		for ci in n:
			if open[ci] == 0:
				continue
			var c := cars[ci]
			# |wrap_s(c.s - p.s)| < 3.2, inline: the same arithmetic as RaceTrack.wrap_s.
			var gap := fmod(cs[ci] - ps, lap)
			if gap > half:
				gap -= lap
			elif gap < -half:
				gap += lap
			var near := c.via == 0 and absf(gap) < 3.2 and absf(cd[ci] - pd) < 2.6
			if not near and at != Vector3.INF:
				if world[ci] == null:
					# false: not alongside the other pass; else where it is.
					world[ci] = T.pos(T.geo(c.s, c.via), c.d) if (T.joined(c.s) or c.via > 0) else false
				if world[ci] is Vector3:
					var here: Vector3 = world[ci]
					near = Vector2(here.x - at.x, here.z - at.z).length() < 2.9 and absf(here.y - at.y) < 2.0
			if near:
				var slot := pickup_slot(c, str(p.type))
				if slot < 0:
					continue
				p.alive = false
				p.t = 2.0
				var item := {"type": p.type, "ammo": int(Data.PW[p.type].ammo)}
				var replaced := ""
				if slot < c.slots.size():
					replaced = str(c.slots[slot].type)
					c.slots[slot] = item
				else:
					c.slots.append(item)
				if pickup_director != null:
					pickup_director.note_pickup(c, str(p.type), time, bool(p.get("adaptive", false)))
				emit({"t": "pickup", "car": c, "type": p.type, "p": p, "slot": slot, "replaced": replaced})
				break


func update_projs(dt: float) -> void:
	var T := track
	var i := projs.size() - 1
	while i >= 0:
		if i >= projs.size():
			i = projs.size() - 1
			continue
		var p: Dictionary = projs[i]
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
			for o in cars:
				if o == p.owner or o.finished or o.wreck_t > 0.0:
					continue
				var ds: float = T.wrap_s(o.s - p.s) * float(p.dir)
				if ds > 0.0 and ds < bd and absf(o.d - p.d) < 6.0:
					bd = ds
					best = o
			# Counterplay: a bolt fired at an eagle hunting its owner leans
			# hard toward it; shooting it down is the defence against one.
			var prey := _eagle_to_intercept(p)
			if not prey.is_empty():
				p.d += clampf(float(prey.d) - p.d, -INTERCEPT_STEER * dt, INTERCEPT_STEER * dt)
			elif best != null:
				p.d += clampf(best.d - p.d, -5.0 * dt, 5.0 * dt)
		p.d = clampf(p.d, -hw + 1.0, hw - 1.0)
		for o in cars:
			if o == p.owner or o.finished or o.wreck_t > 0.0:
				continue
			if absf(T.wrap_s(o.s - p.s)) < 3.2 and absf(o.d - p.d) < 2.3:
				# A shot arrives along its flight; the sideways part is where it struck.
				var blow := Vector2(o.d - p.d, 3.2 * float(p.dir)).normalized()
				if p.kind == "eagle":
					hit(o, p.owner, "eagle", 34.0, {"spin": true}, blow)
				else:
					hit(o, p.owner, "bolt", 11.0, {"slow": 0.86, "push": (1.0 if o.d - p.d >= 0.0 else -1.0) * 3.0}, blow)
				emit({"t": "boom", "kind": p.kind, "s": p.s, "d": p.d, "hit_car": o})
				dead = true
				break
		if not dead:
			for j in range(mines.size() - 1, -1, -1):
				var m: Dictionary = mines[j]
				if m.fly > 0.0:
					continue
				if absf(T.wrap_s(m.s - p.s)) < 2.6 and absf(m.d - p.d) < 2.6:
					mines.remove_at(j)
					emit({"t": "boom", "kind": "mine", "s": m.s, "d": m.d})
					emit({"t": "boom", "kind": p.kind, "s": p.s, "d": p.d})
					dead = true
					break
		if not dead:
			for j in range(projs.size() - 1, -1, -1):
				var q: Dictionary = projs[j]
				# Dictionary == compares contents; identity is what is meant here.
				if is_same(q, p) or q.dir == p.dir:
					continue
				if absf(T.wrap_s(q.s - p.s)) < 3.5 and absf(q.d - p.d) < 2.6:
					emit({"t": "boom", "kind": q.kind, "s": q.s, "d": q.d})
					emit({"t": "boom", "kind": p.kind, "s": p.s, "d": p.d})
					for pair in [[p, q], [q, p]]:
						var shot: Dictionary = pair[0]
						var eagle: Dictionary = pair[1]
						if shot.kind == "bolt" and eagle.kind == "eagle" and eagle.target == shot.owner and eagle.owner != shot.owner:
							shot.owner.fans += FANS.intercept
							emit({"t": "intercept", "car": shot.owner, "by": eagle.owner, "s": eagle.s, "d": eagle.d})
					projs.remove_at(j)
					if j < i:
						i -= 1
					dead = true
					break
		if not dead and p.life <= 0.0:
			dead = true
			emit({"t": "fizzle", "kind": p.kind, "s": p.s, "d": p.d})
		if dead:
			for k in range(projs.size() - 1, -1, -1):
				if is_same(projs[k], p):
					projs.remove_at(k)
					break
		i -= 1


const INTERCEPT_STEER := 30.0   # m/s sideways: enough to cross a lane in time
const INTERCEPT_RANGE := 90.0


## The nearest eagle that hunts this bolt's owner and flies toward the bolt.
func _eagle_to_intercept(bolt: Dictionary) -> Dictionary:
	var found := {}
	var nearest := INTERCEPT_RANGE
	for q: Dictionary in projs:
		if q.kind != "eagle" or q.target != bolt.owner or q.owner == bolt.owner or q.dir == bolt.dir:
			continue
		var ahead: float = track.wrap_s(float(q.s) - float(bolt.s)) * float(bolt.dir)
		if ahead > -3.5 and ahead < nearest:
			nearest = ahead
			found = q
	return found


func update_mines(dt: float) -> void:
	var T := track
	for i in range(mines.size() - 1, -1, -1):
		var m: Dictionary = mines[i]
		if m.fly > 0.0:
			m.fly -= dt
			m.s = T.mod_s(m.s + m.vs * dt)
			continue
		m.life -= dt
		m.arm -= dt
		if m.life <= 0.0:
			mines.remove_at(i)
			continue
		if m.arm > 0.0:
			continue
		for o in cars:
			if (o == m.owner and time - m.born < 2.5) or o.finished or o.wreck_t > 0.0:
				continue
			if absf(T.wrap_s(o.s - m.s)) < 2.5 and absf(o.d - m.d) < 2.1:
				hit(o, m.owner, "mine", 26.0, {"hop": 7.5, "slow": 0.5, "stun": 1.0}, Vector2(o.d - m.d, -2.5).normalized())
				emit({"t": "boom", "kind": "mine", "s": m.s, "d": m.d, "hit_car": o})
				mines.remove_at(i)
				break
	if mines.size() > 24:
		mines.pop_front()


func update_domes(dt: float) -> void:
	var T := track
	for i in range(domes.size() - 1, -1, -1):
		var dm: Dictionary = domes[i]
		if dm.warn > 0.0:
			dm.warn -= dt
			continue
		dm.life -= dt
		if dm.life <= 0.0:
			domes.remove_at(i)
			continue
		for o in cars:
			if dm.hit_set.has(o.id) or o.finished or o.wreck_t > 0.0:
				continue
			var ds: float = T.wrap_s(o.s - dm.s)
			var dd: float = o.d - dm.d
			if ds * ds + dd * dd < dm.r * dm.r:
				dm.hit_set[o.id] = true
				hit(o, dm.owner, "shock", 20.0, {"stun": 2.2, "slow": 0.6}, Vector2(dd, ds).normalized())
				emit({"t": "zap", "dome": dm, "car": o})


# ---------------------------------------------------------------- AI
func ai_drive(c: CarState, dt: float) -> void:
	var ai := c.ai
	var T := track
	ai.plan_t -= dt
	ai.t -= dt
	if ai.plan_t <= 0.0:
		ai.plan_t = PLAN_INTERVAL
		if time <= dt * 1.5:
			# Every bot plans on the first tick, then each keeps its own
			# phase of the 0.1 s cadence (by car id): the look-ahead scans
			# fall on different ticks instead of all on one. Same rate, same
			# plan; seeded and identical on every peer.
			ai.plan_t += float(c.id % PLAN_PHASES) * dt
		var a_lat: float = c.def.grip * 22.0 * 0.93 * (0.93 if wet else 1.0)
		var v_t: float = c.def.vmax * c.vmax_mul * (1.3 if c.nitro_t > 0.0 else 1.0) * (0.55 if c.stun_t > 0.0 else 1.0)
		# The slowest bend within 240 m sets the target speed. No bend ahead
		# is sharper than `sharpest` (RaceTrack.curv_bound), so where even it
		# could not pull the target below what it is, the scan is skipped,
		# and it stops as soon as the bends left cannot either. Same answer.
		var sharpest := T.curv_bound(c.s, 240.0)
		if sharpest >= 1e-4:
			var floor_v2 := a_lat / sharpest * NO_LOWER
			var x := 0.0
			while x <= 240.0 and sqrt(floor_v2 + 2.0 * 19.0 * x) * NO_LOWER < v_t:
				var k := absf(T.curv(c.s + x))
				if k >= 1e-4:
					var vc := sqrt(a_lat / k)
					var allow := sqrt(vc * vc + 2.0 * 19.0 * x)
					if allow < v_t:
						v_t = allow
				x += 6.0
		ai.v_t = v_t
		var ka := 0.0
		for xx: float in LINE_LOOK:
			ka += T.curv(c.s + xx)
		ka /= 5.0
		var d_t := clampf(ka * 900.0, -1.0, 1.0) * (hw - 3.5) * ai.line_amt + ai.lane_bias
		if c.slots.size() < 3:
			var bp = null
			var bd := 80.0
			var lap := T.L
			var cs := c.s
			for p: Dictionary in pickups:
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
		for m in mines:
			if m.fly <= 0.0:
				d_t = _avoid(c, d_t, m.s, m.d, 3.0)
		for dm in domes:
			d_t = _avoid(c, d_t, dm.s, dm.d, dm.r + 0.5)
		for o in cars:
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
		if track.sprint and c.finished:
			ai.v_t = 0.0
	c.ctrl.gas = c.v < ai.v_t - 0.5
	c.ctrl.brake = c.v > ai.v_t + 3.0
	var v := maxf(c.v, 3.0)
	var k := T.curv(T.geo(c.s, c.via))
	var lk := maxf(10.0, v * 0.6)
	var yaw_des := atan2(ai.d_t - c.d, lk)
	var dsdt := c.v * cos(c.yaw) / maxf(0.8, 1.0 - k * c.d)
	var c_max := minf(0.12, c.def.grip * 22.0 * (0.93 if wet else 1.0) / (v * v))
	var c_need := ((yaw_des - c.yaw) / 0.3 + k * dsdt + BOT_ASSIST * c.yaw * minf(1.0, v / 10.0)) / v
	c.ctrl.steer = clampf(c_need / c_max, -1.0, 1.0)
	if ai.t <= 0.0:
		ai.t = (0.35 + rng.randf() * 0.6) * diff.react * ai.react
		if not c.finished and not tutorial:
			ai_weapons(c)


func _avoid(c: CarState, d_t: float, hs: float, hd: float, rad: float) -> float:
	var ds := track.wrap_s(hs - c.s)
	if ds > 0.0 and ds < 70.0 and absf(hd - d_t) < rad:
		return hd + (-rad - 1.0 if hd > 0.0 else rad + 1.0)
	return d_t


func ai_weapons(c: CarState) -> void:
	if c.skill_charge >= 1.0 and c.nitro_t <= 0.1 and c.v > 18.0 and absf(track.curv(c.s + 40.0)) < 1.0 / 160.0 and CombatRules.phase_reason(self, c).is_empty():
		use_skill_boost(c)
	if c.slots.is_empty() or not started:
		return
	var it: Dictionary = c.slots[0]
	var T := track
	var r := rng.randf()
	var aim: float = diff.aim
	var ahead := car_ahead(c, 260.0)
	var behind := car_behind(c, 80.0)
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
			var threat := incoming_threat(c)
			if not fire and not threat.is_empty() and float(threat.eta) < 2.0 and not bool(threat.shielded) and r < 0.85 * aim:
				fire = true
				back = bool(threat.behind)
		"barge":
			var n := 0
			for o in cars:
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
			var lead := leader()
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
			for p in projs:
				if p.target == c or (p.owner != c and absf(T.wrap_s(p.s - c.s)) < 30.0):
					threat = true
			if threat or (c.health < c.max_hp * 0.5 and r < 0.25) or r < 0.04:
				fire = true
		"repair":
			if c.health < c.max_hp * 0.45:
				fire = true
	if fire:
		use_item(c, back)
	elif c.slots.size() >= 2 and r > 0.9:
		c.slots.push_back(c.slots.pop_front())


## Estimated finishing times for cars still racing when results are shown.
func estimate() -> void:
	for c in cars:
		if c.finished:
			c.est = c.finish_time
			continue
		var remain := distance - c.progress
		var avg := maxf(18.0, c.progress / maxf(1.0, time))
		c.est = time + remain / avg
