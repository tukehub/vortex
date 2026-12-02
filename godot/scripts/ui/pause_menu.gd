class_name PauseMenu
extends RefCounted
## The pause overlay both race modes share: a dimmed screen that keeps
## processing while the tree is paused, a centred panel, the title and the
## resume button. Each mode adds its own buttons to `column`, then quit_button().

var root: Control
var safe: Control
var box: PanelContainer
var column: VBoxContainer


## `half`: the panel's half size; `resume` runs on the resume button.
static func build(layer: CanvasLayer, half: Vector2, resume: Callable, title_gap := 0.0) -> PauseMenu:
	var m := PauseMenu.new()
	m.root = Control.new()
	m.root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	m.root.theme = UiTheme.theme()
	m.root.visible = false
	m.root.process_mode = Node.PROCESS_MODE_ALWAYS
	layer.add_child(m.root)
	m.root.add_child(UiTheme.shade(0.7))
	m.safe = UiTheme.safe_area(m.root)
	m.box = UiTheme.panel(22)
	m.box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	m.box.offset_left = -half.x
	m.box.offset_right = half.x
	m.box.offset_top = -half.y
	m.box.offset_bottom = half.y
	m.safe.add_child(m.box)
	m.column = VBoxContainer.new()
	m.column.add_theme_constant_override("separation", 12)
	m.column.alignment = BoxContainer.ALIGNMENT_CENTER
	m.box.add_child(m.column)
	m.column.add_child(UiTheme.headline(Data.t("pause.title"), 64))
	if title_gap > 0.0:
		m.column.add_child(UiTheme.spacer(title_gap))
	var b_resume := UiTheme.button(Data.t("pause.resume"), UiTheme.CYAN.darkened(0.4))
	b_resume.pressed.connect(func() -> void: Sfx.ui_click(); resume.call())
	m.column.add_child(b_resume)
	return m


## Back to the menu, unpaused and silent: the last button of every pause menu.
func quit_button(tree: SceneTree) -> Button:
	var b := UiTheme.button(Data.t("pause.quit"))
	b.pressed.connect(func() -> void:
		Sfx.ui_back()
		tree.paused = false
		Sfx.stop_loops()
		Game.goto("menu"))
	column.add_child(b)
	return b
