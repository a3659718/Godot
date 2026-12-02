extends Node
## Online multiplayer transport (autoload "Net").
##
## Topology: one dedicated, authoritative server (a headless Godot instance of this same project,
## started with `-- --server`) and any number of clients (web, Android, desktop) connected over
## WebSockets (ws:// locally, wss:// behind TLS on a host such as Render or Fly.io).
##
## All RPCs live on this autoload so their node path (/root/Net) is identical on every peer; they
## forward to the active Game scene, which registers itself in `game`.
## Soldiers are addressed by a small "slot" number (fits exactly in the float snapshots), never by
## the 32-bit peer id.

signal connected
signal connection_failed
signal server_disconnected
signal status_changed(text: String)

var peer: WebSocketMultiplayerPeer
var game: Node
var is_online: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)


func host(port: int) -> Error:
	leave()
	peer = WebSocketMultiplayerPeer.new()
	var err := peer.create_server(port)
	if err != OK:
		push_error("Could not listen on port %d (%s)" % [port, error_string(err)])
		return err
	multiplayer.multiplayer_peer = peer
	is_online = true
	print("[server] listening on port %d" % port)
	return OK


func join(url: String) -> Error:
	leave()
	url = url.strip_edges()
	if not (url.begins_with("ws://") or url.begins_with("wss://")):
		url = ("wss://" if OS.has_feature("web") else "ws://") + url
	peer = WebSocketMultiplayerPeer.new()
	var err := peer.create_client(url)
	if err != OK:
		status_changed.emit(tr("Invalid address: %s") % error_string(err))
		return err
	multiplayer.multiplayer_peer = peer
	is_online = true
	status_changed.emit(tr("Connecting to %s ...") % url)
	return OK


func leave() -> void:
	if peer:
		peer.close()
	peer = null
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	is_online = false


func is_server() -> bool:
	return is_online and multiplayer.is_server()


func is_client() -> bool:
	return is_online and not multiplayer.is_server()


func _on_connected() -> void:
	status_changed.emit(tr("Connected!"))
	connected.emit()


func _on_failed() -> void:
	is_online = false
	status_changed.emit(tr("Connection failed. Check the server address and that the server is running."))
	connection_failed.emit()


func _on_server_disconnected() -> void:
	is_online = false
	status_changed.emit(tr("Disconnected from server."))
	server_disconnected.emit()


func _on_peer_connected(id: int) -> void:
	if multiplayer.is_server():
		print("[server] peer connected: %d" % id)


func _on_peer_disconnected(id: int) -> void:
	if multiplayer.is_server():
		print("[server] peer disconnected: %d" % id)
		if game and game.has_method("server_on_leave"):
			game.server_on_leave(id)


# ================================================================ client -> server

@rpc("any_peer", "call_remote", "reliable")
func c_join(player_name: String, character: String) -> void:
	if multiplayer.is_server() and game:
		game.server_on_join(multiplayer.get_remote_sender_id(), player_name, character)


## move/aim are world-space XZ; counters = press counters for grenade, dash, reload, swap.
@rpc("any_peer", "call_remote", "unreliable_ordered")
func c_input(seq: int, move: Vector2, aim: Vector2, fire: bool, counters: PackedInt32Array) -> void:
	if multiplayer.is_server() and game:
		game.server_on_input(multiplayer.get_remote_sender_id(), seq, move, aim, fire, counters)


# ================================================================ server -> clients

@rpc("authority", "call_remote", "reliable")
func s_welcome(your_slot: int, map_id: String, kills_to_win: int) -> void:
	if game:
		game.client_on_welcome(your_slot, map_id, kills_to_win)


@rpc("authority", "call_remote", "reliable")
func s_spawn(slot: int, player_name: String, character: String, pos: Vector3) -> void:
	if game:
		game.client_on_spawn(slot, player_name, character, pos)


@rpc("authority", "call_remote", "reliable")
func s_despawn(slot: int) -> void:
	if game:
		game.client_on_despawn(slot)


@rpc("authority", "call_remote", "unreliable_ordered")
func s_snapshot(data: PackedFloat32Array) -> void:
	if game:
		game.client_on_snapshot(data)


@rpc("authority", "call_remote", "unreliable")
func s_shot(slot: int, origin: Vector3, dir: Vector3, weapon: int, rng_seed: int) -> void:
	if game:
		game.client_on_shot(slot, origin, dir, weapon, rng_seed)


@rpc("authority", "call_remote", "unreliable")
func s_hit(victim: int, attacker: int) -> void:
	if game:
		game.client_on_hit(victim, attacker)


@rpc("authority", "call_remote", "reliable")
func s_kill(killer: int, victim: int) -> void:
	if game:
		game.client_on_kill(killer, victim)


@rpc("authority", "call_remote", "reliable")
func s_respawn(slot: int, pos: Vector3) -> void:
	if game:
		game.client_on_respawn(slot, pos)


@rpc("authority", "call_remote", "reliable")
func s_pickup(index: int, active: bool) -> void:
	if game:
		game.client_on_pickup(index, active)


@rpc("authority", "call_remote", "reliable")
func s_barrel(index: int, broken: bool) -> void:
	if game:
		game.client_on_barrel(index, broken)


@rpc("authority", "call_remote", "reliable")
func s_grenade(origin: Vector3, velocity: Vector3) -> void:
	if game:
		game.client_on_grenade(origin, velocity)


@rpc("authority", "call_remote", "reliable")
func s_explode(pos: Vector3, radius: float) -> void:
	if game:
		game.client_on_explode(pos, radius)


@rpc("authority", "call_remote", "reliable")
func s_match(over: bool, winner: int) -> void:
	if game:
		game.client_on_match(over, winner)
