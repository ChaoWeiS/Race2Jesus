extends Node2D
## Sky, clouds, hills, the running track, the start line and the finish line.

var lane_ys: Array[float] = []
var glow := 0.0          # extra golden glow around Jesus (pulses on hugs)
var _clouds: Array = []
var _t := 0.0
var _hill_far := PackedVector2Array()
var _hill_near := PackedVector2Array()


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for i in 7:
		_clouds.append({
			"x": rng.randf_range(0, Layout.W),
			"y": rng.randf_range(150, 270),
			"s": rng.randf_range(0.6, 1.25),
			"v": rng.randf_range(6, 16),
		})
	_hill_far = _hill(Layout.HORIZON_Y - 70, 40, 0.004, 1.3)
	_hill_near = _hill(Layout.HORIZON_Y - 30, 28, 0.007, 4.0)


func _hill(base: float, amp: float, freq: float, phase: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.append(Vector2(0, Layout.HORIZON_Y + 10))
	var x := 0.0
	while x <= Layout.W:
		pts.append(Vector2(x, base - sin(x * freq + phase) * amp - sin(x * freq * 2.7 + phase) * amp * 0.35))
		x += 24.0
	pts.append(Vector2(Layout.W, Layout.HORIZON_Y + 10))
	return pts


func set_lanes(ys: Array[float]) -> void:
	lane_ys = ys
	queue_redraw()


func _process(delta: float) -> void:
	_t += delta
	for c in _clouds:
		c.x += c.v * delta
		if c.x > Layout.W + 200:
			c.x = -200.0
	glow = maxf(0.0, glow - delta * 0.8)
	queue_redraw()


func _draw() -> void:
	# --- sky gradient
	draw_polygon(
		PackedVector2Array([Vector2(0, 0), Vector2(Layout.W, 0), Vector2(Layout.W, Layout.HORIZON_Y), Vector2(0, Layout.HORIZON_Y)]),
		PackedColorArray([UI.SKY, UI.SKY, UI.SKY_LIGHT, UI.SKY_LIGHT]))

	# --- heavenly light behind Jesus
	var jc := Vector2(Layout.JESUS_X, 600)
	var pulse := 0.5 + 0.5 * sin(_t * 1.6)
	for i in 6:
		var r := 520.0 - i * 75.0
		draw_circle(jc, r, Color(1.0, 0.93, 0.6, 0.05 + 0.015 * pulse + glow * 0.04))
	_draw_rays(jc, pulse)

	# --- clouds
	for c in _clouds:
		_draw_cloud(Vector2(c.x, c.y), c.s)

	# --- hills and grass
	draw_colored_polygon(_hill_far, Color("8ed36f"))
	draw_colored_polygon(_hill_near, Color("74c75a"))
	draw_rect(Rect2(0, Layout.HORIZON_Y, Layout.W, Layout.H - Layout.HORIZON_Y), UI.GRASS)
	for i in 12:  # mown stripes
		if i % 2 == 0:
			draw_rect(Rect2(0, Layout.HORIZON_Y + i * 50, Layout.W, 25), Color(1, 1, 1, 0.04))

	# --- running track
	var top := Layout.TRACK_TOP
	var bottom := Layout.TRACK_BOTTOM
	var track_rect := Rect2(40, top, Layout.W - 80, bottom - top)
	draw_rect(Rect2(track_rect.position + Vector2(0, 8), track_rect.size), Color(0, 0, 0, 0.12))
	draw_rect(track_rect, Color("e07a4f"))
	draw_rect(Rect2(40, top, Layout.W - 80, 14), Color("c9653c"))

	# lane lines halfway between runners
	var ys := lane_ys if lane_ys.size() > 0 else Layout.lane_ys(6)
	var line_col := Color(1, 1, 1, 0.55)
	if ys.size() > 1:
		for i in range(ys.size() - 1):
			var y := (ys[i] + ys[i + 1]) * 0.5 + 4.0
			draw_line(Vector2(40, y), Vector2(Layout.W - 40, y), line_col, 3.0)
	draw_line(Vector2(40, top + 14), Vector2(Layout.W - 40, top + 14), Color.WHITE, 4.0)
	draw_line(Vector2(40, bottom - 4), Vector2(Layout.W - 40, bottom - 4), Color.WHITE, 4.0)

	# ready area tint before the start line
	draw_rect(Rect2(40, top + 16, Layout.START_X - 60, bottom - top - 20), Color(1, 1, 1, 0.10))

	# start line
	draw_rect(Rect2(Layout.START_X - 6, top + 14, 12, bottom - top - 18), Color.WHITE)
	_text_center("START", Vector2(Layout.START_X, top - 6), 34, Color.WHITE)
	_text_center("READY", Vector2((40 + Layout.START_X) * 0.5, top - 6), 26, Color(1, 1, 1, 0.75))

	# finish line: checkered strip + banner
	var sq := 16.0
	var y0 := top + 14
	var row := 0
	while y0 < bottom - 4:
		for col in 2:
			var c := Color.WHITE if (row + col) % 2 == 0 else UI.INK
			draw_rect(Rect2(Layout.FINISH_X - sq + col * sq, y0, sq, minf(sq, bottom - 4 - y0)), c)
		y0 += sq
		row += 1
	_draw_banner(Vector2(Layout.FINISH_X, top - 26))


func _draw_rays(center: Vector2, pulse: float) -> void:
	var rays := 14
	for i in rays:
		var a := _t * 0.08 + TAU * float(i) / rays
		var spread := 0.07
		var r := 900.0
		var pts := PackedVector2Array([
			center,
			center + Vector2(cos(a - spread), sin(a - spread)) * r,
			center + Vector2(cos(a + spread), sin(a + spread)) * r,
		])
		draw_colored_polygon(pts, Color(1.0, 0.95, 0.7, 0.05 + 0.03 * pulse + glow * 0.05))


func _draw_cloud(p: Vector2, s: float) -> void:
	var col := Color(1, 1, 1, 0.92)
	draw_circle(p + Vector2(-50, 10) * s, 34 * s, col)
	draw_circle(p + Vector2(0, -8) * s, 46 * s, col)
	draw_circle(p + Vector2(48, 8) * s, 36 * s, col)
	draw_rect(Rect2(p + Vector2(-50, 10) * s, Vector2(98, 34) * s), col)


func _draw_banner(center_bottom: Vector2) -> void:
	var w := 230.0
	var h := 64.0
	var r := Rect2(center_bottom.x - w * 0.5, center_bottom.y - h, w, h)
	# poles
	draw_rect(Rect2(center_bottom.x - w * 0.5 + 8, r.position.y, 10, Layout.TRACK_TOP - r.position.y + 14), UI.INK)
	draw_rect(Rect2(center_bottom.x + w * 0.5 - 18, r.position.y, 10, Layout.TRACK_TOP - r.position.y + 14), UI.INK)
	draw_rect(Rect2(r.position + Vector2(0, 7), r.size), UI.INK)
	draw_rect(r, UI.GOLD)
	draw_rect(r, UI.INK, false, 5.0)
	_text_center("FINISH", Vector2(center_bottom.x, r.position.y + 50), 44, UI.INK, false)


func _text_center(text: String, baseline_center: Vector2, size: int, color: Color, outline := true) -> void:
	var f := UI.display_font
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var p := baseline_center - Vector2(w * 0.5, 0)
	if outline:
		draw_string_outline(f, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 10, UI.INK)
	draw_string(f, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
