class_name PauseMenu
extends Control
## Pause overlay shared by both game modes. Each scene owns its pause policy.

var panel: Control
var controls_panel: Control
var column: VBoxContainer
var _safe: Control
var _offline_actions: Array[Control] = []


func setup(layer: CanvasLayer, half_size: Vector2, resume: Callable, title_gap := 0) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiTheme.theme()
	hide()
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer.add_child(self)
	add_child(UiTheme.shade(0.7))
	_safe = UiTheme.safe_area(self)
	panel = UiTheme.panel(22)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.offset_left = -half_size.x
	panel.offset_right = half_size.x
	panel.offset_top = -half_size.y
	panel.offset_bottom = half_size.y
	_safe.add_child(panel)
	column = VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(column)
	column.add_child(UiTheme.headline(Data.t("pause.title"), 64))
	if title_gap > 0:
		column.add_child(UiTheme.spacer(title_gap))
	var button := UiTheme.button(Data.t("pause.resume"), UiTheme.CYAN.darkened(0.4))
	button.pressed.connect(func() -> void:
		Sfx.ui_click()
		resume.call())
	column.add_child(button)


func add_offline_action(control: Control) -> void:
	column.add_child(control)
	_offline_actions.append(control)


func add_quit() -> void:
	var button := UiTheme.button(Data.t("pause.quit"))
	button.pressed.connect(func() -> void:
		Sfx.ui_back()
		get_tree().paused = false
		Sfx.stop_loops()
		Game.goto("menu"))
	column.add_child(button)


func add_control_settings() -> void:
	controls_panel = UiTheme.panel(22)
	controls_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	controls_panel.offset_left = 40
	controls_panel.offset_right = -40
	controls_panel.offset_top = 20
	controls_panel.offset_bottom = -20
	_safe.add_child(controls_panel)
	var margins := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margins.add_theme_constant_override("margin_" + side, 16)
	controls_panel.add_child(margins)
	var settings_column := VBoxContainer.new()
	settings_column.add_theme_constant_override("separation", 12)
	margins.add_child(settings_column)
	settings_column.add_child(UiTheme.headline(Data.t("controls.title"), 40, UiTheme.TEXT, HORIZONTAL_ALIGNMENT_LEFT))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	settings_column.add_child(scroll)
	var settings_panel := preload("res://scripts/ui/control_settings.gd").new()
	settings_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(settings_panel)
	var back := UiTheme.button(Data.t("pause.back"))
	back.pressed.connect(close_control_settings)
	settings_column.add_child(back)
	controls_panel.hide()


func open_control_settings() -> void:
	panel.hide()
	controls_panel.show()
	Sfx.ui_click()


func close_control_settings() -> void:
	Settings.save()
	show_main()
	Sfx.ui_back()


func show_main(online := false) -> void:
	if controls_panel != null:
		controls_panel.hide()
	panel.show()
	for control in _offline_actions:
		control.visible = not online
