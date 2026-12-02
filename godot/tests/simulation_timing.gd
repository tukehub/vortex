extends Node

func _ready() -> void:
	var dt := FixedStep.DT
	var clock := FixedStep.new()
	var debt := 0.0
	var steps := 0
	var dropped := 0.0
	# Ordinary render frames must advance at the simulation's usual 60 Hz.
	for i in 60:
		var ticks := clock.race_ticks(debt, dt)
		debt = clock.debt
		steps += ticks
		dropped += clock.dropped
	assert(steps == 60 and absf(debt) < 0.00001 and dropped == 0.0, "normal frames must retain one fixed tick per frame")

	# 30 and 20 FPS still run in real time: two and three ticks per frame.
	for frame: Array in [[1.0 / 30.0, 2], [1.0 / 20.0, 3]]:
		debt = 0.0
		for i in 20:
			var ticks := clock.race_ticks(debt, float(frame[0]))
			debt = clock.debt
			assert(ticks == int(frame[1]) and clock.dropped < 0.00001, "slow steady frames must keep real time")

	var track := RaceTrack.load_city("tirane")
	var race := Race.new(track, {"seed": 17})
	race.started = true
	# Pausing after an input was latched but before a tick must not fire an
	# unexpected powerup when the race resumes.
	var scene := RaceScene.new()
	scene.player = race.player
	race.player.ctrl.fire = true
	race.player.ctrl.back = true
	race.player.ctrl.cycle = true
	race.player.ctrl.select = 2
	race.player.ctrl.gas = true
	race.player.ctrl.brake = true
	race.player.ctrl.steer = 0.8
	race.player.ctrl.boost = true
	race.player.ctrl.discard = {"type": "repair", "ammo": 1}
	scene._clear_pending_actions()
	assert(not race.player.ctrl.fire and not race.player.ctrl.back and not race.player.ctrl.cycle and race.player.ctrl.select == 0, "pause must clear pending one-shot controls")
	assert(not race.player.ctrl.gas and not race.player.ctrl.brake and race.player.ctrl.steer == 0.0, "pause must clear continuous driving controls")
	assert(not race.player.ctrl.boost and race.player.ctrl.discard.is_empty(), "pause must clear earned boost and exact-item discard")
	scene.free()

	# A 5 FPS frame runs three ticks and sheds the rest: the race slows down
	# instead of the car jumping twelve ticks in one rendered frame.
	debt = 0.0
	for i in 10:
		var ticks := clock.race_ticks(debt, 0.2)
		debt = clock.debt
		assert(ticks == 3 and absf(clock.dropped - 0.15) < 0.00001, "200 ms must produce three fixed steps and shed the remainder")
		for tick in ticks:
			race.step(dt)
	assert(absf(race.time - 0.5) < 0.0001 and debt < dt, "race clock must advance half a second across ten 200 ms frames")

	# A long stall is bounded the same way and leaves no backlog to fast-forward.
	var overloaded := clock.race_ticks(0.02, 2.0)
	assert(overloaded == 3, "catch-up steps must stay bounded")
	assert(absf(clock.dropped - 118.0 * dt) < 0.00001, "whole ticks beyond the catch-up limit must be discarded")
	assert(clock.debt < dt, "only the sub-tick remainder may survive a stall")
	var after := clock.race_ticks(clock.debt, dt)
	assert(after == 1, "the frame after a stall must run at normal speed")
	# Arena retains at most one catch-up tick after a stall. The next
	# zero-elapsed frame runs the retained tick and resets the debt.
	clock.debt = 0.0
	assert(clock.arena_ticks(0.1) == 3 and clock.debt == dt, "arena must cap the stall and retain one tick")
	assert(clock.arena_ticks(0.0) == 1 and clock.debt == 0.0, "arena must consume its retained tick")
	assert(is_equal_approx(FixedStep.finish_scale(0.7), 0.3), "slow motion holds through 0.7 seconds")
	assert(is_equal_approx(FixedStep.finish_scale(1.2), 1.0), "slow motion ends after 1.2 seconds")
	print("SIMULATION TIMING: 60 Hz, real time down to 20 FPS, bounded stalls passed")
	get_tree().quit()
