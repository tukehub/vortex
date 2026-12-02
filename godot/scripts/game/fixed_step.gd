class_name FixedStep
extends RefCounted
## Offline simulation clocks share a tick rate and a per-frame catch-up budget.
## The race keeps a fractional tick after a stall. The arena carries up to one
## full tick into the next frame, as it did before the clocks were shared.

const DT := 1.0 / 60.0
const MAX_STEPS := 3
const FINISH_SLOW_SCALE := 0.3
const FINISH_SLOW_HOLD := 0.7
const FINISH_SLOW_EASE := 0.5

var debt := 0.0
var dropped := 0.0


func race_ticks(accumulator: float, elapsed: float) -> int:
	var total := maxf(0.0, accumulator) + maxf(0.0, elapsed)
	var whole := int(floor((total + 0.000000001) / DT))
	var steps := mini(MAX_STEPS, whole)
	debt = maxf(0.0, total - whole * DT)
	dropped = (whole - steps) * DT
	return steps


func arena_ticks(elapsed: float) -> int:
	debt += elapsed
	var steps := 0
	while debt >= DT and steps < MAX_STEPS:
		debt -= DT
		steps += 1
	debt = minf(debt, DT)
	return steps


## Slow motion at the end of a race or round, then a smooth return to full speed.
static func finish_scale(since: float) -> float:
	var back := clampf((since - FINISH_SLOW_HOLD) / FINISH_SLOW_EASE, 0.0, 1.0)
	return lerpf(FINISH_SLOW_SCALE, 1.0, back * back * (3.0 - 2.0 * back))
