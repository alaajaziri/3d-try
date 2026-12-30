extends Node
# Autoload "Network": creates / closes multiplayer connections.
# In Godot 4 the multiplayer signals live on `multiplayer`, not on get_tree().

const DEFAULT_PORT := 28960
const MAX_CLIENTS := 8
const DEFAULT_SERVER_URL := "wss://threed-try.onrender.com/"   # pre-filled in the menu
# Godot's default is 3 s. Building the world right after Join blocks the game for longer
# than that, so the handshake expired before it could even be processed.
const WEBSOCKET_HANDSHAKE_TIMEOUT := 30.0

# Kept so the old Network_setup.gd does not break if you open it.
var ip_address := ""

# ---- player name (shown above your player and in the lobby) ----
const NAME_MAX_LENGTH := 16
const NAME_SETTINGS_PATH := "user://settings.cfg"
var player_name := "Player"


func _ready() -> void:
	var config := ConfigFile.new()
	if config.load(NAME_SETTINGS_PATH) == OK:
		var saved := sanitize_name(str(config.get_value("player", "name", "")))
		if saved != "":
			player_name = saved


# Removes control characters and cuts the name to NAME_MAX_LENGTH. May return "".
func sanitize_name(raw: String) -> String:
	var cleaned := ""
	for i in raw.length():
		var code := raw.unicode_at(i)
		if code >= 32 and code != 127:
			cleaned += raw[i]
	cleaned = cleaned.strip_edges()
	if cleaned.length() > NAME_MAX_LENGTH:
		cleaned = cleaned.substr(0, NAME_MAX_LENGTH).strip_edges()
	return cleaned


# Call after player_name was edited: cleans it up and remembers it for next time.
func commit_player_name() -> void:
	var cleaned := sanitize_name(player_name)
	player_name = cleaned if cleaned != "" else "Player"
	var config := ConfigFile.new()
	config.load(NAME_SETTINGS_PATH)   # missing file on first run is fine
	config.set_value("player", "name", player_name)
	config.save(NAME_SETTINGS_PATH)


func create_server(port: int = DEFAULT_PORT) -> int:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_CLIENTS)
	if err == OK:
		multiplayer.multiplayer_peer = peer
	return err


func create_websocket_server(port: int, bind_address: String = "*") -> int:
	var peer := WebSocketMultiplayerPeer.new()
	var err := peer.create_server(port, bind_address)
	if err == OK:
		multiplayer.multiplayer_peer = peer
	return err


func join_server(ip: String = "", port: int = DEFAULT_PORT) -> int:
	if ip == "":
		ip = ip_address
	var peer: MultiplayerPeer
	var err: int
	if is_websocket_address(ip):
		var websocket_peer := WebSocketMultiplayerPeer.new()
		websocket_peer.handshake_timeout = WEBSOCKET_HANDSHAKE_TIMEOUT
		err = websocket_peer.create_client(ip)
		peer = websocket_peer
	else:
		var enet_peer := ENetMultiplayerPeer.new()
		err = enet_peer.create_client(ip, port)
		peer = enet_peer
	if err == OK:
		multiplayer.multiplayer_peer = peer
	return err


func is_websocket_address(address: String) -> bool:
	return address.begins_with("ws://") or address.begins_with("wss://")


func leave() -> void:
	P2P.close()
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer or multiplayer.multiplayer_peer is WebSocketMultiplayerPeer or multiplayer.multiplayer_peer is WebRTCMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null


# Local IPv4 addresses of this PC (what other players on the same Wi-Fi / VPN type in).
func get_local_ips() -> PackedStringArray:
	var result := PackedStringArray()
	for address in IP.get_local_addresses():
		if address.count(".") == 3 and not address.begins_with("127.") and not address.begins_with("169.254."):
			result.append(address)
	return result


# Optional: asks the router to open the port (UPnP). Returns the public IP, or "" if it failed.
# Never crashes the game, unlike the old assert() version.
func open_port_upnp(port: int = DEFAULT_PORT) -> String:
	var upnp := UPNP.new()
	if upnp.discover() != UPNP.UPNP_RESULT_SUCCESS:
		return ""
	var gateway := upnp.get_gateway()
	if gateway == null or not gateway.is_valid_gateway():
		return ""
	if upnp.add_port_mapping(port, port, "3D Soccer", "UDP") != UPNP.UPNP_RESULT_SUCCESS:
		return ""
	return upnp.query_external_address()
