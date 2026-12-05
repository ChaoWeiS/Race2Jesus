class_name FX
extends Node2D
## Little celebration effects: floating hearts, confetti bursts and a big "GO!" pop.

static var _heart_pts := PackedVector2Array()


static func heart_points() -> PackedVector2Array:
	if _heart_pts.is_empty():
		for i in 40:
			var t := TAU * float(i) / 40.0
			var x := 16.0 * pow(sin(t), 3)
			var y := -(13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t))
			_heart_pts.append(Vector2(x, y) / 16.0)
	return _heart_pts


## Spawns `count` hearts that float up from `pos`.
func hearts(pos: Vector2, count := 8, size := 26.0) -> void:
	for i in count:
		var h := FloatingHeart.new()
		h.position = pos + Vector2(randf_range(-60, 60), randf_range(-30, 20))
		h.velocity = Vector2(randf_range(-90, 90), randf_range(-320, -180))
		h.size = size * randf_range(0.7, 1.3)
		h.color = [UI.RED, Color("ff8fab"), Color("f15bb5"), UI.GOLD].pick_random()
		add_child(h)


## Confetti falling over the whole screen (or a burst at a point).
func confetti(at := Vector2(-1, -1), amount := 160) -> void:
	var p := CPUParticles2D.new()
	p.amount = amount
	p.one_shot = true
	p.explosiveness = 0.85 if at.x >= 0 else 0.2
	p.lifetime = 3.5
	p.position = at if at.x >= 0 else Vector2(Layout.W * 0.5, -20)
	if at.x < 0:
		p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
		p.emission_rect_extents = Vector2(Layout.W * 0.5, 10)
		p.direction = Vector2(0, 1)
		p.spread = 25.0
		p.initial_velocity_min = 120.0
		p.initial_velocity_max = 320.0
	else:
		p.direction = Vector2(0, -1)
		p.spread = 70.0
		p.initial_velocity_min = 350.0
		p.initial_velocity_max = 700.0
	p.gravity = Vector2(0, 420)
	p.damping_min = 30.0
	p.damping_max = 80.0
	p.angular_velocity_min = -540.0
	p.angular_velocity_max = 540.0
	p.angle_min = 0.0
	p.angle_max = 360.0
	p.scale_amount_min = 10.0
	p.scale_amount_max = 18.0
	var g := Gradient.new()
	g.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	var cols := [UI.RED, UI.GOLD, Color("4d96ff"), Color("6bd968"), Color("f15bb5"), Color("9b5de5"), Color.WHITE]
	var offs := PackedFloat32Array()
	for i in cols.size():
		offs.append(float(i) / cols.size())
	g.offsets = offs
	g.colors = PackedColorArray(cols)
	p.color_initial_ramp = g
	add_child(p)
	p.emitting = true
	get_tree().create_timer(p.lifetime + 1.0).timeout.connect(p.queue_free)


class FloatingHeart:
	extends Node2D
	var velocity := Vector2.ZERO
	var size := 26.0
	var color := Color.RED
	var life := 1.6
	var _age := 0.0

	func _process(delta: float) -> void:
		_age += delta
		position += velocity * delta
		velocity *= 1.0 - 1.5 * delta
		velocity.y -= 40.0 * delta
		rotation = sin(_age * 6.0) * 0.2
		modulate.a = clampf(1.0 - (_age - life * 0.6) / (life * 0.4), 0.0, 1.0)
		if _age >= life:
			queue_free()
		queue_redraw()

	func _draw() -> void:
		var pts := FX.heart_points()
		var outline := PackedVector2Array()
		var fill := PackedVector2Array()
		for p in pts:
			outline.append(p * (size + 4.0))
			fill.append(p * size)
		draw_colored_polygon(outline, UI.INK)
		draw_colored_polygon(fill, color)
		draw_circle(Vector2(-size * 0.35, -size * 0.35), size * 0.15, Color(1, 1, 1, 0.7))
