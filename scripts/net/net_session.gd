class_name NetSession
extends Node
## Client side of the multiplayer connection (docs/MULTIPLAYER_FOUNDATION.md).
## Asynchronous: commands return their id, the result arrives as a signal –
## a remote world cannot answer synchronously (the local LocalWorldClient
## keeps its synchronous submit for single player).

signal welcomed(info: Dictionary)
signal presence_updated(players: Array)
signal profiles_received(players: Array)
signal player_left(player_id: String)
signal chat_received(msg: Dictionary)
signal command_result(command_id: String, result: Dictionary)
signal state_changed(settlement_id: String, hash: String)
signal snapshot_received(settlement_id: String, record: Dictionary)
signal notice(text: String)
signal disconnected

var url := ""
var player_id := ""
var display_name := ""
var appearance: Dictionary = {}
var token := ""
var ws := WebSocketPeer.new()
var welcomed_info: Dictionary = {}
var _hello_sent := false
var _was_open := false
var _sent_at: Dictionary = {}         # command id -> msec (latency)
var latencies: Array = []


func open(p_url: String, p_player_id: String, p_name: String, p_appearance: Dictionary = {}, p_token: String = "") -> int:
	url = p_url
	player_id = p_player_id
	display_name = p_name
	appearance = p_appearance
	token = p_token
	ws = WebSocketPeer.new()
	ws.inbound_buffer_size = 1 << 22
	_hello_sent = false
	return ws.connect_to_url(url)


func is_open() -> bool:
	return ws.get_ready_state() == WebSocketPeer.STATE_OPEN and not welcomed_info.is_empty()


func _process(_delta: float) -> void:
	poll()


func poll() -> void:
	ws.poll()
	var st := ws.get_ready_state()
	if st == WebSocketPeer.STATE_OPEN:
		_was_open = true
		if not _hello_sent:
			_hello_sent = true
			_send({"t": "hello", "protocol": NetProtocol.VERSION, "player_id": player_id, "token": token, "name": display_name, "appearance": appearance})
		while ws.get_available_packet_count() > 0:
			var m = JSON.parse_string(ws.get_packet().get_string_from_utf8())
			if m is Dictionary:
				_on_message(m)
	elif st == WebSocketPeer.STATE_CLOSED and _was_open:
		_was_open = false
		welcomed_info = {}
		disconnected.emit()


func _on_message(m: Dictionary) -> void:
	match str(m.get("t", "")):
		"welcome":
			welcomed_info = m
			welcomed.emit(m)
			profiles_received.emit(m.get("profiles", []))
		"profiles":
			profiles_received.emit(m.get("players", []))
		"left":
			player_left.emit(str(m.get("id", "")))
		"presence":
			presence_updated.emit(m.get("players", []))
		"chat":
			chat_received.emit(m)
		"result":
			var id := str(m.get("command_id", ""))
			if _sent_at.has(id):
				latencies.append(Time.get_ticks_msec() - int(_sent_at[id]))
				_sent_at.erase(id)
			command_result.emit(id, m)
		"state":
			state_changed.emit(str(m.get("settlement_id", "")), str(m.get("hash", "")))
		"snapshot":
			snapshot_received.emit(str(m.get("settlement_id", "")), m.get("record", {}))
		"notice", "error":
			notice.emit(str(m.get("text", m.get("reason", ""))))


func _send(m: Dictionary) -> void:
	if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		ws.send_text(NetProtocol.encode(m))


## Sends a world-authority command; returns its id (result: command_result).
func submit(kind: String, settlement_id: String, payload: Dictionary = {}) -> String:
	var id := Ids.generate("cmd", 16)
	_sent_at[id] = Time.get_ticks_msec()
	_send({"t": "cmd", "command": {"command_id": id, "kind": kind, "settlement_id": settlement_id, "payload": payload}})
	return id


func send_presence(settlement_id: String, pos: Vector2, facing: int, anim: String, vehicle := "") -> void:
	_send({"t": "presence", "settlement_id": settlement_id, "pos": [snappedf(pos.x, 0.1), snappedf(pos.y, 0.1)], "facing": facing, "anim": anim, "vehicle": vehicle})


func chat(text: String) -> void:
	_send({"t": "chat", "text": text})


func fetch(settlement_id: String) -> void:
	_send({"t": "fetch", "settlement_id": settlement_id})


func moderate(action: String, target: String, minutes := 10) -> void:
	_send({"t": "mod", "action": action, "target": target, "minutes": minutes})


func close() -> void:
	ws.close()
