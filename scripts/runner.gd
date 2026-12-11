class_name Runner
extends Node2D
## One player's runner on the big screen. Its position is the point between its feet.
## Set target_x / target_y and it glides there smoothly.

const FRAMES: Array[Texture2D] = [
	preload("res://assets/sprites/runner_1.png"),
	preload("res://assets/sprites/runner_2.png"),
]
## Feet (bottom-centre of the drawing) inside each 512px frame, so frames line up.
const FEET: Array[Vector2] = [Vector2(243, 463), Vector2(244.5, 423)]
const ART_HEIGHT := 420.0

var player_name := ""
var color := Color.WHITE
var target_x := 0.0
var target_y := 0.0
var height := 180.0
var connected := true
var place := 0
var waiting := false      # joined mid-race: runs in the next race
var waiting_text := "NEXT RACE"
var note_override := ""   # e.g. "REMOVED"
var idle_left := 0        # > 0: "move or be removed" countdown shown above the runner
var vehicle := "run"      # "run" (sprite on foot), "kayak" (drawn canoe + paddler) or "tug" (pulling a rope)
var facing := 1           # 1 = faces right, -1 = faces left (tug of war: BLUE faces left)
var _paddle_ang := 0.0
var _paddle_target := 0.6
var _splashes: Array = [] # [pos, vel, life] droplets from the paddle
var _bob_phase := randf() * TAU
var follow_speed := 9.0

var _body: Node2D
var _sprite: Sprite2D
var _frame := 0
var _run_timer := 0.0
var _hop := 0.0           # current jump height
var _hop_v := 0.0
var _squash := 0.0
var _t := 0.0
var _trip_t := 0.0        # > 0 while stumbling


func setup(p_name: String, p_color: Color) -> void:
	player_name = p_name
	color = p_color
	_body = Node2D.new()
	add_child(_body)
	_sprite = Sprite2D.new()
	_sprite.centered = false
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_body.add_child(_sprite)
	_set_frame(0)
	_apply_tint()
	set_height(height)


func set_height(h: float) -> void:
	height = h
	if _sprite:
		var s := h / ART_HEIGHT
		_sprite.scale = Vector2(s, s)
	queue_redraw()


func place_at(x: float, y: float) -> void:
	position = Vector2(x, y)
	target_x = x
	target_y = y


## Called for every accepted footstep (or paddle stroke in the kayak race).
func step(foot := "") -> void:
	_run_timer = 0.3
	if vehicle == "kayak":
		var left := foot == "L" if foot != "" else _paddle_target < 0.0
		_paddle_target = 0.75 if left else -0.75
		_splash()
		return
	_set_frame(1 - _frame)
	_squash = 0.12


func hop(power := 520.0) -> void:
	if vehicle == "kayak":
		_squash = 0.12   # boats don't jump; a little bounce on the water instead
		return
	if _hop <= 0.5:
		_hop_v = power


func set_facing(f: int) -> void:
	facing = f


func set_color(c: Color) -> void:
	color = c
	_apply_tint()
	queue_redraw()


func set_vehicle(v: String) -> void:
	vehicle = v
	if _body:
		_body.visible = v != "kayak"
	queue_redraw()


func _splash() -> void:
	var s := height / 200.0
	var tip := Vector2(cos(_paddle_target), sin(_paddle_target)) * 55.0 * s
	if tip.y < 0.0:
		tip = -tip
	var at := Vector2(8.0 * s, -42.0 * s) + tip
	at.y = maxf(at.y, -2.0)
	for i in 6:
		_splashes.append([at + Vector2(randf_range(-6, 6), 0), Vector2(randf_range(-90, 40), randf_range(-220, -110)) * s, 0.55])


## Hurdles: big leap (the caller moves target_x past the hurdle).
func jump_over() -> void:
	_set_frame(0)
	_hop = 0.01
	_hop_v = 760.0
	_squash = -0.12
	_trip_t = 0.0


## Hurdles: clipped the hurdle with one foot and stumbled.
func trip() -> void:
	_trip_t = 0.7
	_squash = 0.25


func hug() -> void:
	_squash = 0.3
	hop(380.0)


func set_connected(c: bool) -> void:
	connected = c
	if c:
		note_override = ""
	_apply_tint()
	queue_redraw()


func set_place(p: int) -> void:
	place = p
	queue_redraw()


func set_waiting(w: bool) -> void:
	waiting = w
	if not w:
		waiting_text = "NEXT RACE"
	queue_redraw()


func set_idle(seconds_left: int) -> void:
	idle_left = seconds_left
	queue_redraw()


func _apply_tint() -> void:
	if not _sprite:
		return
	# The drawings are white with black outlines, so tinting colours the body only.
	_sprite.modulate = color.lerp(Color.WHITE, 0.25) if connected else Color(0.55, 0.55, 0.55, 0.6)


func _set_frame(f: int) -> void:
	_frame = f
	_sprite.texture = FRAMES[f]
	_sprite.offset = -FEET[f]


func _process(delta: float) -> void:
	_t += delta
	var k := 1.0 - exp(-follow_speed * delta)
	position.x = lerpf(position.x, target_x, k)
	position.y = lerpf(position.y, target_y, 1.0 - exp(-6.0 * delta))

	# moving on its own (walking to Jesus, entering the lobby)? animate legs
	var dx := target_x - position.x
	if absf(dx) > 6.0 and _run_timer <= 0.0 and _hop == 0.0:
		if fmod(_t, 0.16) < delta:
			_set_frame(1 - _frame)
	_run_timer -= delta
	if _run_timer <= 0.0 and absf(dx) <= 6.0 and _frame != 0:
		_set_frame(0)

	# jump physics
	if _hop > 0.0 or _hop_v > 0.0:
		_hop += _hop_v * delta
		_hop_v -= 2200.0 * delta
		if _hop <= 0.0:
			_hop = 0.0
			_hop_v = 0.0
			_squash = 0.15
	# finished runners bounce for joy now and then
	if place > 0 and connected and _hop == 0.0 and randf() < delta * 0.6:
		hop(randf_range(300.0, 480.0))

	_squash = move_toward(_squash, 0.0, delta * 1.2)
	if vehicle == "kayak":
		_paddle_ang = lerpf(_paddle_ang, _paddle_target, 1.0 - exp(-14.0 * delta))
		for sp in _splashes:
			sp[0] += sp[1] * delta
			sp[1].y += 900.0 * delta
			sp[2] -= delta
		_splashes = _splashes.filter(func(sp) -> bool: return sp[2] > 0.0)
	var lean := 0.1 if (_run_timer > 0.0 or absf(dx) > 6.0) else 0.0
	if vehicle == "tug":   # lean back away from the rope, harder while pulling
		lean = -(0.22 + (0.14 if _run_timer > 0.0 else 0.0))
	if _trip_t > 0.0:
		_trip_t -= delta
		lean = 0.9 * sin(clampf(_trip_t / 0.7, 0.0, 1.0) * PI)   # pitch forward, then get back up
	_body.rotation = lerpf(_body.rotation, lean * facing, 1.0 - exp(-12.0 * delta))
	_body.position.y = -_hop * (height / 200.0)
	_body.scale = Vector2((1.0 + _squash) * facing, 1.0 - _squash)
	queue_redraw()


func _draw() -> void:
	var s := height / 200.0
	var top_h := height
	if vehicle == "kayak":
		_draw_kayak(s)
		top_h = 92.0 * s
	else:
		_draw_shadow(s)
	_draw_labels(s, top_h)


func _draw_kayak(s: float) -> void:
	var moving := absf(target_x - position.x) > 3.0
	var bob := sin(_t * 2.4 + _bob_phase) * 2.5 * s - _squash * 10.0 * s
	var water := Color("3fa7e0")
	# ripple ring + wake behind the boat
	draw_set_transform(Vector2(0, 6.0 * s), 0.0, Vector2(1.0, 0.22))
	draw_circle(Vector2.ZERO, 92.0 * s, Color(1, 1, 1, 0.18))
	draw_circle(Vector2.ZERO, 80.0 * s, Color(color, 0.35 if connected else 0.15))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if moving or _run_timer > 0.0:
		for i in 3:
			var wx := -88.0 * s - i * 22.0 * s - fmod(_t * 60.0, 22.0) * s
			draw_arc(Vector2(wx, 4.0 * s), 9.0 * s, PI * 1.1, PI * 1.9, 8, Color(1, 1, 1, 0.7 - i * 0.2), 3.0)
	var o := Vector2(0, bob)
	var body_col := color if connected else Color(0.6, 0.6, 0.6)
	# paddler (drawn before the hull so the boat covers the legs)
	var torso := Rect2(o + Vector2(-13, -60) * s, Vector2(26, 46) * s)
	draw_rect(torso.grow(3.0), UI.INK)
	draw_rect(torso, body_col.lerp(Color.WHITE, 0.45))
	draw_rect(Rect2(o + Vector2(-13, -32) * s, Vector2(26, 10) * s), UI.GOLD)   # life jacket band
	var head := o + Vector2(2, -74) * s
	draw_circle(head, 15.0 * s + 3.0, UI.INK)
	draw_circle(head, 15.0 * s, Color("f5d0b0"))
	draw_arc(head, 15.0 * s, PI * 1.05, TAU * 0.98, 12, body_col, 8.0 * s)       # cap in team colour
	draw_circle(head + Vector2(7, -1) * s, 2.6 * s, UI.INK)
	# double-bladed paddle
	var hands := o + Vector2(8, -42) * s
	var dir := Vector2(cos(_paddle_ang), sin(_paddle_ang)) * 58.0 * s
	draw_line(hands - dir, hands + dir, UI.INK, 9.0 * s)
	draw_line(hands - dir, hands + dir, Color("c98a4b"), 5.0 * s)
	for end in [hands - dir, hands + dir]:
		draw_set_transform(end, _paddle_ang, Vector2(1.0, 0.45))
		draw_circle(Vector2.ZERO, 13.0 * s + 3.0, UI.INK)
		draw_circle(Vector2.ZERO, 13.0 * s, UI.GOLD)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	draw_circle(hands, 5.5 * s, Color("f5d0b0"))
	# hull
	var half := 78.0 * s
	var hull := PackedVector2Array([
		o + Vector2(-half - 10.0 * s, -18.0 * s), o + Vector2(-half * 0.6, -14.0 * s), o + Vector2(half * 0.6, -14.0 * s),
		o + Vector2(half + 14.0 * s, -20.0 * s), o + Vector2(half * 0.55, 10.0 * s), o + Vector2(-half * 0.55, 10.0 * s)])
	var outline := PackedVector2Array()
	var c := o + Vector2(0, -4.0 * s)
	for pt in hull:
		outline.append(c + (pt - c) * 1.0 + (pt - c).normalized() * 4.0)
	draw_colored_polygon(outline, UI.INK)
	draw_colored_polygon(hull, body_col)
	draw_line(o + Vector2(-half * 0.6, -10.0 * s), o + Vector2(half * 0.6, -10.0 * s), Color(1, 1, 1, 0.6), 4.0 * s)
	# water over the bottom of the hull
	var line_y := 2.0 * s
	draw_rect(Rect2(-half * 0.75, line_y, half * 1.5, 14.0 * s), Color(water, 0.75))
	draw_line(Vector2(-half * 0.8, line_y), Vector2(half * 0.8, line_y), Color(1, 1, 1, 0.55), 2.5)
	# splashes
	for sp in _splashes:
		draw_circle(sp[0], 4.5 * s * clampf(sp[2] / 0.55, 0.3, 1.0) + 1.0, Color(1, 1, 1, 0.9))


func _draw_shadow(s: float) -> void:
	# coloured shadow under the feet
	var shadow_w := 60.0 * s * (1.0 - clampf(_hop / 300.0, 0.0, 0.5))
	draw_set_transform(Vector2(0, 2), 0.0, Vector2(1.0, 0.32))
	draw_circle(Vector2.ZERO, shadow_w + 6.0 * s, Color(0, 0, 0, 0.25))
	draw_circle(Vector2.ZERO, shadow_w, Color(color, 0.85 if connected else 0.3))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_labels(s: float, top_h: float) -> void:
	# name tag above the head
	var font := UI.display_font
	var size := int(clampf(30.0 * s, 18.0, 30.0))
	var text := player_name
	var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var tag_h := size + 12.0
	var tag_y := -top_h - tag_h - 6.0 - _hop * s
	var r := Rect2(-tw * 0.5 - 14.0, tag_y, tw + 28.0, tag_h)
	var tag_col := color if connected else Color(0.6, 0.6, 0.6)
	draw_rect(Rect2(r.position + Vector2(0, 4), r.size), UI.INK)
	draw_rect(r, tag_col)
	draw_rect(r, UI.INK, false, 3.0)
	draw_string(font, Vector2(r.position.x + 14.0, r.end.y - 9.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size,
		UI.INK if tag_col.get_luminance() > 0.45 else Color.WHITE)

	if place > 0:
		var c := Vector2(r.end.x + tag_h * 0.5 + 2.0, r.get_center().y)
		draw_circle(c + Vector2(0, 3), tag_h * 0.5 + 2.0, UI.INK)
		draw_circle(c, tag_h * 0.5, UI.rank_color(place))
		draw_arc(c, tag_h * 0.5, 0, TAU, 32, UI.INK, 3.0)
		var num := str(place)
		var nw := font.get_string_size(num, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		draw_string(font, c + Vector2(-nw * 0.5, size * 0.36), num, HORIZONTAL_ALIGNMENT_LEFT, -1, size, UI.INK)

	var note := ""
	if note_override != "":
		note = note_override
	elif not connected:
		note = "OFFLINE"
	elif waiting:
		note = waiting_text
	if note != "":
		var ns := int(size * 0.8)
		var nw2 := font.get_string_size(note, HORIZONTAL_ALIGNMENT_LEFT, -1, ns).x
		var np := Vector2(-nw2 * 0.5, tag_y - 8.0)
		draw_string_outline(font, np, note, HORIZONTAL_ALIGNMENT_LEFT, -1, ns, 8, UI.INK)
		draw_string(font, np, note, HORIZONTAL_ALIGNMENT_LEFT, -1, ns, UI.RED if not connected else UI.GOLD)

	# "Still there?" countdown: big red bubble with the seconds left
	if idle_left > 0:
		var c := Vector2(0, tag_y - 52.0)
		var pulse := 1.0 + 0.08 * sin(_t * 12.0)
		var rad: float = 34.0 * pulse
		draw_circle(c + Vector2(0, 4), rad + 4.0, UI.INK)
		draw_circle(c, rad, UI.RED)
		draw_arc(c, rad, 0, TAU, 40, UI.INK, 4.0)
		var ns := 44
		var num := str(idle_left)
		var nw := font.get_string_size(num, HORIZONTAL_ALIGNMENT_LEFT, -1, ns).x
		draw_string(font, c + Vector2(-nw * 0.5, ns * 0.36), num, HORIZONTAL_ALIGNMENT_LEFT, -1, ns, Color.WHITE)
		var mv := "MOVE!"
		var ms := 26
		var mw := font.get_string_size(mv, HORIZONTAL_ALIGNMENT_LEFT, -1, ms).x
		var mp := c + Vector2(rad + 10.0, ms * 0.36)
		draw_string_outline(font, mp, mv, HORIZONTAL_ALIGNMENT_LEFT, -1, ms, 8, UI.INK)
		draw_string(font, mp, mv, HORIZONTAL_ALIGNMENT_LEFT, -1, ms, UI.RED)
