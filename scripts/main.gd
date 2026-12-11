extends Node2D
## Jesus Run – the big screen. This is the referee: it owns the race, and the
## phones only send footsteps (through the relay, see net.gd).
##
## Modes: SPRINT (tap left, right) and HURDLES (same, but press BOTH buttons to jump each hurdle).
## Keys: Enter = start / play again, F11 = full screen, B = add a test bot, M = switch mode.
## Command line (after --): --relay=ws://host:port  --autostart=N  --quit-after-race

enum Phase { CONNECTING, LOBBY, HOWTO, COUNTDOWN, RACING, FINISHED }

const PHASE_NAMES := {
	Phase.CONNECTING: "lobby", Phase.LOBBY: "lobby", Phase.HOWTO: "howto", Phase.COUNTDOWN: "countdown",
	Phase.RACING: "racing", Phase.FINISHED: "finished",
}
const COLORS := ["ff5a5f", "ffb627", "4d96ff", "6bd968", "9b5de5", "f15bb5", "2ec4b6", "ffe14d",
	"00bbf9", "a3e635", "ff8fab", "c77dff", "fb8500", "06d6a0", "e63946", "8ecae6",
	"ffafcc", "b5e48c", "f4a261", "90e0ef", "cdb4db", "ffd166", "ef476f", "118ab2"]
const TRACK_LENGTHS := [["SHORT", 30], ["NORMAL", 50], ["LONG", 80]]
const MIN_PLAYERS := 2
const MAX_STEPS_PER_SEC := 20.0  # sustained tapping faster than this is a cheat or a stuck finger…
const STEP_BURST := 8.0          # …but taps that arrive bunched up (slow frame, Wi-Fi hiccup) still count
const KAYAK_STROKES_PER_SEC := 8.0   # kayak: about as fast as anyone can really rock a phone
const KAYAK_BURST := 4.0
const LOBBY_DROP_GRACE := 20.0   # seconds an offline player keeps their spot in the lobby
const SETTINGS_PATH := "user://settings.cfg"
const MODES := [["SPRINT", "sprint"], ["HURDLES", "hurdles"], ["KAYAK", "kayak"], ["TUG OF WAR", "tug"]]
const HOWTO := {   # instructions screen before the first race (modes not listed start straight away)
	"hurdles": {"title": "HURDLES!", "rules": [
		"Tap LEFT, RIGHT, LEFT, RIGHT to run.",
		"At a hurdle, press BOTH buttons at the same time to JUMP!",
		"Tap just one foot at a hurdle and you TRIP and stay STUCK until you press both!"],
		"practice": "Try it on your phone now! Practice jumps:", "done": "JUMPED!"},
	"kayak": {"title": "KAYAK RACE!", "rules": [
		"Hold your phone upright, like a paddle handle.",
		"TILT it LEFT, then RIGHT, then LEFT… every tilt is a paddle stroke!",
		"Tilt faster to paddle faster. First boat to reach Jesus wins!"],
		"practice": "Try it on your phone now! Practice paddling:", "done": "PADDLED!"},
	"tug": {"title": "TUG OF WAR WITH JESUS!", "rules": [
		"RED team pulls left, BLUE team pulls right. Jesus is the referee!",
		"When it says PULL!, tap the PULL button as fast as you can!",
		"Drag the ribbon past your team's line to win. Every player counts!"],
		"practice": "Try it on your phone now! Practice pulls:", "done": "PULLED!"},
}
const HOWTO_TIME := 20.0         # seconds the hurdles instructions stay up (host can skip)
const TRIP_FX_MS := 350          # at most one stumble animation/sound this often
const HURDLE_PAIR_MS := 300      # LEFT + RIGHT arriving this close together at a hurdle = a jump
const BUILD := "dev"             # replaced with the git commit by the GitHub build
const HURDLE_GAP := 3.0          # extra track space (in steps) each hurdle takes up
const ROUND_OPTIONS := [["1 RACE", 1], ["BEST OF 3", 3], ["BEST OF 5", 5]]
const NEXT_RACE_DELAY := 10.0    # series: seconds between races (host can start sooner)
const DNF_PENALTY := 10.0        # series: didn't finish = slowest finisher's time + this
const IDLE_START_MS := 3000      # once someone has finished, standing still this long starts the warning…
const IDLE_ANYTIME_MS := 20000   # …or this long at any point in the race
const IDLE_COUNTDOWN_MS := 5000  # then the warning counts down 5 s; any tap cancels it, 0 = removed


class Player:
	var pid := ""
	var name := ""
	var color := Color.WHITE
	var order := 0
	var steps := 0
	var last_foot := ""
	var finished := false
	var place := 0
	var finish_time := 0.0
	var in_race := false
	var connected := true
	var left_game := false          # pressed LEAVE during/after a race: kept in the results until Play Again
	var removed_idle := false       # removed for standing still (shown in this race's results)
	var last_active_ms := 0         # last tap of any kind (for the "still there?" countdown)
	var idle_deadline_ms := 0       # > 0 while the "move or be removed" countdown runs
	var idle_shown := -1
	var total_time := 0.0           # series: sum of this series' race times
	var race_score := 0.0           # series: time counted for the race just finished
	var race_dnf := false
	var team := ""                  # tug of war: "red", "blue" or "" (not picked yet)
	var tap_times: Array = []       # tug of war: recent PULL taps (ms)
	var pulls := 0
	var pull_tokens := 4.0
	var last_pull_ms := 0
	var dropped_at := 0.0
	var is_bot := false
	var bot_rate := 6.0
	var bot_timer := 0.0
	var last_step_ms := 0
	var step_tokens := STEP_BURST    # token bucket for the tapping speed limit
	var trips := 0                  # hurdles this runner tripped at (each counted once)
	var last_trip_ms := 0
	var last_trip_step := -1
	var hurdle_tap_foot := ""       # a single foot pressed at a hurdle, waiting to see if the other follows
	var hurdle_tap_ms := 0
	var last_seq := 0               # number of the last tap message from this phone (echoed as "ack")
	var practiced := false
	var hurdle_nodes: Array[Hurdle] = []
	var runner: Runner


var phase := Phase.CONNECTING
var players := {}                 # pid -> Player
var track_length := 50
var rounds := 1                   # races in this game (1, 3 or 5): total time decides the winner
var round_i := 0                  # which race of the series is being run (1-based)
var next_race_t := -1.0           # series: countdown to the next race after the results
var tug: TugGame
var tug_score := {"red": 0, "blue": 0}
var _rope_send_t := 0.0
var race_mode := "sprint"
var hurdles: Array[int] = []      # step numbers where a hurdle stands (hurdles mode)
var howto_t := 0.0
var howto_time := HOWTO_TIME
var countdown_n := 3
var countdown_t := 0.0
var race_time := 0.0
var finish_count := 0
var end_timer := -1.0
var _join_counter := 0
var _bot_counter := 0
var _hug_queue: Array[Player] = []
var _hug_busy := false
var _standings_dirty := true
var _standings_t := 0.0
var _clock := 0.0

# command-line test options
var _autostart := 0
var _next_delay := NEXT_RACE_DELAY
var _quit_after_race := false
var _shot_dir := ""      # dev: save a screenshot every 0.5 s into this folder
var _shot_t := 0.0
var _shot_n := 0

# world
var background: Node2D
var track: Node2D
var jesus: JesusFigure
var audience: Node2D
var fx: FX

# UI
var ui: CanvasLayer
var standings: HBoxContainer
var code_label: Label
var url_label: Label
var lobby_card: Control
var qr_rect: TextureRect
var qr_hint: Label
var lobby_code: Label
var lobby_url: Label
var roster: GridContainer
var roster_title: Label
var start_btn: Button
var start_note: Label
var length_btns: Array[Button] = []
var mode_btns: Array[Button] = []
var round_btns: Array[Button] = []
var len_row: Control
var shuffle_btn: Button
var results_title: Label
var results_timer: Label
var results_btn: Button
var howto_card: Control
var howto_timer: Label
var howto_practice: HFlowContainer
var howto_title: Label
var howto_rules: Array[Label] = []
var howto_prac_label: Label
var howto_demo: HowtoDemo
var big_label: Label
var results_card: Control
var results_grid: GridContainer
var connect_card: Control
var relay_edit: LineEdit
var connect_status: Label
var offline_banner: Label

var _web_play_base := ""   # GitHub Pages: phones open <this>?room=…&relay=… (served next to the big screen)
var _sfx := {}
var _step_players: Array[AudioStreamPlayer] = []
var _step_sfx: AudioStream
var _splash_sfx: AudioStream


# =============================================================== setup ===

func _ready() -> void:
	UI.init_fonts()
	randomize()
	_parse_args()
	_build_world()
	_build_ui()
	_load_sfx()

	Net.status_changed.connect(_on_net_status)
	Net.room_ready.connect(_on_room_ready)
	Net.qr_ready.connect(func(tex: Texture2D) -> void: qr_rect.texture = tex)
	Net.player_joined.connect(_on_player_joined)
	Net.player_dropped.connect(_on_player_dropped)
	Net.player_quit.connect(_on_player_quit)
	Net.player_message.connect(_on_player_message)

	_set_phase(Phase.CONNECTING)
	_web_play_base = _detect_web_play_base()
	Net.use_relay_qr = _web_play_base == ""
	var url := _default_relay_url()
	relay_edit.text = url
	Net.connect_to_relay(url)


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--autostart="):
			_autostart = int(a.get_slice("=", 1))
		elif a.begins_with("--shot-dir="):
			_shot_dir = a.get_slice("=", 1)
		elif a == "--quit-after-race":
			_quit_after_race = true
		elif a.begins_with("--howto-time="):
			howto_time = float(a.get_slice("=", 1))
		elif a.begins_with("--rounds="):
			rounds = int(a.get_slice("=", 1))
		elif a.begins_with("--next-delay="):
			_next_delay = float(a.get_slice("=", 1))
		elif a.begins_with("--mode="):
			race_mode = a.get_slice("=", 1)
		elif a.begins_with("--track="):
			track_length = clampi(int(a.get_slice("=", 1)), 5, 200)


func _default_relay_url() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--relay="):
			return a.substr(8)
	if OS.has_feature("web"):
		var from_page = JavaScriptBridge.eval("new URLSearchParams(window.location.search).get('relay') || ''", true)
		if from_page is String and from_page != "":
			return from_page
		# Served by the relay itself (http://computer:8080/host)? Then the relay is right here.
		var same_origin = JavaScriptBridge.eval(
			"location.pathname.startsWith('/host') ? (location.protocol === 'https:' ? 'wss://' : 'ws://') + location.host : ''", true)
		if same_origin is String and same_origin != "":
			return same_origin
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		var saved := str(cfg.get_value("net", "relay_url", ""))
		# A "localhost" relay only makes sense on the computer running it, not on the public web page.
		var on_public_web := OS.has_feature("web") and str(JavaScriptBridge.eval("location.hostname", true)) not in ["localhost", "127.0.0.1"]
		if saved != "" and not (on_public_web and saved.find("localhost") != -1):
			return saved
	return str(ProjectSettings.get_setting("race2jesus/relay_url", "ws://localhost:8080"))


## On the public web page the phone controller sits next to the game, in play/.
## Using it means phones always get the newest controller, whatever version the relay runs.
func _detect_web_play_base() -> String:
	if not OS.has_feature("web"):
		return ""
	var base = JavaScriptBridge.eval("""(function(){
		if (location.pathname.startsWith('/host') || typeof qrcode === 'undefined') return '';
		return location.origin + location.pathname.replace(/[^\\/]*$/, '') + 'play/';
	})()""", true)
	return base if base is String else ""


## Draws a QR code with the qrcode.js library loaded in the web page.
func _make_qr_texture(text: String) -> Texture2D:
	var js := """(function(t){ var q = qrcode(0, 'M'); q.addData(t); q.make();
		var n = q.getModuleCount(), s = ''; for (var r = 0; r < n; r++) for (var c = 0; c < n; c++) s += q.isDark(r, c) ? '1' : '0';
		return n + ':' + s; })(%s)""" % JSON.stringify(text)
	var res = JavaScriptBridge.eval(js, true)
	if not (res is String) or res.find(":") == -1:
		return null
	var n := int(res.get_slice(":", 0))
	var bits: String = res.get_slice(":", 1)
	var scale := 8
	var border := 2
	var size := (n + border * 2) * scale
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	img.fill(Color.WHITE)
	for r in n:
		for c in n:
			if bits[r * n + c] == "1":
				img.fill_rect(Rect2i((c + border) * scale, (r + border) * scale, scale, scale), Color.BLACK)
	return ImageTexture.create_from_image(img)


func _save_relay_url(url: String) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("net", "relay_url", url)
	cfg.save(SETTINGS_PATH)


func _build_world() -> void:
	background = Node2D.new()
	background.set_script(preload("res://scripts/background.gd"))
	add_child(background)

	track = Node2D.new()
	track.y_sort_enabled = true
	add_child(track)

	jesus = JesusFigure.new()
	jesus.home_y = (Layout.LANE_TOP + Layout.LANE_BOTTOM) * 0.5 + 30.0
	jesus.position = Vector2(Layout.JESUS_X, jesus.home_y)
	jesus.target_y = jesus.home_y
	track.add_child(jesus)

	tug = TugGame.new()
	tug.visible = false
	add_child(tug)

	audience = Node2D.new()
	audience.set_script(preload("res://scripts/audience.gd"))
	add_child(audience)

	fx = FX.new()
	add_child(fx)


func _load_sfx() -> void:
	for n in ["beep", "go", "join", "hug", "cheer", "fanfare", "jump", "trip"]:
		var p := AudioStreamPlayer.new()
		p.stream = load("res://assets/sfx/%s.wav" % n)
		add_child(p)
		_sfx[n] = p
	_sfx["cheer"].volume_db = -4.0
	_step_sfx = load("res://assets/sfx/step.wav")
	_splash_sfx = load("res://assets/sfx/splash.wav")
	for i in 8:
		var p := AudioStreamPlayer.new()
		p.stream = _step_sfx
		p.volume_db = -9.0
		add_child(p)
		_step_players.append(p)


func _play(n: String, pitch := 1.0) -> void:
	var p: AudioStreamPlayer = _sfx.get(n)
	if p:
		p.pitch_scale = pitch
		p.play()


func _play_step() -> void:
	for p in _step_players:
		if not p.playing:
			p.stream = _splash_sfx if race_mode == "kayak" else _step_sfx
			p.pitch_scale = randf_range(0.85, 1.25)
			p.play()
			return


# ================================================================== UI ===

func _build_ui() -> void:
	ui = CanvasLayer.new()
	add_child(ui)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(root)

	_build_top_bar(root)
	_build_lobby_card(root)
	_build_results_card(root)
	_build_howto_card(root)
	_build_connect_card(root)

	big_label = UI.label("3", 360, UI.GOLD, true, 36)
	big_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	big_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	big_label.size = Vector2(1200, 500)
	big_label.position = Vector2(Layout.W * 0.5 - 600, 340)
	big_label.pivot_offset = big_label.size * 0.5
	big_label.label_settings.shadow_color = UI.INK
	big_label.label_settings.shadow_offset = Vector2(0, 18)
	big_label.label_settings.shadow_size = 1
	big_label.visible = false
	big_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(big_label)

	offline_banner = UI.label("Reconnecting to the relay…", 30, Color.WHITE, true)
	offline_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var sb := UI.card_style(UI.RED, 999, 4, 6)
	sb.set_content_margin_all(12)
	sb.content_margin_left = 30
	sb.content_margin_right = 30
	offline_banner.add_theme_stylebox_override("normal", sb)
	offline_banner.position = Vector2(Layout.W * 0.5 - 260, Layout.TOP_BAR_H + 18)
	offline_banner.size = Vector2(520, 0)
	offline_banner.visible = false
	root.add_child(offline_banner)


func _build_top_bar(root: Control) -> void:
	var bar := UI.panel(UI.CREAM, 0, 5, 8)
	var st: StyleBoxFlat = bar.get_theme_stylebox("panel")
	st.corner_radius_bottom_left = 36
	st.corner_radius_bottom_right = 36
	st.border_width_top = 0
	st.set_content_margin_all(14)
	st.content_margin_left = 28
	st.content_margin_right = 28
	st.content_margin_bottom = 20
	bar.position = Vector2(40, 0)
	bar.size = Vector2(Layout.W - 80, Layout.TOP_BAR_H)
	bar.custom_minimum_size = bar.size
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bar)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	bar.add_child(row)

	var code_box := UI.panel(UI.GOLD, 22, 4, 6)
	code_box.get_theme_stylebox("panel").set_content_margin_all(8)
	code_box.get_theme_stylebox("panel").content_margin_left = 20
	code_box.get_theme_stylebox("panel").content_margin_right = 20
	row.add_child(code_box)
	var code_col := VBoxContainer.new()
	code_col.add_theme_constant_override("separation", -8)
	code_box.add_child(code_col)
	var code_cap := UI.label("JOIN CODE", 20, UI.INK, false)
	code_cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	code_col.add_child(code_cap)
	code_label = UI.label("····", 52, UI.INK)
	code_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	code_col.add_child(code_label)

	var url_col := VBoxContainer.new()
	url_col.alignment = BoxContainer.ALIGNMENT_CENTER
	url_col.custom_minimum_size.x = 300
	row.add_child(url_col)
	url_col.add_child(UI.label("JESUS RUN", 40, UI.GOLD, true, 10))
	url_label = UI.label("connecting…", 20, UI.INK, false)
	url_label.clip_text = true
	url_label.custom_minimum_size.x = 300
	url_col.add_child(url_label)
	var ver := UI.label("version " + BUILD, 14, Color(UI.INK, 0.45), false)
	url_col.add_child(ver)

	var sep := ColorRect.new()
	sep.color = Color(UI.INK, 0.2)
	sep.custom_minimum_size = Vector2(4, 0)
	row.add_child(sep)

	standings = HBoxContainer.new()
	standings.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	standings.alignment = BoxContainer.ALIGNMENT_BEGIN
	standings.add_theme_constant_override("separation", 12)
	standings.clip_contents = true
	row.add_child(standings)

	var fs_btn := UI.button("FULL SCREEN", Color("9fd3ff"), 22)
	UI.pad(fs_btn, 18)
	fs_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	fs_btn.pressed.connect(_toggle_fullscreen)
	row.add_child(fs_btn)


func _build_lobby_card(root: Control) -> void:
	lobby_card = UI.panel(UI.CREAM, 40, 6, 14)
	lobby_card.position = Vector2(390, 190)
	lobby_card.custom_minimum_size = Vector2(1020, 0)
	root.add_child(lobby_card)

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 36)
	lobby_card.add_child(cols)

	# --- left: how to join
	var left := VBoxContainer.new()
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_theme_constant_override("separation", 6)
	cols.add_child(left)
	var title := UI.label("SCAN TO JOIN!", 44, UI.GOLD, true, 10)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(title)
	var qr_frame := UI.panel(Color.WHITE, 24, 5, 8)
	qr_frame.get_theme_stylebox("panel").set_content_margin_all(12)
	qr_frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	left.add_child(qr_frame)
	qr_rect = TextureRect.new()
	qr_rect.custom_minimum_size = Vector2(300, 300)
	qr_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	qr_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	qr_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	qr_frame.add_child(qr_rect)
	qr_hint = UI.label("or open this on your phone:", 22, UI.INK, false)
	qr_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(qr_hint)
	lobby_url = UI.label("", 24, Color("2a6fb0"), false)
	lobby_url.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lobby_url.custom_minimum_size.x = 360
	lobby_url.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	left.add_child(lobby_url)
	lobby_code = UI.label("", 30, UI.INK, true)
	lobby_code.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(lobby_code)

	# --- right: who's in + start
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 14)
	cols.add_child(right)
	roster_title = UI.label("Waiting for runners…", 40, UI.INK)
	right.add_child(roster_title)

	var roster_scroll := ScrollContainer.new()
	roster_scroll.custom_minimum_size = Vector2(0, 160)
	roster_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(roster_scroll)
	roster = GridContainer.new()
	roster.columns = 2
	roster.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster.add_theme_constant_override("h_separation", 12)
	roster.add_theme_constant_override("v_separation", 10)
	roster_scroll.add_child(roster)

	var mode_row := HFlowContainer.new()
	mode_row.add_theme_constant_override("separation", 10)
	right.add_child(mode_row)
	mode_row.add_child(UI.label("MODE:", 28, UI.INK))
	for i in MODES.size():
		var mb := UI.button(MODES[i][0], Color.WHITE, 22, UI.INK)
		mb.toggle_mode = true
		for st in ["pressed", "hover_pressed"]:
			var sel: StyleBoxFlat = mb.get_theme_stylebox(st)
			sel.bg_color = UI.GOLD
		UI.pad(mb, 18)
		mb.pressed.connect(_set_mode.bind(str(MODES[i][1])))
		mode_row.add_child(mb)
		mode_btns.append(mb)
	_set_mode(race_mode)

	var rounds_row := HBoxContainer.new()
	rounds_row.add_theme_constant_override("separation", 10)
	right.add_child(rounds_row)
	rounds_row.add_child(UI.label("RACES:", 28, UI.INK))
	for i in ROUND_OPTIONS.size():
		var rb := UI.button(ROUND_OPTIONS[i][0], Color.WHITE, 22, UI.INK)
		rb.toggle_mode = true
		for st in ["pressed", "hover_pressed"]:
			var sel: StyleBoxFlat = rb.get_theme_stylebox(st)
			sel.bg_color = UI.GOLD
		UI.pad(rb, 18)
		rb.tooltip_text = "Several races in a row: the lowest total time wins" if int(ROUND_OPTIONS[i][1]) > 1 else "One race"
		rb.pressed.connect(_set_rounds.bind(int(ROUND_OPTIONS[i][1])))
		rounds_row.add_child(rb)
		round_btns.append(rb)
	_set_rounds(rounds)

	len_row = HBoxContainer.new()
	len_row.add_theme_constant_override("separation", 10)
	right.add_child(len_row)
	len_row.add_child(UI.label("RACE:", 28, UI.INK))
	for i in TRACK_LENGTHS.size():
		var b := UI.button("%s" % TRACK_LENGTHS[i][0], Color.WHITE, 22, UI.INK)
		b.toggle_mode = true
		for st in ["pressed", "hover_pressed"]:
			var sel: StyleBoxFlat = b.get_theme_stylebox(st)
			sel.bg_color = UI.GOLD
		UI.pad(b, 18)
		b.pressed.connect(_set_track_length.bind(int(TRACK_LENGTHS[i][1])))
		len_row.add_child(b)
		length_btns.append(b)
	var bot_btn := UI.button("+ TEST BOT", Color("e9eef5"), 20)
	UI.pad(bot_btn, 16)
	bot_btn.tooltip_text = "Adds a computer runner so you can try the game alone (key: B)"
	bot_btn.pressed.connect(_add_bot)
	len_row.add_child(bot_btn)
	shuffle_btn = UI.button("SHUFFLE TEAMS", Color("e9eef5"), 20)
	UI.pad(shuffle_btn, 16)
	shuffle_btn.tooltip_text = "Split everyone into two even teams at random"
	shuffle_btn.visible = false
	shuffle_btn.pressed.connect(_shuffle_teams)
	right.add_child(shuffle_btn)
	_set_track_length(track_length)

	start_btn = UI.button("START RACE", UI.GOLD, 54)
	start_btn.pressed.connect(_start_countdown)
	right.add_child(start_btn)
	start_note = UI.label("Need at least 2 runners to start", 24, UI.INK, false)
	start_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	right.add_child(start_note)


func _build_results_card(root: Control) -> void:
	results_card = UI.panel(UI.CREAM, 40, 6, 14)
	results_card.position = Vector2(560, 190)
	results_card.custom_minimum_size = Vector2(800, 0)
	root.add_child(results_card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 16)
	results_card.add_child(col)
	results_title = UI.label("RACE COMPLETE!", 72, UI.GOLD, true, 14)
	results_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(results_title)
	results_grid = GridContainer.new()
	results_grid.columns = 1
	results_grid.add_theme_constant_override("h_separation", 30)
	results_grid.add_theme_constant_override("v_separation", 6)
	results_grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(results_grid)
	results_timer = UI.label("", 30, UI.INK, false)
	results_timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(results_timer)
	results_btn = UI.button("PLAY AGAIN", UI.GOLD, 50)
	results_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	results_btn.pressed.connect(_play_again)
	col.add_child(results_btn)
	var hint := UI.label("Runners who pressed LEAVE on their phone are removed.", 22, UI.INK, false)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(hint)


func _build_connect_card(root: Control) -> void:
	connect_card = UI.panel(UI.CREAM, 40, 6, 14)
	connect_card.position = Vector2(560, 300)
	connect_card.custom_minimum_size = Vector2(800, 0)
	root.add_child(connect_card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	connect_card.add_child(col)
	var t := UI.label("JESUS RUN", 96, UI.GOLD, true, 16)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(t)
	connect_status = UI.label("Connecting to the relay…", 28, UI.INK, false)
	connect_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	connect_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(connect_status)
	col.add_child(UI.label("Relay server address", 24, UI.INK, false))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	col.add_child(row)
	relay_edit = LineEdit.new()
	relay_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	relay_edit.add_theme_font_override("font", UI.body_font)
	relay_edit.add_theme_font_size_override("font_size", 28)
	relay_edit.add_theme_color_override("font_color", UI.INK)
	var es := UI.card_style(Color.WHITE, 18, 4, 0)
	es.set_content_margin_all(12)
	relay_edit.add_theme_stylebox_override("normal", es)
	relay_edit.add_theme_stylebox_override("focus", es)
	relay_edit.text_submitted.connect(func(_t: String) -> void: _connect_pressed())
	row.add_child(relay_edit)
	var b := UI.button("CONNECT", UI.GOLD, 30)
	b.pressed.connect(_connect_pressed)
	row.add_child(b)
	var help := UI.label("Normally you don't need to touch this: it uses the online game server.\nNo internet at church? Start the relay on this computer (cd relay, then npm start) and use ws://localhost:8080.",
		20, Color(UI.INK, 0.75), false)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.custom_minimum_size.x = 740
	col.add_child(help)


func _build_howto_card(root: Control) -> void:
	howto_card = UI.panel(UI.CREAM, 40, 6, 14)
	howto_card.position = Vector2(370, 170)
	howto_card.custom_minimum_size = Vector2(1050, 0)
	root.add_child(howto_card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	howto_card.add_child(col)
	howto_title = UI.label("HURDLES!", 80, UI.GOLD, true, 14)
	howto_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(howto_title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 30)
	col.add_child(row)
	howto_demo = HowtoDemo.new()
	row.add_child(howto_demo)
	var rules := VBoxContainer.new()
	rules.add_theme_constant_override("separation", 16)
	rules.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(rules)
	for line in [["1", "Tap LEFT, RIGHT, LEFT, RIGHT to run.", Color("9fd3ff")],
			["2", "At a hurdle, press BOTH buttons at the same time to JUMP!", UI.GOLD],
			["3", "Tap just one foot at a hurdle and you TRIP and stay STUCK until you press both!", Color("ffb3b5")]]:
		var r := HBoxContainer.new()
		r.add_theme_constant_override("separation", 14)
		var num := UI.panel(line[2], 999, 4, 4)
		num.get_theme_stylebox("panel").set_content_margin_all(2)
		num.get_theme_stylebox("panel").content_margin_left = 16
		num.get_theme_stylebox("panel").content_margin_right = 16
		num.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		num.add_child(UI.label(line[0], 34, UI.INK))
		r.add_child(num)
		var l := UI.label(line[1], 30, UI.INK, true)
		howto_rules.append(l)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 330
		r.add_child(l)
		rules.add_child(r)
	howto_prac_label = UI.label("Try it on your phone now! Practice jumps:", 26, UI.INK, false)
	col.add_child(howto_prac_label)
	howto_practice = HFlowContainer.new()
	howto_practice.add_theme_constant_override("h_separation", 10)
	howto_practice.add_theme_constant_override("v_separation", 8)
	col.add_child(howto_practice)
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 24)
	bottom.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(bottom)
	howto_timer = UI.label("Starting in 20…", 30, UI.INK, false)
	howto_timer.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bottom.add_child(howto_timer)
	var go := UI.button("READY, GO!", UI.GOLD, 44)
	go.pressed.connect(_begin_countdown)
	bottom.add_child(go)


func _refresh_howto() -> void:
	var info: Dictionary = HOWTO.get(race_mode, HOWTO["hurdles"])
	howto_title.text = info.title
	for i in howto_rules.size():
		howto_rules[i].text = info.rules[i]
	howto_prac_label.text = info.practice
	howto_demo.kind = race_mode
	for c in howto_practice.get_children():
		c.queue_free()
	for p in _players_sorted_by_order():
		if not p.in_race:
			continue
		var chip := UI.panel(p.color if p.practiced else Color("e9eef5"), 999, 4, 4)
		var sb: StyleBoxFlat = chip.get_theme_stylebox("panel")
		sb.set_content_margin_all(4)
		sb.content_margin_left = 16
		sb.content_margin_right = 16
		var txt := (p.name + "  " + str(info.done)) if p.practiced else p.name
		chip.add_child(UI.label(txt, 24, UI.INK))
		chip.modulate.a = 1.0 if p.practiced else 0.6
		howto_practice.add_child(chip)


func _set_rounds(n: int) -> void:
	rounds = n
	for i in round_btns.size():
		round_btns[i].set_pressed_no_signal(int(ROUND_OPTIONS[i][1]) == n)
	_broadcast_state()


func _set_mode(m: String) -> void:
	race_mode = m
	for i in mode_btns.size():
		mode_btns[i].set_pressed_no_signal(str(MODES[i][1]) == m)
	var kayak := m == "kayak"
	var is_tug := m == "tug"
	background.set_water(kayak)
	background.set_tug(is_tug)
	jesus.on_water = kayak
	jesus.target_x = TugGame.CENTER_X if is_tug else Layout.JESUS_X
	jesus.home_y = (TugGame.GROUND_Y - 270.0) if is_tug else (Layout.LANE_TOP + Layout.LANE_BOTTOM) * 0.5 + 30.0   # tug: referee at the back
	jesus.go_home()
	tug.visible = is_tug
	if len_row:
		len_row.get_child(0).visible = not is_tug   # "RACE:" length buttons mean nothing in tug of war
		for b in length_btns:
			b.visible = not is_tug
	if shuffle_btn:
		shuffle_btn.visible = is_tug
	for p in players.values():
		p.runner.set_vehicle("kayak" if kayak else ("tug" if is_tug else "run"))
	if start_btn:
		start_btn.text = "START PULLING" if is_tug else "START RACE"
	_apply_team_looks()
	if phase == Phase.LOBBY:
		_refresh_lobby()
	_broadcast_state()


func _connect_pressed() -> void:
	var url := relay_edit.text.strip_edges()
	if url == "":
		return
	if not (url.begins_with("ws://") or url.begins_with("wss://")):
		url = ("wss://" if url.find("localhost") == -1 else "ws://") + url
		relay_edit.text = url
	_save_relay_url(url)
	Net.connect_to_relay(url)


func _toggle_fullscreen() -> void:
	var w := get_window()
	if w.mode == Window.MODE_FULLSCREEN or w.mode == Window.MODE_EXCLUSIVE_FULLSCREEN:
		w.mode = Window.MODE_WINDOWED
	else:
		w.mode = Window.MODE_FULLSCREEN


func _set_track_length(n: int) -> void:
	track_length = n
	for i in length_btns.size():
		length_btns[i].set_pressed_no_signal(int(TRACK_LENGTHS[i][1]) == n)
	_broadcast_state()


func _refresh_lobby() -> void:
	for c in roster.get_children():
		c.queue_free()
	var list := _players_sorted_by_order()
	start_btn.text = "START PULLING" if race_mode == "tug" else "START RACE"
	if race_mode == "tug":
		_refresh_tug_lobby(list)
		return
	roster_title.text = "Waiting for runners…" if list.is_empty() else "RUNNERS (%d)" % list.size()
	for p in list:
		var chip := UI.panel(p.color if p.connected else Color(0.8, 0.8, 0.8), 999, 4, 5)
		var sb: StyleBoxFlat = chip.get_theme_stylebox("panel")
		sb.set_content_margin_all(6)
		sb.content_margin_left = 18
		sb.content_margin_right = 8
		chip.custom_minimum_size = Vector2(300, 0)
		var row := HBoxContainer.new()
		chip.add_child(row)
		var nm := UI.label(p.name + ("  (bot)" if p.is_bot else ("" if p.connected else "  (offline)")), 26,
			UI.INK if p.color.get_luminance() > 0.45 or not p.connected else Color.WHITE)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.clip_text = true
		row.add_child(nm)
		var kick := UI.button("X", Color.WHITE, 20, UI.RED)
		UI.pad(kick, 12, 2)
		kick.tooltip_text = "Remove %s" % p.name
		kick.pressed.connect(_kick.bind(p.pid))
		row.add_child(kick)
		roster.add_child(chip)
	var n := list.size()
	start_btn.disabled = n < MIN_PLAYERS
	start_note.text = "Need at least %d runners to start" % MIN_PLAYERS if n < MIN_PLAYERS else "Press START (or Enter) when everyone is in!"


func _player_chip(p: Player, bg: Color) -> Control:
	var chip := UI.panel(bg if p.connected else Color(0.8, 0.8, 0.8), 999, 4, 5)
	var sb: StyleBoxFlat = chip.get_theme_stylebox("panel")
	sb.set_content_margin_all(6)
	sb.content_margin_left = 18
	sb.content_margin_right = 8
	chip.custom_minimum_size = Vector2(280, 0)
	var row := HBoxContainer.new()
	chip.add_child(row)
	var nm := UI.label(p.name + ("  (bot)" if p.is_bot else ("" if p.connected else "  (offline)")), 26,
		UI.INK if bg.get_luminance() > 0.45 or not p.connected else Color.WHITE)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm.clip_text = true
	row.add_child(nm)
	var kick := UI.button("X", Color.WHITE, 20, UI.RED)
	UI.pad(kick, 12, 2)
	kick.tooltip_text = "Remove %s" % p.name
	kick.pressed.connect(_kick.bind(p.pid))
	row.add_child(kick)
	return chip


## Tug of war lobby: RED and BLUE columns, filled as people pick a team on their phone.
func _refresh_tug_lobby(list: Array[Player]) -> void:
	var counts := _team_counts()
	var picking: int = list.size() - int(counts.red) - int(counts.blue)
	roster_title.text = "Pick a team on your phone!" if list.is_empty() else (
		"TEAMS: %d v %d" % [counts.red, counts.blue] + ("   (%d still picking)" % picking if picking > 0 else ""))
	for team in ["red", "blue"]:
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 8)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(UI.label("RED TEAM" if team == "red" else "BLUE TEAM", 28, TugGame.team_color(team)))
		for p in list:
			if p.team == team:
				col.add_child(_player_chip(p, TugGame.team_color(team)))
		roster.add_child(col)
	var ok := list.size() >= MIN_PLAYERS
	start_btn.disabled = not ok
	start_note.text = "Need at least 2 players" if not ok else (
		"Anyone still picking joins the smaller team. Press START (or Enter)!")


func _team_counts() -> Dictionary:
	var c := {"red": 0, "blue": 0}
	for p in players.values():
		if p.team == "red" or p.team == "blue":
			c[p.team] += 1
	return c


func _team_members(team: String) -> Array:
	var out := []
	for p in _players_sorted_by_order():
		if p.team == team and p.in_race:
			out.append(p)
	return out


## Players who haven't picked go to the smaller team (and both teams get at least one).
func _balance_teams() -> void:
	for p in _players_sorted_by_order():
		if p.team == "":
			var c := _team_counts()
			p.team = "red" if c.red <= c.blue else "blue"
	var c2 := _team_counts()
	for p in _players_sorted_by_order():   # everyone picked the same team: move the last joiner
		if c2.red == 0 or c2.blue == 0:
			if (c2.red == 0 and p.team == "blue" and c2.blue > 1) or (c2.blue == 0 and p.team == "red" and c2.red > 1):
				p.team = "red" if c2.red == 0 else "blue"
				c2 = _team_counts()
	_apply_team_looks()


func _shuffle_teams() -> void:
	var list := _players_sorted_by_order()
	list.shuffle()
	for i in list.size():
		list[i].team = "red" if i % 2 == 0 else "blue"
	_apply_team_looks()
	_refresh_lobby()
	_broadcast_state()


## Tug of war: runners wear their team's colour and face the rope.
func _apply_team_looks() -> void:
	for p in players.values():
		if race_mode == "tug":
			p.runner.set_color(TugGame.team_color(p.team) if p.team != "" else p.color)
			p.runner.set_facing(-1 if p.team == "blue" else 1)
		else:
			p.runner.set_color(p.color)
			p.runner.set_facing(1)
	_relayout()


func _refresh_standings() -> void:
	for c in standings.get_children():
		c.queue_free()
	if phase == Phase.LOBBY or phase == Phase.CONNECTING:
		var hint := UI.label("Scan the QR code to join the race!" if players.is_empty() else "%d runner%s ready" % [players.size(), "" if players.size() == 1 else "s"], 34, UI.INK)
		hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		standings.add_child(hint)
		return
	if race_mode == "tug":
		var sc := UI.label("RED %d – %d BLUE" % [tug_score.red, tug_score.blue] if rounds > 1 else "TUG OF WAR WITH JESUS", 34, UI.INK)
		sc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		standings.add_child(sc)
		if phase == Phase.RACING:
			var tl := UI.label("   %ds left" % ceili(maxf(tug.time_left, 0.0)), 30, UI.RED)
			tl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			standings.add_child(tl)
		return
	var ranked := _ranked_players()
	if rounds > 1:
		var tag := UI.label("RACE %d/%d" % [round_i, rounds], 28, UI.INK)
		tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		standings.add_child(tag)
	var shown := 0
	for p in ranked:
		if shown >= 10:
			break
		shown += 1
		var rank := shown
		var chip := HBoxContainer.new()
		chip.add_theme_constant_override("separation", 6)
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var badge := UI.panel(UI.rank_color(rank) if p.connected or p.finished else Color(0.75, 0.75, 0.75), 999, 4, 4)
		var bs: StyleBoxFlat = badge.get_theme_stylebox("panel")
		bs.set_content_margin_all(2)
		bs.content_margin_left = 12
		bs.content_margin_right = 12
		badge.add_child(UI.label(str(rank), 28, UI.INK))
		chip.add_child(badge)
		var nm := UI.label(p.name, 30, p.color.darkened(0.25) if p.connected else Color(0.5, 0.5, 0.5), true)
		nm.label_settings.outline_size = 0
		if not p.connected and not p.finished:
			nm.text = p.name + " (offline)"
		chip.add_child(nm)
		standings.add_child(chip)


func _show_big(text: String, color: Color) -> void:
	big_label.text = text
	big_label.label_settings.font_color = color
	big_label.visible = true
	big_label.scale = Vector2(1.8, 1.8)
	big_label.modulate.a = 0.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(big_label, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(big_label, "modulate:a", 1.0, 0.15)


func _hide_big(delay := 0.0) -> void:
	var tw := create_tween()
	tw.tween_interval(delay)
	tw.tween_property(big_label, "modulate:a", 0.0, 0.3)
	tw.tween_callback(func() -> void: big_label.visible = false)


func _show_results() -> void:
	results_title.label_settings.font_color = UI.GOLD
	if race_mode == "tug":
		_show_tug_results()
		return
	for c in results_grid.get_children():
		c.queue_free()
	var series := rounds > 1
	var final := not series or round_i >= rounds
	if series:
		results_title.text = ("FINAL STANDINGS!" if final else "RACE %d OF %d DONE!" % [round_i, rounds])
	else:
		results_title.text = "RACE COMPLETE!"
	results_btn.text = "PLAY AGAIN" if final else "START NEXT RACE"
	results_timer.visible = not final
	var ranked := _series_ranked() if series else _ranked_players()
	var cols := 2 if ranked.size() > 8 else 1
	results_grid.columns = cols
	var fsize := 34 if ranked.size() <= 8 else 26
	if series:
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 14)
		var sp := Control.new()
		sp.custom_minimum_size.x = 64 + 14 + (300 if cols == 1 else 220)
		head.add_child(sp)
		var h1 := UI.label("RACE %d" % round_i, 22, Color(UI.INK, 0.6), false)
		h1.custom_minimum_size.x = 170
		head.add_child(h1)
		head.add_child(UI.label("TOTAL", 22, Color(UI.INK, 0.6), false))
		results_grid.add_child(head)
		if cols == 2:
			results_grid.add_child(head.duplicate())
	var rank := 0
	for p in ranked:
		rank += 1
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		var shown_place := rank if series else p.place
		var got_place := series or p.finished
		var badge := UI.panel(UI.rank_color(shown_place) if got_place else Color(0.8, 0.8, 0.8), 999, 4, 4)
		var bs: StyleBoxFlat = badge.get_theme_stylebox("panel")
		bs.set_content_margin_all(2)
		bs.content_margin_left = 14
		bs.content_margin_right = 14
		badge.custom_minimum_size.x = 64
		var num := UI.label(str(shown_place) if got_place else "–", fsize, UI.INK)
		num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge.add_child(num)
		row.add_child(badge)
		var nm := UI.label(p.name, fsize + 4, p.color.darkened(0.2), true)
		nm.custom_minimum_size.x = 300 if cols == 1 else 220
		nm.clip_text = true
		row.add_child(nm)
		var time_txt := _race_time_text(p)
		if race_mode == "hurdles" and p.trips > 0 and not series:
			time_txt += "   %d trip%s" % [p.trips, "" if p.trips == 1 else "s"]
		var tm := UI.label(time_txt, fsize, UI.INK, false)
		if series:
			tm.custom_minimum_size.x = 170
		row.add_child(tm)
		if series:
			row.add_child(UI.label("%.1fs" % p.total_time, fsize, UI.INK, true))
		results_grid.add_child(row)


## This race's time as shown in the results.
func _race_time_text(p: Player) -> String:
	if p.finished:
		return "%.1fs" % p.finish_time
	var why := "DNF"
	if p.removed_idle:
		why = "REMOVED"
	elif p.left_game:
		why = "LEFT"
	elif not p.connected:
		why = "OFFLINE"
	if rounds > 1 and p.race_dnf:
		return "%s +%.0fs" % [why, p.race_score]
	return why


## Series standings: lowest total time first.
func _series_ranked() -> Array[Player]:
	var list: Array[Player] = []
	for p in players.values():
		if p.in_race:
			list.append(p)
	list.sort_custom(func(a: Player, b: Player) -> bool:
		if not is_equal_approx(a.total_time, b.total_time):
			return a.total_time < b.total_time
		return a.order < b.order)
	return list


# =========================================================== game flow ===

func _set_phase(p: Phase) -> void:
	phase = p
	connect_card.visible = p == Phase.CONNECTING
	lobby_card.visible = p == Phase.LOBBY
	results_card.visible = p == Phase.FINISHED
	howto_card.visible = p == Phase.HOWTO
	match p:
		Phase.LOBBY:
			audience.excitement = 0.3
			jesus.celebrating = false
			_refresh_lobby()
		Phase.HOWTO:
			audience.excitement = 0.3
			howto_t = howto_time
			_refresh_howto()
		Phase.COUNTDOWN:
			audience.excitement = 0.55
		Phase.RACING:
			audience.excitement = 0.85
		Phase.FINISHED:
			audience.excitement = 1.0
			jesus.celebrating = true
			_show_results()
	_standings_dirty = true
	_broadcast_state()


func _start_countdown() -> void:
	if phase != Phase.LOBBY or players.size() < MIN_PLAYERS:
		return
	# Offline players don't race.
	for p in players.values():
		if not p.connected:
			_remove_player(p.pid)
	for p in players.values():
		_reset_player(p)
		p.in_race = true
		p.total_time = 0.0
		p.runner.set_waiting(false)
		p.runner.target_x = Layout.START_X - 40.0   # step up to the start line
	round_i = 1
	next_race_t = -1.0
	tug_score = {"red": 0, "blue": 0}
	if race_mode == "tug":
		_balance_teams()
		tug.reset()
	finish_count = 0
	race_time = 0.0
	end_timer = -1.0
	_hug_queue.clear()
	_make_hurdles()
	if HOWTO.has(race_mode):
		_set_phase(Phase.HOWTO)   # explain the twist first; phones get a practice go
	else:
		_begin_countdown()


func _begin_countdown() -> void:
	if phase != Phase.LOBBY and phase != Phase.HOWTO and phase != Phase.FINISHED:
		return
	countdown_n = 3
	countdown_t = 0.0
	_set_phase(Phase.COUNTDOWN)
	_show_big("3", UI.GOLD)
	_play("beep")


func _go() -> void:
	var now := Time.get_ticks_msec()
	for p in players.values():
		p.last_active_ms = now
		p.idle_deadline_ms = 0
	if race_mode == "tug":
		tug.reset()
		for p in players.values():
			p.tap_times = []
			p.pulls = 0
	_set_phase(Phase.RACING)
	_show_big("PULL!" if race_mode == "tug" else "GO!", Color("6bd968"))
	_hide_big(0.7)
	_play("go")
	audience.burst(0.6)


func _reset_player(p: Player) -> void:
	p.steps = 0
	p.last_foot = ""
	p.finished = false
	p.place = 0
	p.finish_time = 0.0
	p.last_step_ms = 0
	p.step_tokens = STEP_BURST
	p.trips = 0
	p.last_trip_ms = 0
	p.last_trip_step = -1
	p.hurdle_tap_foot = ""
	p.practiced = false
	p.removed_idle = false
	p.idle_deadline_ms = 0
	p.idle_shown = -1
	p.race_score = 0.0
	p.race_dnf = false
	p.runner.set_place(0)
	p.runner.set_idle(0)


func _play_again() -> void:
	if phase != Phase.FINISHED:
		return
	if rounds > 1 and round_i < rounds:
		_next_race()
		return
	for p in players.values():
		if not p.connected:
			_remove_player(p.pid)
	for p in players.values():
		_reset_player(p)
		p.in_race = false
		p.runner.set_waiting(false)
		p.runner.target_x = Layout.LOBBY_X
	_hug_queue.clear()
	_clear_hurdles()
	tug.reset()
	tug_score = {"red": 0, "blue": 0}
	if race_mode == "tug":
		jesus.target_x = TugGame.CENTER_X
	jesus.go_home()
	_relayout()
	_set_phase(Phase.LOBBY)


## Series: same runners line up again for the next race.
func _next_race() -> void:
	for p in players.values():
		if p.in_race and not p.connected:
			_remove_player(p.pid)   # left, removed or gone: out of this series
	if race_mode == "tug":
		for p in players.values():
			if p.team != "" and p.connected:   # late joiners who picked a team pull in the next round
				p.in_race = true
				p.runner.set_waiting(false)
		tug.reset()
	for p in players.values():
		if not p.in_race:
			continue
		_reset_player(p)
		p.runner.target_x = Layout.START_X - 40.0
	if _racers().size() == 0:
		next_race_t = -1.0
		round_i = rounds
		_play_again()   # nobody left to race: back to the lobby
		return
	round_i += 1
	next_race_t = -1.0
	finish_count = 0
	race_time = 0.0
	end_timer = -1.0
	_hug_queue.clear()
	jesus.go_home()
	jesus.celebrating = false
	_make_hurdles()
	if race_mode == "tug":
		jesus.target_x = TugGame.CENTER_X
		jesus.go_home()
		_tug_arrange()
	_begin_countdown()


func _racers() -> Array[Player]:
	var list: Array[Player] = []
	for p in players.values():
		if p.in_race:
			list.append(p)
	return list


## Times that count towards the series total. Didn't finish = slowest finisher + DNF_PENALTY.
func _score_race() -> void:
	var slowest := 0.0
	for p in _racers():
		if p.finished:
			slowest = maxf(slowest, p.finish_time)
	if slowest == 0.0:
		slowest = race_time
	for p in _racers():
		p.race_dnf = not p.finished
		p.race_score = p.finish_time if p.finished else slowest + DNF_PENALTY
		p.total_time += p.race_score


func _end_race() -> void:
	_score_race()
	var final := rounds <= 1 or round_i >= rounds
	next_race_t = -1.0 if final else _next_delay
	_set_phase(Phase.FINISHED)
	_play("fanfare" if final else "cheer")
	fx.confetti()
	audience.burst(1.0)
	if final and rounds > 1:
		var best := _series_ranked()
		if best.size() > 0:
			print("SERIES WINNER ", best[0].name)
	if not final:
		results_timer.text = "Next race in %d…" % ceili(next_race_t)
		if _quit_after_race:
			print("RACE %d RESULTS %s" % [round_i, JSON.stringify(_results_summary())])
		return
	if _quit_after_race:
		print("RESULTS ", JSON.stringify(_results_summary()))
		get_tree().create_timer(1.0).timeout.connect(get_tree().quit)


func _results_summary() -> Array:
	var out := []
	for p in _ranked_players():
		out.append({"name": p.name, "place": p.place, "steps": p.steps, "trips": p.trips, "time": snappedf(p.finish_time, 0.01),
			"total": snappedf(p.total_time, 0.01), "removed": p.removed_idle})
	return out


func _process(delta: float) -> void:
	_clock += delta
	if _shot_dir != "":
		_shot_t += delta
		if _shot_t >= 0.5:
			_shot_t = 0.0
			_shot_n += 1
			get_viewport().get_texture().get_image().save_png("%s/shot_%03d.png" % [_shot_dir, _shot_n])
	match phase:
		Phase.LOBBY:
			for p in players.values():
				if not p.connected and _clock - p.dropped_at > LOBBY_DROP_GRACE:
					_remove_player(p.pid)
			if _autostart > 0 and players.size() >= _autostart:
				_autostart = 0
				_start_countdown()
		Phase.HOWTO:
			howto_t -= delta
			howto_timer.text = "Starting in %d…" % ceili(maxf(howto_t, 0.0))
			if howto_t <= 0.0:
				_begin_countdown()
		Phase.COUNTDOWN:
			countdown_t += delta
			if countdown_t >= 1.0:
				countdown_t -= 1.0
				countdown_n -= 1
				if countdown_n > 0:
					_show_big(str(countdown_n), UI.GOLD)
					_play("beep")
					_broadcast_state()
				else:
					_go()
		Phase.RACING when race_mode == "tug":
			race_time += delta
			for p in players.values():
				if p.is_bot and p.in_race and p.team != "":
					p.bot_timer -= delta
					if p.bot_timer <= 0.0:
						p.bot_timer = 1.0 / (p.bot_rate * randf_range(0.8, 1.4))
						_tug_pull(p)
			var w := tug.update(delta, _team_members("red"), _team_members("blue"))
			_tug_arrange()
			_rope_send_t -= delta
			if _rope_send_t <= 0.0:
				_rope_send_t = 0.12
				Net.send_all({"k": "rope", "x": snappedf(tug.rope, 0.01), "t": ceili(maxf(tug.time_left, 0.0))})
				_standings_dirty = true
			if w != "":
				_tug_end(w)
		Phase.RACING:
			race_time += delta
			var now_ms := Time.get_ticks_msec()
			for p in players.values():
				if p.hurdle_tap_foot != "" and now_ms - p.hurdle_tap_ms > HURDLE_PAIR_MS:
					p.hurdle_tap_foot = ""   # only one foot at the hurdle: stumble, stay stuck
					if _at_hurdle(p):
						_trip(p, now_ms)
						_send_state(p)
			for p in players.values():
				if p.is_bot and p.in_race and not p.finished:
					p.bot_timer -= delta
					if p.bot_timer <= 0.0:
						p.bot_timer = 1.0 / (p.bot_rate * randf_range(0.7, 1.3))
						if _at_hurdle(p) and randf() < 0.8:
							_try_jump(p)
						else:   # (sometimes a bot forgets to jump and trips, like people do)
							_try_step(p, "R" if p.last_foot == "L" else "L")
			_watch_idle(now_ms)
			if end_timer > 0.0:
				end_timer -= delta
				if end_timer <= 0.0:
					_end_race()
		Phase.FINISHED:
			if next_race_t > 0.0:
				var before := ceili(next_race_t)
				next_race_t -= delta
				if ceili(next_race_t) != before:
					results_timer.text = "Next race in %d…" % ceili(maxf(next_race_t, 0.0))
					_broadcast_state()
				if next_race_t <= 0.0:
					_next_race()
	_process_hugs()
	_standings_t -= delta
	if _standings_dirty and _standings_t <= 0.0:
		_standings_dirty = false
		_standings_t = 0.15
		_refresh_standings()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ENTER, KEY_KP_ENTER:
				if phase == Phase.LOBBY:
					_start_countdown()
				elif phase == Phase.HOWTO:
					_begin_countdown()
				elif phase == Phase.FINISHED:
					_play_again()
			KEY_F11:
				_toggle_fullscreen()
			KEY_B:
				_add_bot()
			KEY_M:
				if phase == Phase.LOBBY:
					var ids := MODES.map(func(m) -> String: return str(m[1]))
					_set_mode(ids[(ids.find(race_mode) + 1) % ids.size()])


## "Still there?": once someone has finished (or after a long time), a runner who stops tapping
## gets a 5 s countdown on the big screen and their phone. Any tap cancels it; at 0 they're removed.
func _watch_idle(now: int) -> void:
	for p in players.values():
		if p.is_bot or not p.in_race or p.finished or not p.connected:
			continue
		var still: int = now - p.last_active_ms
		if p.idle_deadline_ms == 0:
			if (finish_count > 0 and still >= IDLE_START_MS) or still >= IDLE_ANYTIME_MS:
				p.idle_deadline_ms = now + IDLE_COUNTDOWN_MS
				p.idle_shown = -1
			else:
				continue
		var left: int = ceili(float(p.idle_deadline_ms - now) / 1000.0)
		if now >= p.idle_deadline_ms:
			_remove_idle(p)
		elif left != p.idle_shown:
			p.idle_shown = left
			p.runner.set_idle(left)
			_play("beep", 0.7)
			_send_state(p)


func _remove_idle(p: Player) -> void:
	p.idle_deadline_ms = 0
	p.runner.set_idle(0)
	Net.kick(p.pid, "You stopped running, so you were taken out of the race. Scan the QR code to join again!")
	# Keep them in this race's results (as REMOVED); they're dropped before the next race.
	p.removed_idle = true
	p.connected = false
	p.runner.set_connected(false)
	p.runner.note_override = "REMOVED"
	_standings_dirty = true
	_check_race_end()


func _mark_active(p: Player) -> void:
	p.last_active_ms = Time.get_ticks_msec()
	if p.idle_deadline_ms != 0:
		p.idle_deadline_ms = 0
		p.idle_shown = -1
		p.runner.set_idle(0)
		_send_state(p)


# ============================================================= players ===

func _players_sorted_by_order() -> Array[Player]:
	var list: Array[Player] = []
	for p in players.values():
		list.append(p)
	list.sort_custom(func(a: Player, b: Player) -> bool: return a.order < b.order)
	return list


## Racers only: finished runners by place, then the rest by distance.
func _ranked_players() -> Array[Player]:
	var list: Array[Player] = []
	for p in players.values():
		if p.in_race:
			list.append(p)
	list.sort_custom(func(a: Player, b: Player) -> bool:
		if a.finished and b.finished:
			return a.place < b.place
		if a.finished != b.finished:
			return a.finished
		if a.connected != b.connected:
			return a.connected
		if a.steps != b.steps:
			return a.steps > b.steps
		return a.order < b.order)
	return list


func _next_color() -> Color:
	var used := {}
	for p in players.values():
		used[p.color.to_html(false)] = true
	for hex in COLORS:
		if not used.has(hex):
			return Color(hex)
	return Color.from_hsv(randf(), 0.7, 1.0)


func _add_player(pid: String, p_name: String, is_bot := false) -> Player:
	var p := Player.new()
	p.pid = pid
	p.name = p_name
	p.color = _next_color()
	_join_counter += 1
	p.order = _join_counter
	p.is_bot = is_bot
	p.bot_rate = randf_range(4.5, 8.0)
	p.runner = Runner.new()
	p.runner.setup(p.name, p.color)
	p.runner.set_vehicle("kayak" if race_mode == "kayak" else ("tug" if race_mode == "tug" else "run"))
	track.add_child(p.runner)
	var racing := phase == Phase.HOWTO or phase == Phase.COUNTDOWN or phase == Phase.RACING or phase == Phase.FINISHED
	p.in_race = false
	p.runner.set_waiting(racing)
	if racing and rounds > 1:
		p.runner.waiting_text = "NEXT GAME"
	players[pid] = p
	_relayout()
	# run in from the left edge to the waiting area before the start line
	p.runner.place_at(-120.0, p.runner.target_y)
	p.runner.target_x = Layout.LOBBY_X - (0.0 if not racing else 60.0)
	p.runner.follow_speed = 3.0
	get_tree().create_timer(1.2).timeout.connect(func() -> void:
		if is_instance_valid(p.runner):
			p.runner.follow_speed = 9.0)
	_play("join", randf_range(0.9, 1.2))
	audience.burst(0.35)
	if phase == Phase.LOBBY:
		_refresh_lobby()
	_standings_dirty = true
	_broadcast_state()
	return p


func _remove_player(pid: String) -> void:
	var p: Player = players.get(pid)
	if p == null:
		return
	players.erase(pid)
	_hug_queue.erase(p)
	for h in p.hurdle_nodes:
		h.queue_free()
	if is_instance_valid(p.runner):
		p.runner.queue_free()
	_relayout()
	if phase == Phase.LOBBY:
		_refresh_lobby()
	_standings_dirty = true
	_check_race_end()
	_broadcast_state()


func _kick(pid: String) -> void:
	var p: Player = players.get(pid)
	if p and not p.is_bot:
		Net.kick(pid)
	_remove_player(pid)


func _add_bot() -> void:
	if phase != Phase.LOBBY or players.size() >= COLORS.size():
		return
	_bot_counter += 1
	var names := ["Peter", "Andrew", "James", "John", "Philip", "Thomas", "Matthew", "Martha", "Mary", "Lydia", "Ruth", "Esther"]
	var bot := _add_player("bot%d" % _bot_counter, names[(_bot_counter - 1) % names.size()], true)
	if race_mode == "tug":
		var c := _team_counts()
		bot.team = "red" if c.red <= c.blue else "blue"
		_apply_team_looks()
		_refresh_lobby()


## Re-space lanes and resize runners for the current number of players.
func _relayout() -> void:
	if race_mode == "tug":
		_tug_arrange()
		return
	var list := _players_sorted_by_order()
	var ys := Layout.lane_ys(list.size())
	var h := Layout.runner_height(list.size())
	for i in list.size():
		var p := list[i]
		p.runner.target_y = ys[i]
		p.runner.set_height(h)
		for j in p.hurdle_nodes.size():
			p.hurdle_nodes[j].position = Vector2(_hurdle_x(j), ys[i] - 0.5)
			p.hurdle_nodes[j].height = h
			p.hurdle_nodes[j].queue_redraw()
	jesus.set_height(maxf(240.0, minf(300.0, h * 1.5)))
	background.set_lanes(ys)


func _tug_arrange() -> void:
	var lobby := phase == Phase.LOBBY or phase == Phase.CONNECTING
	var red := []
	var blue := []
	var other := []
	for p in _players_sorted_by_order():
		var playing := lobby or p.in_race
		if p.team == "red" and playing:
			red.append(p.runner)
		elif p.team == "blue" and playing:
			blue.append(p.runner)
		else:
			other.append(p.runner)
	tug.arrange(red, blue, [] if not lobby else other, lobby)
	if not lobby:   # waiting for the next game: stand at the back of the pitch
		for i in other.size():
			other[i].target_x = 120.0 + i * 70.0
			other[i].target_y = Layout.TRACK_TOP + 90.0
	var no_lanes: Array[float] = []
	background.set_lanes(no_lanes)


# ============================================================ messages ===

func _on_net_status(state: String, detail: String) -> void:
	var hosted := Net.relay_url.find("localhost") == -1 and Net.relay_url.find("127.0.0.1") == -1
	match state:
		"connecting":
			if Net.ever_online:
				connect_status.text = "Reconnecting…"
			elif hosted:
				connect_status.text = "Creating a new game…\n(The free game server may need up to a minute to wake up the first time.)"
			else:
				connect_status.text = "Connecting to %s…" % detail
		"offline":
			if hosted:
				connect_status.text = "Still waking up the game server… hang on, retrying."
			else:
				connect_status.text = "Can't reach %s.\nIs the relay running? (cd relay, then npm start)" % detail
		"online":
			connect_status.text = "Connected!"
	offline_banner.visible = state != "online" and phase != Phase.CONNECTING
	if state != "online":
		url_label.text = "reconnecting…" if Net.ever_online else "creating a new game…"


func _on_room_ready(room: String, join_url: String) -> void:
	if _web_play_base != "":
		join_url = "%s?room=%s&relay=%s" % [_web_play_base, room, Net.relay_url.uri_encode()]
		var tex := _make_qr_texture(join_url)
		if tex:
			qr_rect.texture = tex
	print("ROOM %s %s" % [room, join_url])
	code_label.text = room
	var short := join_url.replace("https://", "").replace("http://", "")
	if _web_play_base != "":
		short = _web_play_base.replace("https://", "").replace("http://", "")   # + the code underneath
	url_label.text = short
	lobby_url.text = short
	lobby_code.text = "CODE: %s" % room
	offline_banner.visible = false
	if phase == Phase.CONNECTING:
		_set_phase(Phase.LOBBY)
	else:
		_broadcast_state()   # we reconnected mid-game: refresh every phone


func _on_player_joined(pid: String, p_name: String, _rejoin: bool) -> void:
	var p: Player = players.get(pid)
	if p:
		p.connected = true
		p.last_seq = 0   # a reconnected phone starts numbering its taps again
		p.runner.set_connected(true)
		if phase == Phase.LOBBY:
			_refresh_lobby()
		_standings_dirty = true
		_send_state(p)
		return
	if phase == Phase.CONNECTING:
		_set_phase(Phase.LOBBY)
	if players.size() >= COLORS.size():
		Net.kick(pid, "Sorry, this race is full.")
		return
	_add_player(pid, p_name)


func _on_player_dropped(pid: String) -> void:
	var p: Player = players.get(pid)
	if p == null:
		return
	p.connected = false
	p.dropped_at = _clock
	p.runner.set_connected(false)
	if phase == Phase.LOBBY:
		_refresh_lobby()
	_standings_dirty = true
	_check_race_end()


func _on_player_quit(pid: String) -> void:
	var p: Player = players.get(pid)
	if p and p.in_race and (phase == Phase.RACING or phase == Phase.FINISHED or phase == Phase.COUNTDOWN):
		# Keep their place in this race's results; they're removed at Play Again.
		p.connected = false
		p.left_game = true
		p.runner.set_connected(false)
		_standings_dirty = true
		if phase == Phase.FINISHED:
			_show_results()
		_check_race_end()
		return
	_remove_player(pid)


func _on_player_message(pid: String, data: Dictionary) -> void:
	var p: Player = players.get(pid)
	if p == null:
		return
	# Every tap carries a number; we echo the last one back so the phone can line its
	# step count up with ours exactly (and never drift ahead of the big screen).
	if data.has("n"):
		p.last_seq = maxi(p.last_seq, int(data.get("n", 0)))
	var kind := str(data.get("k", ""))
	if kind == "step" or kind == "jump":
		_mark_active(p)   # any tap, even a "wrong" one, means they're still playing
	match kind:
		"step":
			if not _try_step(p, str(data.get("f", ""))):
				_send_state(p)   # rejected: resync the phone (which foot is next, step count)
		"jump":
			if not _try_jump(p):
				_send_state(p)
		"team":
			var t := str(data.get("t", ""))
			if race_mode == "tug" and (t == "red" or t == "blue") and (phase == Phase.LOBBY or phase == Phase.HOWTO or phase == Phase.FINISHED or not p.in_race):
				p.team = t
				_apply_team_looks()
				if phase == Phase.LOBBY:
					_refresh_lobby()
				elif phase == Phase.HOWTO:
					_refresh_howto()
				_broadcast_state()
		"pull":
			_tug_pull(p)
		"practice":
			if phase == Phase.HOWTO and not p.practiced:
				p.practiced = true
				_play("jump", randf_range(0.9, 1.2))
				_refresh_howto()


## Returns true if the step counted.
func _try_step(p: Player, foot: String) -> bool:
	if phase != Phase.RACING or not p.in_race or p.finished:
		return false
	if foot != "L" and foot != "R":
		return false
	var now := Time.get_ticks_msec()
	if _at_hurdle(p):
		# LEFT and RIGHT close together = both pressed = jump (works whatever the phone sends).
		var other := "R" if foot == "L" else "L"
		if p.hurdle_tap_foot == other and now - p.hurdle_tap_ms <= HURDLE_PAIR_MS:
			p.hurdle_tap_foot = ""
			return _try_jump(p)
		# Otherwise wait a moment for the other foot; _process trips them if it never comes.
		p.hurdle_tap_foot = foot
		p.hurdle_tap_ms = now
		return false
	if foot == p.last_foot:
		return false
	var rate := KAYAK_STROKES_PER_SEC if race_mode == "kayak" else MAX_STEPS_PER_SEC
	var burst := KAYAK_BURST if race_mode == "kayak" else STEP_BURST
	p.step_tokens = minf(burst, p.step_tokens + float(now - p.last_step_ms) / 1000.0 * rate)
	if p.step_tokens < 1.0:
		return false
	p.step_tokens -= 1.0
	p.last_step_ms = now
	p.last_foot = foot
	p.steps += 1
	p.runner.step(foot)
	p.runner.target_x = _x_for(p.steps)
	_play_step()
	_standings_dirty = true
	if p.steps >= track_length:
		_finish(p)
	elif not p.is_bot:
		_send_state(p)
	return true


## Both buttons at a hurdle: leap over it.
func _try_jump(p: Player) -> bool:
	if phase != Phase.RACING or not p.in_race or p.finished or not _at_hurdle(p):
		return false
	var now := Time.get_ticks_msec()
	p.hurdle_tap_foot = ""
	p.steps += 1
	p.last_foot = ""        # either foot may go next
	p.last_step_ms = now
	p.runner.jump_over()
	p.runner.target_x = _x_for(p.steps)
	_play("jump", randf_range(0.9, 1.15))
	_standings_dirty = true
	if p.steps >= track_length:
		_finish(p)
	elif not p.is_bot:
		_send_state(p)
	return true


func _trip(p: Player, now: int) -> void:
	if p.last_trip_step != p.steps:
		p.last_trip_step = p.steps
		p.trips += 1
	if now - p.last_trip_ms < TRIP_FX_MS:
		return
	p.last_trip_ms = now
	p.runner.trip()
	var i := hurdles.find(p.steps)
	if i >= 0 and i < p.hurdle_nodes.size():
		p.hurdle_nodes[i].knock()
	_play("trip", randf_range(0.9, 1.1))
	_send_state(p)


func _at_hurdle(p: Player) -> bool:
	return race_mode == "hurdles" and p.steps in hurdles


## Where a runner stands after `steps` steps (hurdles take up some extra track).
func _x_for(steps: int) -> float:
	var k := 0
	for h in hurdles:
		if h < steps:
			k += 1
	return Layout.START_X + (float(steps) + HURDLE_GAP * k) * _unit()


func _hurdle_x(i: int) -> float:
	return Layout.START_X + (float(hurdles[i]) + 0.5 + HURDLE_GAP * (i + 0.5)) * _unit()


func _unit() -> float:
	return (Layout.FINISH_X - Layout.START_X) / (float(track_length) + HURDLE_GAP * hurdles.size())


## Hurdles mode: spread a hurdle about every 10 steps, one in every runner's lane.
func _make_hurdles() -> void:
	_clear_hurdles()
	if race_mode != "hurdles":
		return
	var n := maxi(2, roundi(track_length / 10.0))
	for i in n:
		hurdles.append(roundi(track_length * float(i + 1) / float(n + 1)))
	for p in players.values():
		if not p.in_race:
			continue
		for j in hurdles.size():
			var hn := Hurdle.new()
			hn.height = p.runner.height
			hn.position = Vector2(_hurdle_x(j), p.runner.target_y - 0.5)
			track.add_child(hn)
			p.hurdle_nodes.append(hn)


func _clear_hurdles() -> void:
	hurdles.clear()
	for p in players.values():
		for h in p.hurdle_nodes:
			h.queue_free()
		p.hurdle_nodes.clear()


## One PULL tap. At most MAX_TAPS_PER_SEC count (short bursts allowed).
func _tug_pull(p: Player) -> void:
	if phase != Phase.RACING or race_mode != "tug" or not p.in_race or p.team == "" or tug.winner != "":
		return
	var now := Time.get_ticks_msec()
	p.pull_tokens = minf(4.0, p.pull_tokens + float(now - p.last_pull_ms) / 1000.0 * TugGame.MAX_TAPS_PER_SEC)
	p.last_pull_ms = now
	if p.pull_tokens < 1.0:
		return
	p.pull_tokens -= 1.0
	p.tap_times.append(now)
	p.pulls += 1
	p.runner.step()
	tug.pulled()
	if randf() < 0.25:
		_play_step()


func _tug_end(w: String) -> void:
	if w != "draw":
		tug_score[w] += 1
	var need := int(ceil(rounds / 2.0))
	var final: bool = rounds <= 1 or round_i >= rounds or tug_score.red >= need or tug_score.blue >= need
	next_race_t = -1.0 if final else _next_delay
	Net.send_all({"k": "rope", "x": snappedf(tug.rope, 0.01), "t": 0})
	# winners jump for joy, losers tumble into the mud, Jesus runs over to hug the winners
	for p in players.values():
		if not p.in_race:
			continue
		if p.team == w:
			p.runner.hop(randf_range(380.0, 520.0))
		elif w != "draw":
			p.runner.trip()
	if w != "draw":
		var side := -1.0 if w == "red" else 1.0
		jesus.target_x = TugGame.CENTER_X + side * (TugGame.NEAR_GAP + 60.0)
		jesus.target_y = TugGame.GROUND_Y - 30.0   # comes forward to hug the winners
		get_tree().create_timer(0.6).timeout.connect(func() -> void:
			jesus.hug()
			_play("hug")
			fx.hearts(Vector2(jesus.target_x, TugGame.GROUND_Y - 220.0), 12))
	jesus.celebrating = final
	_set_phase(Phase.FINISHED)
	_play("fanfare" if final else "cheer")
	fx.confetti()
	audience.burst(1.0)
	if not final:
		results_timer.text = "Next round in %d…" % ceili(next_race_t)
	if _quit_after_race:
		print("TUG ROUND %d WINNER %s SCORE %s" % [round_i, w, JSON.stringify(tug_score)])
		if final:
			print("TUG FINAL ", JSON.stringify(tug_score))
			get_tree().create_timer(1.0).timeout.connect(get_tree().quit)


func _show_tug_results() -> void:
	for c in results_grid.get_children():
		c.queue_free()
	var need := int(ceil(rounds / 2.0))
	var final: bool = rounds <= 1 or round_i >= rounds or tug_score.red >= need or tug_score.blue >= need
	var w := tug.winner
	if final and rounds > 1:
		w = "red" if tug_score.red > tug_score.blue else ("blue" if tug_score.blue > tug_score.red else "draw")
	results_title.text = "IT'S A DRAW!" if w == "draw" else ("%s TEAM WINS!" % w.to_upper())
	results_title.label_settings.font_color = UI.GOLD if w == "draw" else TugGame.team_color(w)
	results_btn.text = "PLAY AGAIN" if final else "NEXT ROUND"
	results_timer.visible = not final
	results_grid.columns = 1
	if rounds > 1:
		var sc := UI.label("RED %d  –  %d BLUE" % [tug_score.red, tug_score.blue], 46, UI.INK, true)
		sc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		results_grid.add_child(sc)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 40)
	for team in ["red", "blue"]:
		var col := VBoxContainer.new()
		col.custom_minimum_size.x = 330
		col.add_child(UI.label("RED TEAM" if team == "red" else "BLUE TEAM", 32, TugGame.team_color(team)))
		var members := _team_members(team)
		members.sort_custom(func(a, b) -> bool: return a.pulls > b.pulls)
		for p in members:
			col.add_child(UI.label("%s   %d pulls" % [p.name, p.pulls], 26, UI.INK, false))
		row.add_child(col)
	results_grid.add_child(row)


func _finish(p: Player) -> void:
	finish_count += 1
	p.finished = true
	p.place = finish_count
	p.finish_time = race_time
	p.runner.set_place(p.place)
	_hug_queue.append(p)
	audience.burst(0.9 if p.place == 1 else 0.5)
	if p.place == 1:
		_play("cheer")
		fx.confetti(Vector2(Layout.FINISH_X, 400), 90)
	_send_state(p)
	_check_race_end()


func _check_race_end() -> void:
	if phase != Phase.RACING or end_timer > 0.0:
		return
	var still_running := 0
	var racers := 0
	for p in players.values():
		if p.in_race:
			racers += 1
			if p.connected and not p.finished:
				still_running += 1
	if still_running == 0 and (finish_count > 0 or racers == 0):
		end_timer = 2.2   # let the last hug play out


## Jesus glides to each finisher's lane and gives them a hug, one at a time.
func _process_hugs() -> void:
	if _hug_busy or _hug_queue.is_empty():
		return
	var p: Player = _hug_queue.pop_front()
	if not is_instance_valid(p.runner):
		return
	_hug_busy = true
	var r := p.runner
	jesus.target_y = r.target_y + 2.0
	r.target_x = Layout.JESUS_X - jesus.height * 0.42
	await get_tree().create_timer(0.38).timeout
	if is_instance_valid(r):
		jesus.hug()
		r.hug()
		_play("hug", randf_range(0.95, 1.08))
		fx.hearts(Vector2(Layout.JESUS_X - 40, r.target_y - jesus.height * 0.7), 9)
		background.glow = 1.0
	await get_tree().create_timer(0.55).timeout
	if is_instance_valid(r):
		r.target_x = Layout.REST_X - randf_range(0.0, 50.0)
	if _hug_queue.is_empty():
		jesus.go_home()
	_hug_busy = false


# ============================================== state sent to phones ===

func _state_for(p: Player) -> Dictionary:
	var ph: String = PHASE_NAMES[phase]
	if not p.in_race and (phase == Phase.HOWTO or phase == Phase.COUNTDOWN or phase == Phase.RACING or phase == Phase.FINISHED):
		ph = "lobby"   # joined late: waits for the next race
	return {
		"k": "st",
		"ph": ph,
		"name": p.name,
		"color": "#" + p.color.to_html(false),
		"steps": p.steps,
		"track": track_length,
		"place": p.place,
		"n": countdown_n,
		"players": players.size(),
		"next": "R" if p.last_foot == "L" else "L",
		"mode": race_mode,
		"hurdles": hurdles,
		"trips": p.trips,
		"ack": p.last_seq,
		"practiced": p.practiced,
		"idle": ceili(float(p.idle_deadline_ms - Time.get_ticks_msec()) / 1000.0) if p.idle_deadline_ms > 0 else 0,
		"round": round_i,
		"rounds": rounds,
		"total": snappedf(p.total_time, 0.1),
		"rtime": snappedf(p.race_score, 0.1),
		"dnf": p.race_dnf,
		"srank": _series_rank_of(p),
		"next_in": ceili(next_race_t) if (phase == Phase.FINISHED and next_race_t > 0.0) else 0,
		"final": _game_over(),
		"team": p.team,
		"teams": _team_counts(),
		"score": tug_score,
		"winner": tug.winner,
		"pulls": p.pulls,
	}


func _game_over() -> bool:
	if race_mode == "tug":
		var need := int(ceil(rounds / 2.0))
		return rounds <= 1 or round_i >= rounds or tug_score.red >= need or tug_score.blue >= need
	return rounds <= 1 or round_i >= rounds


func _series_rank_of(p: Player) -> int:
	if rounds <= 1 or not p.in_race:
		return 0
	return _series_ranked().find(p) + 1


func _send_state(p: Player) -> void:
	if not p.is_bot and p.connected:
		Net.send_to(p.pid, _state_for(p))


func _broadcast_state() -> void:
	for p in players.values():
		_send_state(p)
