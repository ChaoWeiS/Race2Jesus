class_name UI
extends RefCounted
## Colours, fonts and widget builders for the "Joyful Sunday School Arcade" look:
## sky blue, grass green, divine gold, chunky pill buttons with hard shadows.

const SKY := Color("4cb3f5")
const SKY_LIGHT := Color("bfe8ff")
const GRASS := Color("5cc24a")
const GRASS_DEEP := Color("3b9a2e")
const GOLD := Color("ffc93c")
const GOLD_DEEP := Color("d99a00")
const INK := Color("1f2a44")
const RED := Color("ff5a5f")
const CREAM := Color("fff8e7")
const SILVER := Color("cfd8e3")
const BRONZE := Color("e0a06b")

static var display_font: Font
static var body_font: Font


static func init_fonts() -> void:
	if display_font:
		return
	display_font = load("res://assets/fonts/LilitaOne-Regular.ttf")
	var nunito := FontVariation.new()
	nunito.base_font = load("res://assets/fonts/Nunito.ttf")
	var wght: int = TextServerManager.get_primary_interface().name_to_tag("wght")
	nunito.variation_opentype = {wght: 850}
	body_font = nunito


## Rounded card with a thick ink border and a "hard" shadow (a fat bottom border).
static func card_style(bg: Color, radius := 32, border := 5, shadow := 10) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.border_color = INK
	s.set_border_width_all(border)
	s.border_width_bottom = border + shadow
	s.set_content_margin_all(24)
	s.content_margin_bottom = 24 + shadow
	s.anti_aliasing = true
	return s


static func panel(bg: Color, radius := 32, border := 5, shadow := 10) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", card_style(bg, radius, border, shadow))
	return p


static func label(text: String, size: int, color := INK, display := true, outline := 0) -> Label:
	var l := Label.new()
	l.text = text
	var ls := LabelSettings.new()
	ls.font = display_font if display else body_font
	ls.font_size = size
	ls.font_color = color
	if outline > 0:
		ls.outline_size = outline
		ls.outline_color = INK
	l.label_settings = ls
	return l


static func _button_style(bg: Color, pressed: bool, radius: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.border_color = INK
	s.set_border_width_all(5)
	s.border_width_bottom = 7 if pressed else 13
	s.content_margin_left = 36
	s.content_margin_right = 36
	s.content_margin_top = 12 + (6 if pressed else 0)
	s.content_margin_bottom = 8
	s.anti_aliasing = true
	return s


## Pill-shaped arcade button that "clacks" down when pressed.
static func button(text: String, bg := GOLD, size := 40, fg := INK, radius := 999) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_override("font", display_font)
	b.add_theme_font_size_override("font_size", size)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(c, fg)
	b.add_theme_color_override("font_disabled_color", fg.lerp(Color(0.5, 0.5, 0.5), 0.5))
	b.add_theme_stylebox_override("normal", _button_style(bg, false, radius))
	b.add_theme_stylebox_override("hover", _button_style(bg.lightened(0.15), false, radius))
	b.add_theme_stylebox_override("pressed", _button_style(bg.darkened(0.1), true, radius))
	b.add_theme_stylebox_override("hover_pressed", _button_style(bg.darkened(0.1), true, radius))
	b.add_theme_stylebox_override("disabled", _button_style(bg.lerp(Color(0.8, 0.8, 0.8), 0.65), false, radius))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return b


## Changes a button's side padding in every state (so it doesn't jump on hover).
static func pad(b: Button, h: int, v := -1) -> void:
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var sb := b.get_theme_stylebox(st)
		sb.content_margin_left = h
		sb.content_margin_right = h
		if v >= 0:
			sb.content_margin_top = v + (6 if st.contains("pressed") else 0)
			sb.content_margin_bottom = v


## Coloured circle with a rank number (gold / silver / bronze for the podium).
static func rank_color(place: int) -> Color:
	match place:
		1: return GOLD
		2: return SILVER
		3: return BRONZE
	return Color("9fd3ff")


static func ordinal(n: int) -> String:
	if n % 100 in [11, 12, 13]:
		return "%dth" % n
	match n % 10:
		1: return "%dst" % n
		2: return "%dnd" % n
		3: return "%drd" % n
	return "%dth" % n
