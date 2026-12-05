class_name Hurdle
extends Node2D
## A hurdle in one runner's lane (side view: two legs and a striped top bar).
## Its position is where it stands on the ground. knock() makes it wobble when tripped over.

var height := 180.0      # the runner's height; the hurdle is a bit under half of it
var _wobble := 0.0
var _t := 0.0


func knock() -> void:
	_wobble = 1.0


func _process(delta: float) -> void:
	if _wobble > 0.0:
		_t += delta
		_wobble = maxf(0.0, _wobble - delta * 1.4)
		rotation = sin(_t * 26.0) * 0.35 * _wobble
		queue_redraw()
	elif rotation != 0.0:
		rotation = 0.0


func _draw() -> void:
	var s := height / 200.0
	var h := 88.0 * s
	var w := 46.0 * s
	var leg := maxf(4.0, 7.0 * s)
	var bar_h := maxf(8.0, 16.0 * s)
	# shadow
	draw_set_transform(Vector2(0, 2), 0.0, Vector2(1.0, 0.3))
	draw_circle(Vector2.ZERO, w * 0.8, Color(0, 0, 0, 0.2))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# legs with little feet
	for x in [-w * 0.5, w * 0.5]:
		draw_rect(Rect2(x - leg * 0.5 - 2, -h, leg + 4, h), UI.INK)
		draw_rect(Rect2(x - leg * 0.5, -h + 2, leg, h - 2), Color("dfe6ef"))
		draw_rect(Rect2(x - 9.0 * s - 2, -5.0 * s - 2, 18.0 * s + 4, 5.0 * s + 4), UI.INK)
	# striped top bar
	var bar := Rect2(-w * 0.5 - 8.0 * s, -h - bar_h * 0.5, w + 16.0 * s, bar_h)
	draw_rect(bar.grow(2.5), UI.INK)
	draw_rect(bar, Color.WHITE)
	var stripes := 4
	var sw := bar.size.x / stripes
	for i in stripes:
		if i % 2 == 0:
			draw_rect(Rect2(bar.position.x + i * sw, bar.position.y, sw, bar.size.y), UI.RED)
