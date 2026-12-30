extends Node
# Autoload "P2P": direct connections between players (WebRTC). One player hosts, the others
# join with a room code. The signaling server only introduces them, no game data goes through it.

signal ready_to_start(code: String)   # multiplayer peer is set: build the world now
signal failed(message: String)

const SIGNAL_URL := "wss://unrealball-signal.onrender.com"   # change to your signaling service
const ICE := {"iceServers": [{"urls": ["stun:stun.l.google.com:19302", "stun:stun.cloudflare.com:3478"]}]}
const SERVER_TIMEOUT := 70.0    # a free Render service can take a while to wake up
const LINK_TIMEOUT := 25.0

var active := false       # this game session is peer to peer
var hosting := false
var code := ""
var _ws: WebSocketPeer
var _rtc: WebRTCMultiplayerPeer
var _links := {}          # peer id -> WebRTCPeerConnection
var _hello_sent := false
var _timer := 0.0         # > 0: something has to happen before it runs out
var _ping := 0.0
var _layer: CanvasLayer       # shows the room code while hosting
var _label: Label


func _ready() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 30
	_layer.visible = false
	add_child(_layer)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 26)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 8)
	_layer.add_child(_label)
	_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE)
	_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_label.offset_bottom = -12


func host() -> void:
	_open(true, "")


func join(room_code: String) -> void:
	_open(false, room_code.strip_edges().to_upper())


func _open(as_host: bool, room_code: String) -> void:
	close()
	active = true
	hosting = as_host
	code = room_code
	_ws = WebSocketPeer.new()
	_timer = SERVER_TIMEOUT
	var url := OS.get_environment("SIGNAL_URL")
	if _ws.connect_to_url(url if url != "" else SIGNAL_URL) != OK:
		_fail("Could not reach the matchmaking server.")


func close() -> void:
	active = false
	hosting = false
	if _layer != null:
		_layer.visible = false
	_hello_sent = false
	_timer = 0.0
	if _ws != null:
		_ws.close()
		_ws = null
	_links.clear()
	_rtc = null


func _fail(message: String) -> void:
	close()
	failed.emit(message)


func _process(delta: float) -> void:
	if not active:
		return
	if _timer > 0.0:
		var linked := not hosting and _rtc != null and _rtc.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED
		if linked:
			_timer = 0.0
		else:
			_timer -= delta
			if _timer <= 0.0:
				_fail("Could not connect. The matchmaking server is unreachable, or a network blocks direct connections.")
				return
	if _ws == null:
		return
	_ws.poll()
	var state := _ws.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		if not _hello_sent:
			_hello_sent = true
			_send({"t": "host"} if hosting else {"t": "join", "code": code})
		_ping -= delta
		if _ping <= 0.0:
			_ping = 30.0
			_send({"t": "ping"})   # keeps a free server awake while the room is open
		while _ws != null and _ws.get_available_packet_count() > 0:
			var msg = JSON.parse_string(_ws.get_packet().get_string_from_utf8())
			if msg is Dictionary:
				_handle(msg)
	elif state == WebSocketPeer.STATE_CLOSED:
		_ws = null
		# players already connected keep playing; only new ones can no longer join
		var playing := _rtc != null and (hosting or _rtc.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED)
		if not playing:
			_fail("Lost the matchmaking server.")


func _handle(msg: Dictionary) -> void:
	match str(msg.get("t", "")):
		"room":
			code = str(msg["code"])
			_rtc = WebRTCMultiplayerPeer.new()
			_rtc.create_server()
			multiplayer.multiplayer_peer = _rtc
			_timer = 0.0
			_label.text = "ROOM CODE: %s  (copied)" % code
			_layer.visible = true
			ready_to_start.emit(code)
		"joined":
			_rtc = WebRTCMultiplayerPeer.new()
			_rtc.create_client(int(msg["id"]))
			_add_link(1)
			multiplayer.multiplayer_peer = _rtc
			_timer = LINK_TIMEOUT
			ready_to_start.emit(code)
		"peer":
			var link := _add_link(int(msg["id"]))
			if link != null:
				link.create_offer()
		"sig":
			_on_signal(int(msg["from"]), msg["data"])
		"error":
			_fail(str(msg.get("text", "Matchmaking error.")))


func _add_link(id: int) -> WebRTCPeerConnection:
	var link := WebRTCPeerConnection.new()
	if link.initialize(ICE) != OK:
		_fail("WebRTC is missing: keep the webrtc DLL next to the game.")
		return null
	link.session_description_created.connect(func(type: String, sdp: String):
		link.set_local_description(type, sdp)
		_send({"t": "sig", "to": id, "data": {"type": type, "sdp": sdp}}))
	link.ice_candidate_created.connect(func(media: String, index: int, candidate: String):
		_send({"t": "sig", "to": id, "data": {"media": media, "index": index, "candidate": candidate}}))
	_links[id] = link
	_rtc.add_peer(link, id)
	return link


func _on_signal(from: int, data) -> void:
	if not _links.has(from) or not data is Dictionary:
		return
	var link: WebRTCPeerConnection = _links[from]
	if data.has("sdp"):
		link.set_remote_description(str(data["type"]), str(data["sdp"]))
	elif data.has("candidate"):
		link.add_ice_candidate(str(data["media"]), int(data["index"]), str(data["candidate"]))


func _send(msg: Dictionary) -> void:
	if _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send_text(JSON.stringify(msg))