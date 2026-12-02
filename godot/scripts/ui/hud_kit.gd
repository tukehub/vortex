class_name HudKit
extends RefCounted
## Pieces the race and arena HUDs share.


## A label lands big and settles: points feel like they hit.
static func punch(label: Control) -> void:
	label.pivot_offset = label.size * 0.5
	label.scale = Vector2.ONE * 1.45
	label.create_tween().tween_property(label, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## The press-and-hold bar under each item slot: `fraction` full under slot
## `index`, empty under the others.
static func hold_bars(bars: Array[ColorRect], slots: Array[Button], index: int, fraction: float) -> void:
	for i in bars.size():
		bars[i].position = Vector2(4, slots[i].size.y - 6)
		bars[i].size = Vector2(maxf(0.0, slots[i].size.x - 8) * (fraction if i == index else 0.0), 3)


## Feed lines carry their seconds left in meta "ttl": count down, fade over
## the last 0.4 s, then go.
static func tick_feed(feed: Container, dt: float) -> void:
	if feed.get_child_count() == 0:
		return
	for line in feed.get_children():
		var ttl := float(line.get_meta("ttl")) - dt
		line.set_meta("ttl", ttl)
		if ttl <= 0.0:
			feed.remove_child(line)
			line.queue_free()
		elif ttl < 0.4:
			(line as CanvasItem).modulate.a = ttl / 0.4


## One item slot: a 72 x 58 button whose icon fills 40 px, pressing it calls
## `on_pressed` with `index`, and the hold bar drawn inside it (hold_bars).
static func slot_button(row: Container, index: int, on_pressed: Callable, slots: Array[Button], bars: Array[ColorRect]) -> Button:
	var button := UiTheme.button("")
	button.custom_minimum_size = Vector2(72, 58)
	button.expand_icon = true
	button.add_theme_constant_override("icon_max_width", 40)
	button.pressed.connect(func() -> void: on_pressed.call(index))
	row.add_child(button)
	slots.append(button)
	var hold_bar := ColorRect.new()
	hold_bar.color = UiTheme.CYAN
	hold_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(hold_bar)
	bars.append(hold_bar)
	return button
