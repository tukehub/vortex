class_name WorldBuild
extends RefCounted
## Let the loading screen draw between parts of either world build.


static func stage(owner: Node, staged: bool, progress: float) -> void:
	if staged:
		Game.report_build(progress)
		await owner.get_tree().process_frame
