class_name NetPresence
extends Node2D
## Multiplayer test in the settlement (docs/MULTIPLAYER_FOUNDATION.md §6):
## connects to the WORLDS simulation server, sends the own position (5 Hz,
## only on change, at least every 2 s), shows the other players of the same
## server settlement as figures with name tags and carries the chat.
## The settlement itself (buildings, economy) still comes from the local
## world – the shared settlement view arrives with the asynchronous world
## client (Phase 8).

const SEND_EVERY := 0.2
const KEEPALIVE := 2.0
const SETTING_ON := "mp_enabled"
const SETTING_URL := "mp_url"
const DEFAULT_URL := "ws://127.0.0.1:8787"

var scene: Node                     # SettlementScene
var session: NetSession
var server_settlement := ""
var _profiles: Dictionary = {}      # player id -> {name, appearance}
var _figures: Dictionary = {}       # player id -> {node, rig, label, target, last}
var _send_t := 0.0
var _keep_t := 0.0
var _last_sent: Dictionary = {}
var _last_pos := Vector2.ZERO


static func enabled() -> bool:
	return bool(LocalProfile.get_setting(SETTING_ON, false))


static func server_url() -> String:
	return str(LocalProfile.get_setting(SETTING_URL, DEFAULT_URL))


func _ready() -> void:
	y_sort_enabled = true
	session = NetSession.new()
	add_child(session)
	session.welcomed.connect(_on_welcome)
	session.profiles_received.connect(_on_profiles)
	session.presence_updated.connect(_on_presence)
	session.player_left.connect(_remove)
	session.chat_received.connect(_on_chat)
	session.notice.connect(func(t: String) -> void: EventBus.toast_requested.emit(t))
	session.disconnected.connect(func() -> void:
		EventBus.multiplayer_status.emit("Mehrspieler: Verbindung getrennt", false)
		for id in _figures.keys():
			_remove(id))
	EventBus.chat_send_requested.connect(_send_chat)
	var err := session.open(server_url(), LocalProfile.player_id, LocalProfile.display_name, LocalProfile.character)
	EventBus.multiplayer_status.emit("Mehrspieler: verbinde mit %s …" % server_url() if err == OK else "Mehrspieler: Adresse ungültig (%s)" % error_string(err), false)


func _exit_tree() -> void:
	if EventBus.chat_send_requested.is_connected(_send_chat):
		EventBus.chat_send_requested.disconnect(_send_chat)
	if session:
		session.close()


func _on_welcome(info: Dictionary) -> void:
	server_settlement = str(info.get("settlement_id", ""))
	if server_settlement == "":
		EventBus.multiplayer_status.emit("Mehrspieler: verbunden, aber keiner Siedlung zugeordnet", true)
		return
	EventBus.multiplayer_status.emit("Mehrspieler: verbunden (%s)" % server_settlement, true)
	for c in info.get("chat", []):
		EventBus.chat_line.emit(str(c.get("name", "?")), str(c.get("text", "")), str(c.get("from", "")) == LocalProfile.player_id)


func _on_profiles(players: Array) -> void:
	for pl in players:
		if pl is Dictionary and str(pl.get("id", "")) != LocalProfile.player_id:
			_profiles[str(pl["id"])] = {"name": str(pl.get("name", "Spieler:in")), "appearance": pl.get("appearance", {})}
			if _figures.has(str(pl["id"])):
				_figures[str(pl["id"])]["rig"].set_appearance(pl.get("appearance", {}))
				_figures[str(pl["id"])]["label"].text = str(pl.get("name", ""))


func _on_presence(players: Array) -> void:
	for pl in players:
		if not pl is Dictionary:
			continue
		var id := str(pl.get("id", ""))
		if id == "" or id == LocalProfile.player_id:
			continue
		var pos_a: Array = pl.get("pos", [0, 0])
		var target := Vector2(float(pos_a[0]), float(pos_a[1]))
		if not _figures.has(id):
			_spawn(id, target)
		var f: Dictionary = _figures[id]
		f["target"] = target
		f["facing"] = clampi(int(pl.get("f", 6)), 0, 7)
		f["anim"] = str(pl.get("a", "idle"))
		f["seen"] = Time.get_ticks_msec()


func _spawn(id: String, at: Vector2) -> void:
	var prof: Dictionary = _profiles.get(id, {"name": "Spieler:in", "appearance": {}})
	var node := Node2D.new()
	node.name = "Remote_" + id
	node.position = at
	add_child(node)
	var rig := CharacterRig.new()
	if prof["appearance"] is Dictionary and not (prof["appearance"] as Dictionary).is_empty():
		rig.appearance = CharacterCatalog.normalize(prof["appearance"])
	node.add_child(rig)
	var label := Label.new()
	label.text = str(prof["name"])
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_color", Color(0.85, 0.95, 1.0))
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	label.add_theme_constant_override("outline_size", 6)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.size = Vector2(200, 26)
	label.position = Vector2(-100, -158)
	node.add_child(label)
	_figures[id] = {"node": node, "rig": rig, "label": label, "target": at, "facing": 6, "anim": "idle", "seen": Time.get_ticks_msec(), "bubble": null, "bubble_t": 0.0}


func _remove(id: String) -> void:
	if _figures.has(id):
		(_figures[id]["node"] as Node).queue_free()
		_figures.erase(id)


func _on_chat(msg: Dictionary) -> void:
	var from := str(msg.get("from", ""))
	EventBus.chat_line.emit(str(msg.get("name", "?")), str(msg.get("text", "")), from == LocalProfile.player_id)
	if _figures.has(from):
		var f: Dictionary = _figures[from]
		if f["bubble"] == null:
			var b := Label.new()
			b.add_theme_font_size_override("font_size", 13)
			b.add_theme_stylebox_override("normal", UiTheme.panel_style(UiTheme.BG_SOLID))
			b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			b.size = Vector2(220, 0)
			b.position = Vector2(-110, -225)
			(f["node"] as Node2D).add_child(b)
			f["bubble"] = b
		(f["bubble"] as Label).text = str(msg.get("text", ""))
		(f["bubble"] as Label).visible = true
		f["bubble_t"] = 6.0


func _send_chat(text: String) -> void:
	if session and session.is_open() and server_settlement != "":
		session.chat(text)
	else:
		EventBus.toast_requested.emit("Nicht mit dem Mehrspieler-Server verbunden.")


func _process(delta: float) -> void:
	# remote figures glide towards the last reported position
	var now_ms := Time.get_ticks_msec()
	for id in _figures.keys():
		var f: Dictionary = _figures[id]
		if now_ms - int(f["seen"]) > 15000:
			_remove(id)          # silent for 15 s – gone
			continue
		var node: Node2D = f["node"]
		var to: Vector2 = f["target"]
		var d := to.distance_to(node.position)
		node.position = node.position.lerp(to, clampf(delta * 8.0, 0.0, 1.0)) if d < 400.0 else to
		var rig: CharacterRig = f["rig"]
		var moving := d > 2.0 or str(f["anim"]) == "walk"
		rig.set_motion(1.0 if moving else 0.0, int(f["facing"]))
		if f["bubble"] != null:
			f["bubble_t"] = float(f["bubble_t"]) - delta
			if float(f["bubble_t"]) <= 0.0:
				(f["bubble"] as Label).visible = false
	# own presence
	if server_settlement == "" or scene == null or scene.player == null:
		return
	_send_t += delta
	_keep_t += delta
	if _send_t < SEND_EVERY:
		return
	var pos: Vector2 = scene.player.global_position
	var moving_self := pos.distance_to(_last_pos) > 0.5
	_last_pos = pos
	var state := {"pos": [snappedf(pos.x, 0.5), snappedf(pos.y, 0.5)], "f": int(scene.player.facing), "a": "walk" if moving_self else "idle"}
	if state != _last_sent or _keep_t >= KEEPALIVE:
		session.send_presence(server_settlement, pos, int(scene.player.facing), state["a"])
		_last_sent = state
		_keep_t = 0.0
	_send_t = 0.0


func remote_count() -> int:
	return _figures.size()
