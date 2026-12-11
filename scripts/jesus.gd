class_name JesusFigure
extends Node2D
## Jesus waits past the finish line, glides to each arriving runner and hugs them.

const TEX := preload("res://assets/sprites/jesus.png")
const FEET := Vector2(239, 447)
const ART_HEIGHT := 391.0

var height := 270.0
var home_y := 650.0
var target_y := 650.0
var target_x := -1.0      # < 0: stay where he is
var celebrating := false
var on_water := false     # kayak race: Jesus walks on the water

var _body: Node2D
var _sprite: Sprite2D
var _t := 0.0
var _squash := 0.0
var _hop := 0.0
var _hop_v := 0.0
var _halo := 0.0


func _ready() -> void:
	_body = Node2D.new()
	add_child(_body)
	_sprite = Sprite2D.new()
	_sprite.texture = TEX
	_sprite.centered = false
	_sprite.offset = -FEET
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_body.add_child(_sprite)
	set_height(height)


func set_height(h: float) -> void:
	height = h
	if _sprite:
		_sprite.scale = Vector2.ONE * (h / ART_HEIGHT)


func go_home() -> void:
	target_y = home_y


func hug() -> void:
	_squash = 0.28
	_halo = 1.0
	_hop_v = 420.0


func _process(delta: float) -> void:
	_t += delta
	position.y = lerpf(position.y, target_y, 1.0 - exp(-7.0 * delta))
	if target_x >= 0.0:
		position.x = lerpf(position.x, target_x, 1.0 - exp(-4.0 * delta))
	if celebrating and _hop == 0.0 and _hop_v == 0.0 and randf() < delta * 1.2:
		_hop_v = 520.0
	if _hop > 0.0 or _hop_v > 0.0:
		_hop += _hop_v * delta
		_hop_v -= 2000.0 * delta
		if _hop <= 0.0:
			_hop = 0.0
			_hop_v = 0.0
	_squash = move_toward(_squash, 0.0, delta * 0.9)
	_halo = move_toward(_halo, 0.0, delta * 1.2)
	# gentle breathing sway with arms open
	var sway := sin(_t * 2.0) * 0.025
	_body.rotation = sway
	_body.position.y = -_hop * (height / 270.0)
	_body.scale = Vector2(1.0 + _squash, 1.0 - _squash * 0.8)
	queue_redraw()


func _draw() -> void:
	if on_water:   # ripples spreading out from his feet
		draw_set_transform(Vector2(0, 2), 0.0, Vector2(1.0, 0.25))
		for i in 3:
			var k := fmod(_t * 0.6 + i / 3.0, 1.0)
			draw_arc(Vector2.ZERO, 50.0 + 110.0 * k, 0, TAU, 40, Color(1, 1, 1, 0.6 * (1.0 - k)), 5.0)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# golden ground glow + shadow
	draw_set_transform(Vector2(0, 2), 0.0, Vector2(1.0, 0.3))
	draw_circle(Vector2.ZERO, 120.0 + 30.0 * _halo, Color(1.0, 0.85, 0.3, 0.35 + 0.3 * _halo))
	draw_circle(Vector2.ZERO, 70.0, Color(0, 0, 0, 0.22))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if _halo > 0.0:
		var c := Vector2(0, -height * 0.55 - _hop)
		draw_circle(c, height * (0.55 + 0.35 * (1.0 - _halo)), Color(1.0, 0.95, 0.6, 0.25 * _halo))
