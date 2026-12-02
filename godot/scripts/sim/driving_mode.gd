class_name DrivingMode
extends RefCounted
## The simulation queries used by the shared driving controls. Each mode
## keeps its own state and combat policy.


func has_started() -> bool:
	return false


func leader() -> CarState:
	return null


func has_back(_kind: String) -> bool:
	return false


func item_status(_car: CarState, _backward := false, _kind := "") -> Dictionary:
	return {"ready": false, "reason": "not_started"}


## Arena inherits this because drift boost is a race-only mechanic.
func boost_status(_car: CarState) -> String:
	return "charge"
