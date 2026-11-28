extends Node
## Race page captures (needs Vulkan; lavapipe works). Not in run_tests.
##   SHOTS=/abs/dir godot --path godot --rendering-method mobile \
##       --resolution 1280x720 res://tests/menu_backdrop_visual.tscn
## Writes menu_race_<city>.png: the race page with each city's photograph
## behind the car on its podium, the city picker and the car picker, and
## menu_title.png for the garage as it was.

func _ready() -> void:
	Sfx.enabled = false
	Quality.adaptive_enabled = false
	Quality.set_preset(OS.get_environment("QUALITY") if OS.get_environment("QUALITY") != "" else "high")
	var menu: Menu = load("res://scenes/menu.tscn").instantiate()
	add_child(menu)
	var out := OS.get_environment("SHOTS")
	await _settle()
	if out != "":
		get_viewport().get_texture().get_image().save_png("%s/menu_title.png" % out)
	menu.show_page("race")
	var models := ["gt", "sprint", "kombi", "gepard", "gt", "gepard"]
	var k := 0
	for city: String in Data.available_cities():
		Game.race_opts.city = city
		menu._choose("model", models[k % models.size()])
		menu._set_garage_car(menu.garage_choice("paint"))
		menu._refresh_city()
		menu._refresh_race_car()
		k += 1
		await _settle()
		if out != "":
			get_viewport().get_texture().get_image().save_png("%s/menu_race_%s.png" % [out, city])
	print("MENU BACKDROP VISUAL: done")
	get_tree().quit()


func _settle() -> void:
	for i in 30:
		await get_tree().process_frame
