extends Node
## Autoload "Net": the big screen's connection to the relay server.
##
## The relay gives us a 4-letter room code. Phones join that room and every
## message between a phone and the big screen goes through the relay instantly
## over a WebSocket. If the connection drops we reconnect and reclaim the same
## room, so phones keep playing.

signal status_changed(state: String, detail: String)  # "connecting" | "online" | "offline"
signal room_ready(room: String, join_url: String)
signal qr_ready(texture: Texture2D)
signal player_joined(pid: String, player_name: String, rejoin: bool)
signal player_dropped(pid: String)   # lost connection (may come back)
signal player_quit(pid: String)      # pressed "Leave", or gone for good
signal player_message(pid: String, data: Dictionary)

var relay_url := ""
var room := ""
var join_url := ""
var state := "offline"
var ever_online := false
var use_relay_qr := true          # false when the big screen makes its own QR (GitHub Pages)          # false until the first room arrives (server may still be waking)

var _secret := ""
var _ws: WebSocketPeer = null
var _was_open := false
var _retry_in := -1.0
var _retry_delay := 1.0
var _http: HTTPRequest


func _ready() -> void:
	_http = HTTPRequest.new()
	_http.timeout = 10.0
	add_child(_http)
	_http.request_completed.connect(_on_qr_downloaded)


func connect_to_relay(url: String) -> void:
	url = url.strip_edges()
	if url != relay_url:
		room = ""      # different relay: start a fresh room
		_secret = ""
	relay_url = url
	_retry_in = -1.0
	_open()


func is_online() -> bool:
	return state == "online"


func send_to(pid: String, data: Dictionary) -> void:
	_send({"type": "to", "pid": pid, "data": data})


func send_all(data: Dictionary) -> void:
	_send({"type": "all", "data": data})


func kick(pid: String, message := "") -> void:
	_send({"type": "kick", "pid": pid, "message": message})


## http(s):// address of the relay, for downloading the QR code.
func http_base() -> String:
	var u := relay_url.replace("wss://", "https://").replace("ws://", "http://")
	var scheme_end := u.find("://") + 3
	var slash := u.find("/", scheme_end)
	return u if slash == -1 else u.substr(0, slash)


# -------------------------------------------------------------------------

func _open() -> void:
	if _ws:
		_ws.close()
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 256 * 1024
	_ws.outbound_buffer_size = 256 * 1024
	# A free Render server can take ~1 minute to wake up; the WebSocket just waits for it,
	# and _wake_server() pokes it over plain HTTP at the same time.
	_was_open = false
	_wake_server()
	var err := _ws.connect_to_url(relay_url)
	if err != OK:
		_ws = null
		_set_state("offline", "Can't reach %s" % relay_url)
		_schedule_retry()
		return
	_set_state("connecting", relay_url)


## Plain web request to /health: wakes a sleeping hosted relay while the WebSocket waits.
func _wake_server() -> void:
	if relay_url.find("localhost") != -1 or relay_url.find("127.0.0.1") != -1:
		return
	var req := HTTPRequest.new()
	req.timeout = 90.0
	add_child(req)
	req.request_completed.connect(func(_a, _b, _c, _d) -> void: req.queue_free())
	if req.request(http_base() + "/health") != OK:
		req.queue_free()


func _schedule_retry() -> void:
	_retry_in = _retry_delay
	_retry_delay = minf(_retry_delay * 1.6, 8.0)


func _process(delta: float) -> void:
	if _retry_in > 0.0:
		_retry_in -= delta
		if _retry_in <= 0.0:
			_open()
		return
	if _ws == null:
		return
	_ws.poll()
	match _ws.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if not _was_open:
				_was_open = true
				_retry_delay = 1.0
				_send({"type": "host_hello", "room": room, "secret": _secret})
			while _ws.get_available_packet_count() > 0:
				_handle(_ws.get_packet().get_string_from_utf8())
		WebSocketPeer.STATE_CLOSED:
			var code := _ws.get_close_code()
			_ws = null
			if code == 4000:
				_set_state("offline", "This room was opened on another screen.")
				return  # someone else took over the room; don't fight over it
			_set_state("offline", ("Lost connection to %s" if ever_online else "Still waking up %s") % relay_url)
			_schedule_retry()


func _send(msg: Dictionary) -> void:
	if _ws and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send_text(JSON.stringify(msg))


func _set_state(s: String, detail := "") -> void:
	state = s
	status_changed.emit(s, detail)


func _handle(text: String) -> void:
	var msg = JSON.parse_string(text)
	if typeof(msg) != TYPE_DICTIONARY:
		return
	match str(msg.get("type", "")):
		"room":
			room = str(msg.room)
			_secret = str(msg.secret)
			ever_online = true
			join_url = str(msg.join_url)
			_set_state("online", room)
			room_ready.emit(room, join_url)
			if use_relay_qr:
				_http.cancel_request()
				_http.request(http_base() + str(msg.qr_path))
			# After a reconnect the relay tells us who is in the room right now.
			for p in msg.get("players", []):
				player_joined.emit(str(p.pid), str(p.name), true)
				if not p.connected:
					player_dropped.emit(str(p.pid))
		"join":
			player_joined.emit(str(msg.pid), str(msg.name), bool(msg.get("rejoin", false)))
		"leave":
			player_dropped.emit(str(msg.pid))
		"quit":
			player_quit.emit(str(msg.pid))
		"msg":
			var data = msg.get("data")
			if typeof(data) == TYPE_DICTIONARY:
				player_message.emit(str(msg.pid), data)
		"error":
			push_warning("Relay error: %s" % msg.get("message", ""))


func _on_qr_downloaded(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		push_warning("Could not download QR code (result %d, HTTP %d)" % [result, code])
		return
	var img := Image.new()
	if img.load_png_from_buffer(body) == OK:
		qr_ready.emit(ImageTexture.create_from_image(img))
