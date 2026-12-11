class_name TugGame
extends Node2D
## Tug of War with Jesus: RED pulls left, BLUE pulls right, Jesus referees in the middle.
## Each team pulls with its members' AVERAGE tapping speed, so a team of 3 against 2 is still fair.
## Drag the ribbon past your team's line to win; after ROUND_TIME the team that's ahead wins.
##
## This node draws the rope and ribbon (on top of the players) and places the players' Runner
## nodes along the rope. main.gd owns the players, phases and messages.

const RED := Color("ff5a5f")
const BLUE := Color("4d96ff")
const CENTER_X := 960.0
const GROUND_Y := 760.0     # where the front row stands
const ROW_GAP := 44.0       # every other player stands a little further back
const WIN_PX := 260.0       # how far the ribbon must travel from the middle to win
const ROUND_TIME := 45.0
const PULL_GAIN := 0.06     # rope speed (in WIN_PX per second) per tap/second of difference
const NEAR_GAP := 150.0     # gap between the ribbon and each team's first player
const MAX_TAPS_PER_SEC := 14.0

var rope := 0.0             # -1 = ribbon on RED's line … +1 = on BLUE's line
var vel := 0.0
var time_left := ROUND_TIME
var winner := ""            # "", "red", "blue" or "draw"
var _t := 0.0
var _left_x := 0.0
var _right_x := 0.0
var _hand_y := 0.0
var _wobble := 0.0


func reset() -> void:
	rope = 0.0
	vel = 0.0
	time_left = ROUND_TIME
	winner = ""
	queue_redraw()


static func team_color(team: String) -> Color:
	return RED if team == "red" else BLUE if team == "blue" else Color(0.75, 0.75, 0.75)


## Average taps per second over the last second, across the team's members.
func team_force(members: Array, now_ms: int) -> float:
	if members.is_empty():
		return 0.0
	var total := 0.0
	for p in members:
		var recent: Array = []
		for t in p.tap_times:
			if now_ms - int(t) <= 1000:
				recent.append(t)
		p.tap_times = recent
		total += recent.size()
	return total / members.size()


## Moves the rope; returns the winning team once there is one ("" while still pulling).
func update(delta: float, red: Array, blue: Array) -> String:
	if winner != "":
		return winner
	var now := Time.get_ticks_msec()
	var diff := team_force(blue, now) - team_force(red, now)
	vel = lerpf(vel, diff * PULL_GAIN, 1.0 - exp(-4.0 * delta))
	rope += vel * delta
	time_left -= delta
	if rope <= -1.0:
		winner = "red"
	elif rope >= 1.0:
		winner = "blue"
	elif time_left <= 0.0:
		winner = "red" if rope < -0.02 else ("blue" if rope > 0.02 else "draw")
	rope = clampf(rope, -1.0, 1.0)
	return winner


## Places the runners. In the lobby the teams wait at the sides; while pulling they hold the rope.
func arrange(red: Array, blue: Array, unpicked: Array, lobby: bool) -> void:
	var n := maxi(red.size(), blue.size())
	var h := 170.0 if n <= 6 else 140.0
	if lobby:
		_arrange_lobby(red, -1, h)
		_arrange_lobby(blue, 1, h)
		for i in unpicked.size():   # still choosing: wait in the middle (behind the lobby card)
			var r = unpicked[i]
			r.target_x = CENTER_X - 200.0 + (i % 6) * 80.0
			r.target_y = GROUND_Y - 60.0 * floorf(i / 6.0)
			r.set_height(h)
		return
	var off := rope * WIN_PX
	var dx := clampf(640.0 / maxf(n, 1.0), 64.0, 110.0)
	_left_x = CENTER_X + off - NEAR_GAP
	_right_x = CENTER_X + off + NEAR_GAP
	for i in red.size():
		var r = red[i]
		r.target_x = CENTER_X + off - NEAR_GAP - i * dx
		r.target_y = GROUND_Y - (ROW_GAP if i % 2 == 1 else 0.0)
		r.set_height(h)
		_left_x = minf(_left_x, r.target_x)
	for i in blue.size():
		var r = blue[i]
		r.target_x = CENTER_X + off + NEAR_GAP + i * dx
		r.target_y = GROUND_Y - (ROW_GAP if i % 2 == 1 else 0.0)
		r.set_height(h)
		_right_x = maxf(_right_x, r.target_x)
	_hand_y = GROUND_Y - h * 0.44 - ROW_GAP * 0.5
	queue_redraw()


func _arrange_lobby(team: Array, side: int, h: float) -> void:
	var ys := Layout.lane_ys(team.size())
	for i in team.size():
		var r = team[i]
		var col := i % 2
		r.target_x = (230.0 + col * 120.0) if side < 0 else (1690.0 - col * 120.0)
		r.target_y = ys[i]
		r.set_height(minf(h, Layout.runner_height(team.size())))


func pulled() -> void:
	_wobble = 1.0


func _process(delta: float) -> void:
	_t += delta
	_wobble = maxf(0.0, _wobble - delta * 4.0)
	if visible:
		queue_redraw()


func _draw() -> void:
	if _left_x == 0.0 and _right_x == 0.0:
		return
	var y := _hand_y
	var a := Vector2(_left_x - 60.0, y + 6.0)
	var b := Vector2(_right_x + 60.0, y + 6.0)
	# rope (a little sag + quiver while being pulled)
	var pts := PackedVector2Array()
	for i in 41:
		var k := float(i) / 40.0
		var sag := sin(k * PI) * 10.0 + sin(k * 30.0 + _t * 40.0) * 1.5 * _wobble
		pts.append(a.lerp(b, k) + Vector2(0, sag))
	draw_polyline(pts, UI.INK, 12.0, true)
	draw_polyline(pts, Color("d9a66b"), 7.0, true)
	for i in range(0, 40, 2):
		draw_line(pts[i], pts[i + 1], Color("b98447"), 3.0)
	# ribbon in the middle of the rope
	var rx := CENTER_X + rope * WIN_PX
	var ry := y + 6.0 + 10.0
	var flag := PackedVector2Array([Vector2(rx - 16, ry), Vector2(rx + 16, ry), Vector2(rx + sin(_t * 6.0) * 6.0, ry + 58)])
	var outline := PackedVector2Array([Vector2(rx - 20, ry - 3), Vector2(rx + 20, ry - 3), Vector2(rx + sin(_t * 6.0) * 6.0, ry + 64)])
	draw_colored_polygon(outline, UI.INK)
	draw_colored_polygon(flag, UI.GOLD)
	draw_circle(Vector2(rx, ry), 10.0, UI.INK)
	draw_circle(Vector2(rx, ry), 7.0, UI.RED)
