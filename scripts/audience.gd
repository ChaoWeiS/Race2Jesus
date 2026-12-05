extends Node2D
## A virtual crowd in the stands along the bottom, cheering and jumping.
## `excitement` (0..1) sets how wildly they jump; burst() makes them erupt.

const SIGNS := ["GO GO GO!", "RUN!", "JESUS LOVES YOU", "YOU CAN DO IT!", "FASTER!", "WOOHOO!"]
const SKIN := [Color("f5d0b0"), Color("e8b48a"), Color("c68642"), Color("8d5524"), Color("ffdbac"), Color("a86b3c")]
const SHIRTS := [Color("ff5a5f"), Color("ffb627"), Color("4d96ff"), Color("6bd968"), Color("9b5de5"),
	Color("f15bb5"), Color("2ec4b6"), Color("ffe14d"), Color("ffffff"), Color("ff8fab")]
const HAIR := [Color("2b1d14"), Color("5a3825"), Color("d9a441"), Color("1f2a44"), Color("8b4513")]

var excitement := 0.3
var _burst := 0.0
var _people: Array = []
var _t := 0.0


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var rows := [{"y": 1000.0, "s": 0.85, "n": 30}, {"y": 1075.0, "s": 1.0, "n": 26}]
	var sign_slots := [3, 11, 19, 27, 6, 15, 23]
	for r in rows.size():
		var row: Dictionary = rows[r]
		var n: int = row.n
		for i in n:
			var x := (i + 0.5) * Layout.W / n + rng.randf_range(-14, 14)
			var p := {
				"x": x, "y": row.y, "s": row.s * rng.randf_range(0.9, 1.1),
				"skin": SKIN[rng.randi() % SKIN.size()], "shirt": SHIRTS[rng.randi() % SHIRTS.size()],
				"hair": HAIR[rng.randi() % HAIR.size()], "phase": rng.randf() * TAU,
				"speed": rng.randf_range(0.8, 1.3), "sign": "",
			}
			if r == 0 and i in sign_slots:
				p.sign = SIGNS[sign_slots.find(i) % SIGNS.size()]
			_people.append(p)


func burst(amount := 1.0) -> void:
	_burst = maxf(_burst, amount)


func _process(delta: float) -> void:
	_t += delta
	_burst = maxf(0.0, _burst - delta * 0.6)
	queue_redraw()


func _draw() -> void:
	# stands
	draw_rect(Rect2(0, Layout.AUDIENCE_TOP, Layout.W, Layout.H - Layout.AUDIENCE_TOP), Color("2f6f9e"))
	for i in 4:
		var y := Layout.AUDIENCE_TOP + 12 + i * 50
		draw_rect(Rect2(0, y, Layout.W, 22), Color("3d86bb"))
	draw_rect(Rect2(0, Layout.AUDIENCE_TOP - 6, Layout.W, 12), UI.INK)
	draw_rect(Rect2(0, Layout.AUDIENCE_TOP - 6, Layout.W, 4), Color("ffffff", 0.3))

	var e := clampf(excitement + _burst, 0.0, 1.5)
	for p in _people:
		_draw_person(p, e)


func _draw_person(p: Dictionary, e: float) -> void:
	var s: float = p.s
	var speed := 2.0 + 7.0 * e
	var wave := sin(_t * speed * p.speed + p.phase)
	var jump := maxf(0.0, wave) * 28.0 * e * s
	var base := Vector2(p.x, p.y - jump)
	var arms_up := e > 0.45 and wave > -0.3

	# body
	var body := Rect2(base + Vector2(-20, -56) * s, Vector2(40, 56) * s)
	draw_rect(body, p.shirt)
	draw_rect(body, UI.INK, false, 3.0)
	# arms
	var sh_l := base + Vector2(-18, -48) * s
	var sh_r := base + Vector2(18, -48) * s
	var lift := wave * 10.0 * s
	var hand_l := sh_l + (Vector2(-16, -38 - lift) if arms_up else Vector2(-14, 26)) * s
	var hand_r := sh_r + (Vector2(16, -38 + lift) if arms_up else Vector2(14, 26)) * s
	draw_line(sh_l, hand_l, UI.INK, 9.0 * s)
	draw_line(sh_r, hand_r, UI.INK, 9.0 * s)
	draw_line(sh_l, hand_l, p.shirt, 5.0 * s)
	draw_line(sh_r, hand_r, p.shirt, 5.0 * s)
	draw_circle(hand_l, 6.5 * s, p.skin)
	draw_circle(hand_r, 6.5 * s, p.skin)
	# head
	var head := base + Vector2(0, -78) * s
	draw_circle(head, 24.0 * s, UI.INK)
	draw_circle(head, 21.0 * s, p.skin)
	draw_arc(head + Vector2(0, -2) * s, 21.0 * s, PI * 1.05, TAU * 0.98, 16, p.hair, 9.0 * s)
	draw_circle(head + Vector2(-7, -2) * s, 3.0 * s, UI.INK)
	draw_circle(head + Vector2(7, -2) * s, 3.0 * s, UI.INK)
	if e > 0.45:
		draw_circle(head + Vector2(0, 9) * s, 6.0 * s, Color("7a1f2b"))  # cheering "O" mouth
	else:
		draw_arc(head + Vector2(0, 5) * s, 7.0 * s, 0.3, PI - 0.3, 8, UI.INK, 2.5 * s)

	# sign held high
	if p.sign != "":
		# held at hand height, so it never covers the runners in the bottom lane
		var top := hand_l.lerp(hand_r, 0.5) if arms_up else base + Vector2(0, -120) * s
		var font := UI.display_font
		var fs := int(22 * s)
		var tw := font.get_string_size(p.sign, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var r := Rect2(top.x - tw * 0.5 - 12, top.y - fs + 4, tw + 24, fs + 18)
		draw_line(Vector2(top.x, r.end.y), Vector2(top.x, r.end.y + 40 * s), Color("8b5a2b"), 6.0 * s)
		draw_rect(r, UI.CREAM)
		draw_rect(r, UI.INK, false, 3.0)
		draw_string(font, Vector2(r.position.x + 12, r.end.y - 9), p.sign, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UI.RED)
