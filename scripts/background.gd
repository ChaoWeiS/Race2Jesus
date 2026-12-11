extends Node2D
## Sky, clouds, hills, the running track, the start line and the finish line.

var lane_ys: Array[float] = []
var glow := 0.0
var water := false       # kayak race: the track becomes a river
var tug := false         # tug of war: a grass pitch with two team lines          # extra golden glow around Jesus (pulses on hugs)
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


func set_water(w: bool) -> void:
	water = w
	queue_redraw()


func set_tug(t: bool) -> void:
	tug = t
	queue_redraw()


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

	if tug:
		_draw_tug_pitch()
	elif water:
		_draw_river()
	else:
		_draw_running_track()


## Tug of war: chalk-lined pitch, a muddy puddle in the middle, RED and BLUE winning lines.
func _draw_tug_pitch() -> void:
	var top := Layout.TRACK_TOP + 10.0
	var bottom := Layout.TRACK_BOTTOM
	draw_rect(Rect2(60, top, Layout.W - 120, bottom - top), Color("4fb43e"))
	for i in 10:
		if i % 2 == 0:
			draw_rect(Rect2(60 + i * (Layout.W - 120) / 10.0, top, (Layout.W - 120) / 10.0, bottom - top), Color(1, 1, 1, 0.05))
	draw_rect(Rect2(60, top, Layout.W - 120, bottom - top), Color(1, 1, 1, 0.8), false, 5.0)
	var cx := TugGame.CENTER_X
	var gy := TugGame.GROUND_Y
	# mud
	draw_set_transform(Vector2(cx, gy - 12.0), 0.0, Vector2(1.0, 0.28))
	draw_circle(Vector2.ZERO, 150.0, Color("6b4a2b"))
	draw_circle(Vector2(-20, -10), 110.0, Color("7d5634"))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# centre line + team lines
	draw_line(Vector2(cx, top + 6), Vector2(cx, bottom - 6), Color(1, 1, 1, 0.5), 4.0)
	for side in [-1, 1]:
		var x: float = cx + side * TugGame.WIN_PX
		var col := TugGame.RED if side < 0 else TugGame.BLUE
		draw_rect(Rect2(x - 7, top + 6, 14, bottom - top - 12), Color.WHITE)
		draw_rect(Rect2(x - 4, top + 6, 8, bottom - top - 12), col)
		_text_center("RED WINS" if side < 0 else "BLUE WINS", Vector2(x, top + 44), 30, col)
	_text_center("RED TEAM", Vector2(260, top - 8), 34, TugGame.RED)
	_text_center("BLUE TEAM", Vector2(Layout.W - 260, top - 8), 34, TugGame.BLUE)


func _draw_running_track() -> void:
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
	_draw_finish(top, bottom)


## Kayak race: a river with lane ropes (buoys), a wooden jetty at the start.
func _draw_river() -> void:
	var top := Layout.TRACK_TOP
	var bottom := Layout.TRACK_BOTTOM
	# sandy banks
	draw_rect(Rect2(0, top - 6, Layout.W, 18), Color("e9d39a"))
	draw_rect(Rect2(0, bottom - 10, Layout.W, 16), Color("e9d39a"))
	# water, darker further away
	draw_polygon(
		PackedVector2Array([Vector2(0, top + 10), Vector2(Layout.W, top + 10), Vector2(Layout.W, bottom - 8), Vector2(0, bottom - 8)]),
		PackedColorArray([Color("2f8fd0"), Color("2f8fd0"), Color("4fb5ea"), Color("4fb5ea")]))
	# drifting wave squiggles
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for i in 70:
		var wx := fmod(rng.randf_range(0, Layout.W) + _t * rng.randf_range(12, 30), Layout.W + 60) - 30
		var wy := rng.randf_range(top + 24, bottom - 20)
		var ww := rng.randf_range(14, 30)
		draw_arc(Vector2(wx, wy), ww, PI * 1.15, PI * 1.85, 8, Color(1, 1, 1, 0.35), 3.0)
	# lane ropes with buoys, halfway between boats
	var ys := lane_ys if lane_ys.size() > 0 else Layout.lane_ys(6)
	if ys.size() > 1:
		for i in range(ys.size() - 1):
			var y := (ys[i] + ys[i + 1]) * 0.5 + 8.0
			draw_line(Vector2(40, y), Vector2(Layout.W - 40, y), Color(1, 1, 1, 0.5), 2.0)
			var x := 60.0
			var k := 0
			while x < Layout.W - 40:
				draw_circle(Vector2(x, y), 6.0, UI.INK)
				draw_circle(Vector2(x, y), 4.5, UI.RED if k % 2 == 0 else Color.WHITE)
				x += 34.0
				k += 1
	# wooden jetty before the start
	var jetty := Rect2(0, top + 10, Layout.START_X - 40, bottom - top - 18)
	draw_rect(Rect2(jetty.position + Vector2(0, 6), jetty.size), Color(0, 0, 0, 0.15))
	draw_rect(jetty, Color("b9834f"))
	var px := jetty.position.x + 18.0
	while px < jetty.end.x:
		draw_line(Vector2(px, jetty.position.y), Vector2(px, jetty.end.y), Color("8a5a30"), 3.0)
		px += 36.0
	# start line: floating rope + flags
	draw_rect(Rect2(Layout.START_X - 5, top + 10, 10, bottom - top - 18), Color(1, 1, 1, 0.85))
	_text_center("START", Vector2(Layout.START_X, top - 8), 34, Color.WHITE)
	_text_center("JETTY", Vector2((40 + Layout.START_X) * 0.5 - 20, top - 8), 26, Color(1, 1, 1, 0.75))
	_draw_finish(top + 4, bottom - 8)


func _draw_finish(top: float, bottom: float) -> void:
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
	_draw_banner(Vector2(Layout.FINISH_X, Layout.TRACK_TOP - 26))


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
