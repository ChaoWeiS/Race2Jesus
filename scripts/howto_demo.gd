class_name HowtoDemo
extends Control
## Little looping animation on the instructions card: a runner taps L, R, L, R up to a
## hurdle, both buttons light up and it jumps over.

const LOOP := 3.2
var color := Color("4d96ff")
var _t := 0.0


func _ready() -> void:
	custom_minimum_size = Vector2(560, 330)


func _process(delta: float) -> void:
	_t = fmod(_t + delta, LOOP)
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var ground := 235.0
	var hurdle_x := w * 0.58
	draw_rect(Rect2(0, ground, w, 8), Color("e07a4f"))
	draw_line(Vector2(0, ground), Vector2(w, ground), Color.WHITE, 3.0)

	# hurdle
	var hh := 80.0
	for x in [hurdle_x - 16.0, hurdle_x + 16.0]:
		draw_rect(Rect2(x - 5, ground - hh, 10, hh), UI.INK)
	var bar := Rect2(hurdle_x - 30, ground - hh - 8, 60, 16)
	draw_rect(bar.grow(2.5), UI.INK)
	draw_rect(bar, Color.WHITE)
	draw_rect(Rect2(bar.position, Vector2(15, 16)), UI.RED)
	draw_rect(Rect2(bar.position + Vector2(30, 0), Vector2(15, 16)), UI.RED)

	# runner: run up (0-1.4s), jump (1.4-2.1s), run on (2.1-3.2s)
	var run_end := 1.4
	var jump_end := 2.1
	var x0 := 60.0
	var x_before := hurdle_x - 95.0
	var x_after := hurdle_x + 95.0
	var x: float
	var y := 0.0
	var jumping := false
	if _t < run_end:
		x = lerpf(x0, x_before, _t / run_end)
	elif _t < jump_end:
		var k := (_t - run_end) / (jump_end - run_end)
		x = lerpf(x_before, x_after, k)
		y = sin(k * PI) * 130.0
		jumping = true
	else:
		x = lerpf(x_after, w - 60.0, (_t - jump_end) / (LOOP - jump_end))
	var step_i := int(_t / 0.18)
	var tex: Texture2D = Runner.FRAMES[0 if jumping else step_i % 2]
	var feet: Vector2 = Runner.FEET[0 if jumping else step_i % 2]
	var sc := 150.0 / Runner.ART_HEIGHT
	var pos := Vector2(x, ground - y) - feet * sc
	draw_texture_rect(tex, Rect2(pos, Vector2(512, 512) * sc), false, color.lerp(Color.WHITE, 0.25))

	# the two buttons underneath, lighting up like the phone does
	var left_on := jumping or (not jumping and step_i % 2 == 0)
	var right_on := jumping or (not jumping and step_i % 2 == 1)
	_pill(Rect2(w * 0.5 - 170, 264, 150, 54), "LEFT", left_on, jumping)
	_pill(Rect2(w * 0.5 + 20, 264, 150, 54), "RIGHT", right_on, jumping)
	if jumping:
		_text_center("JUMP!", Vector2(hurdle_x, 48), 48, UI.RED)


func _pill(r: Rect2, text: String, on: bool, gold: bool) -> void:
	var bg := (UI.GOLD if gold else color) if on else Color("dfe6ef")
	draw_rect(Rect2(r.position + Vector2(0, 5), r.size), UI.INK)
	draw_rect(r, bg)
	draw_rect(r, UI.INK, false, 4.0)
	_text_center(text, Vector2(r.get_center().x, r.end.y - 14), 26, UI.INK if on else Color(UI.INK, 0.4))


func _text_center(text: String, baseline_center: Vector2, size_px: int, col: Color) -> void:
	var f := UI.display_font
	var tw := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	draw_string(f, baseline_center - Vector2(tw * 0.5, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, col)
