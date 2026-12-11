class_name HowtoDemo
extends Control
## Little looping animation on the instructions card: a runner taps L, R, L, R up to a
## hurdle, both buttons light up and it jumps over.

const LOOP := 3.2
var color := Color("4d96ff")
var kind := "hurdles"   # "hurdles" or "kayak"
var _t := 0.0


func _ready() -> void:
	custom_minimum_size = Vector2(560, 330)


func _process(delta: float) -> void:
	_t = fmod(_t + delta, LOOP)
	queue_redraw()


func _draw() -> void:
	if kind == "kayak":
		_draw_kayak()
		return
	if kind == "tug":
		_draw_tug()
		return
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


## Kayak: a phone rocking left / right next to a boat that paddles forward on each tilt.
func _draw_kayak() -> void:
	var w := size.x
	var water_y := 200.0
	draw_rect(Rect2(0, water_y, w, 60), Color("3fa7e0"))
	for i in 6:
		draw_arc(Vector2(fmod(i * 110.0 + _t * 40.0, w), water_y + 30), 16, PI * 1.15, PI * 1.85, 8, Color(1, 1, 1, 0.5), 3.0)
	var stroke := int(_t / 0.4)                       # a tilt every 0.4 s
	var left := stroke % 2 == 0
	var k := fmod(_t, 0.4) / 0.4
	var ang := (-0.45 if left else 0.45) * sin(minf(k * 2.0, 1.0) * PI * 0.5)
	# phone
	var pc := Vector2(130, 110)
	draw_set_transform(pc, ang, Vector2.ONE)
	draw_rect(Rect2(-42, -78, 84, 156), UI.INK)
	draw_rect(Rect2(-35, -68, 70, 136), Color("9fd3ff"))
	draw_circle(Vector2(0, 66), 4, Color("9fd3ff"))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_text_center("TILT LEFT" if left else "TILT RIGHT", Vector2(130, 228), 28, UI.RED)
	# boat moving across, paddle switching sides
	var bx := lerpf(280.0, w - 70.0, _t / LOOP)
	var o := Vector2(bx, water_y + 6)
	var hull := PackedVector2Array([o + Vector2(-80, -18), o + Vector2(-46, -12), o + Vector2(46, -12), o + Vector2(84, -20), o + Vector2(44, 10), o + Vector2(-44, 10)])
	draw_rect(Rect2(o + Vector2(-12, -60), Vector2(24, 46)), UI.INK)
	draw_rect(Rect2(o + Vector2(-9, -57), Vector2(18, 40)), color.lerp(Color.WHITE, 0.4))
	draw_circle(o + Vector2(2, -72), 16, UI.INK)
	draw_circle(o + Vector2(2, -72), 13, Color("f5d0b0"))
	var pa := 0.75 if left else -0.75
	var d := Vector2(cos(pa), sin(pa)) * 58.0
	var hands := o + Vector2(8, -40)
	draw_line(hands - d, hands + d, UI.INK, 8.0)
	draw_line(hands - d, hands + d, Color("c98a4b"), 4.0)
	draw_colored_polygon(hull, color)
	draw_polyline(hull + PackedVector2Array([hull[0]]), UI.INK, 4.0)
	draw_rect(Rect2(o.x - 60, o.y + 2, 120, 12), Color("3fa7e0", 0.8))


## Tug of war: two players heave on a rope, the ribbon wobbles, and a PULL button gets mashed.
func _draw_tug() -> void:
	var w := size.x
	var ground := 190.0
	draw_rect(Rect2(0, ground, w, 10), Color("4fb43e"))
	var cx := w * 0.5
	var sway := sin(_t * 3.0) * 30.0
	var tap := fmod(_t, 0.18) < 0.09
	var sc := 120.0 / Runner.ART_HEIGHT
	var hand_y := ground - 55.0
	draw_line(Vector2(cx - 230 + sway, hand_y), Vector2(cx + 230 + sway, hand_y), UI.INK, 9.0)
	draw_line(Vector2(cx - 230 + sway, hand_y), Vector2(cx + 230 + sway, hand_y), Color("d9a66b"), 5.0)
	var flag := PackedVector2Array([Vector2(cx + sway - 12, hand_y), Vector2(cx + sway + 12, hand_y), Vector2(cx + sway, hand_y + 40)])
	draw_colored_polygon(flag, UI.GOLD)
	draw_polyline(flag + PackedVector2Array([flag[0]]), UI.INK, 3.0)
	for side in [-1, 1]:
		var col: Color = TugGame.RED if side < 0 else TugGame.BLUE
		var tex: Texture2D = Runner.FRAMES[1 if tap else 0]
		var feet: Vector2 = Runner.FEET[1 if tap else 0]
		var x: float = cx + sway + side * 150.0
		draw_set_transform(Vector2(x, ground), -0.3 * side, Vector2(-side * sc, sc))
		draw_texture_rect(tex, Rect2(-feet, Vector2(512, 512)), false, col.lerp(Color.WHITE, 0.25))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# the PULL button being mashed
	var bc := Vector2(cx, 262)
	var r := 34.0 if tap else 38.0
	draw_circle(bc + Vector2(0, 5), r + 4, UI.INK)
	draw_circle(bc, r, UI.RED)
	_text_center("PULL!", bc + Vector2(0, 9), 24, Color.WHITE)
	_text_center("TAP TAP TAP!", Vector2(cx + 150, 270), 26, UI.RED)
