class_name LoadingRing
extends Control
## The game's badge inside a progress ring, for the corner of the loading
## screen. `target` is the real loading progress (0..1); the drawn arc eases
## toward it so it never jumps, and between real steps it keeps creeping
## toward the next one, slower the longer the wait and never past a share of
## what is left, so it moves on every frame the screen draws. A short bright
## sweep turns round the track; the percentage reads beside the ring, and
## `bar_fill` (a full-width strip along the screen's foot) follows the arc.

const LOGO := preload("res://assets/icon.png")
const MASK := preload("res://shaders/circle_mask.gdshader")
const RING_WIDTH := 7.0
const EASE := 6.0
const SPIN := 2.4
## Between real steps the arc creeps up to CREEP of what is left, reaching
## most of it after CREEP_TIME seconds, never slower than MIN_SPEED.
const CREEP := 0.35
const CREEP_TIME := 2.5
const MIN_SPEED := 0.03

var target := 0.0
var shown := 0.0
var _spin := 0.0
var _held := 0.0
var _logo: TextureRect
## A strip whose anchor_right follows the arc (the loading screen's bar).
var bar_fill: Control


func _init(size_px := 132.0) -> void:
	custom_minimum_size = Vector2(size_px, size_px)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_logo = TextureRect.new()
	_logo.texture = LOGO
	_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = MASK
	_logo.material = mat
	add_child(_logo)
	resized.connect(_layout)
	_layout()


func _layout() -> void:
	var inset := RING_WIDTH * 2.2
	_logo.position = Vector2(inset, inset)
	_logo.size = size - Vector2(inset, inset) * 2.0


## Moves the ring toward `value`; it never runs backwards.
func set_progress(value: float) -> void:
	var v := clampf(value, 0.0, 1.0)
	if v > target:
		target = v
		_held = 0.0


func _process(dt: float) -> void:
	advance(dt)


func advance(dt: float) -> void:
	_held += dt
	var ahead := 0.0 if target >= 1.0 else (1.0 - target) * CREEP * (1.0 - exp(-_held / CREEP_TIME))
	var goal := minf(1.0, target + ahead)
	shown = maxf(shown, move_toward(shown, goal, maxf(dt * EASE * (goal - shown), dt * MIN_SPEED)))
	_spin = fmod(_spin + dt * SPIN, TAU)
	if bar_fill != null:
		bar_fill.anchor_right = shown
	queue_redraw()


## The percentage the ring shows.
func percent() -> int:
	return floori(shown * 100.0 + 0.001)


func _draw() -> void:
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.5 - RING_WIDTH * 0.5
	draw_circle(c, r + RING_WIDTH * 0.5, Color(0.0, 0.0, 0.0, 0.35))
	draw_arc(c, r, 0.0, TAU, 96, Color(1, 1, 1, 0.12), RING_WIDTH, true)
	var start := -PI * 0.5
	if shown > 0.001:
		draw_arc(c, r, start, start + TAU * shown, maxi(8, int(96 * shown)), UiTheme.CYAN, RING_WIDTH, true)
	# A short bright sweep running round the track.
	draw_arc(c, r, _spin, _spin + 0.5, 12, Color(1, 1, 1, 0.55), RING_WIDTH * 0.45, true)
	# The percentage, to the ring's left.
	var font := UiTheme.body_bold()
	var text := "%d%%" % percent()
	var size_px := 34
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_RIGHT, -1, size_px).x
	draw_string(font, Vector2(-w - 18.0, c.y + size_px * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, Color(1, 1, 1, 0.92))
