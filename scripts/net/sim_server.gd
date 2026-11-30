class_name SimServer
extends Node
## Dedicated simulation server of WORLDS (docs/MULTIPLAYER_FOUNDATION.md).
## Runs headless: godot --headless --path . res://server/sim_server.tscn -- --port 8787
## It hosts the SAME WorldAuthority the game uses locally – every change of
## the shared world is a validated command; clients only send intentions.
## Adds what a shared world needs on top: authentication, roles, rate
## limits, presence with movement plausibility, chat with moderation,
## persistence of the world on the server.
## Not deployed anywhere: where and how it is hosted is an owner decision.

signal player_joined(player_id: String)
signal player_left(player_id: String)

var cfg: Dictionary = {}
var authority: WorldAuthority
var records: Array = []
var storage_path := "user://server_world.json"
var port := 8787
var _tcp := TCPServer.new()
var _peers: Dictionary = {}          # conn id -> {ws, player_id, ip, ...}
var _next := 1
var _tick := 0.0
var _presence_tick := 0.0
var _save_tick := 0.0
var _stats_tick := 0.0
var _clock_offset := 0
var port_override := 0               # tests: listen on this port instead
var stats := {"messages": 0, "commands": 0, "rejected": 0, "chat": 0, "tick_ms_max": 0.0, "tick_ms_sum": 0.0, "ticks": 0, "kicked": 0, "bytes_out": 0}
var _chat_log: Array = []
var _muted: Dictionary = {}           # player id -> unix until


func _ready() -> void:
	cfg = JSON.parse_string(FileAccess.get_file_as_string("res://data/net/server.json"))
	port = int(cfg.get("port", 8787))
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--port" and i + 1 < args.size():
			port = int(args[i + 1])
		elif args[i] == "--storage" and i + 1 < args.size():
			storage_path = args[i + 1]
	_load()
	authority = WorldAuthority.create(func(): return records, func(): return now(), SettlementSim.load_config())
	for r in records:
		authority.ensure_population(r)
	if "--seed-test" in args:
		var n := 50
		var k := args.find("--seed-test")
		if k + 1 < args.size() and args[k + 1].is_valid_int():
			n = int(args[k + 1])
		seed_test_settlement(n)
	elif str(cfg["auth"]["mode"]) == "dev":
		seed_test_settlement(0)          # somewhere for test clients to meet
	if port_override > 0:
		port = port_override
	var err := _tcp.listen(port, "*")
	print("WORLDS simulation server on port %d (%s), %d settlement(s), auth %s" % [port, error_string(err), records.size(), cfg["auth"]["mode"]])


func now() -> int:
	return int(Time.get_unix_time_from_system()) + _clock_offset


## A shared test settlement with N bot residents (load tests, docs §7).
func seed_test_settlement(n: int) -> String:
	var sid := "stl_server_test"
	for r in records:
		if r["settlement_id"] == sid:
			return sid
	var residents: Array = ["plr_founder"]
	for i in n:
		residents.append("plr_bot_%03d" % i)
	var rec := {"settlement_id": sid, "name": "Testort", "template_path": "res://data/settlement_templates/founding_basic.json", "founder_player_id": "plr_founder",
		"resident_player_ids": residents, "admin_player_ids": ["plr_founder"], "founded_at_unix": now() - 86400, "time_zone": {"name": "UTC", "offset_min": 0}}
	records.append(rec)
	authority.ensure_population(rec)
	return sid


func _process(delta: float) -> void:
	while _tcp.is_connection_available():
		_accept(_tcp.take_connection())
	var us := Time.get_ticks_usec()
	for id in _peers.keys():
		_poll(id)
	_tick += delta
	if _tick >= 1.0 / float(cfg.get("tick_hz", 10)):
		_tick = 0.0
		authority.tick(false)
	_presence_tick += delta
	if _presence_tick >= 1.0 / float(cfg.get("presence_hz", 5)):
		_presence_tick = 0.0
		_broadcast_presence()
	_stats_tick += delta
	if _stats_tick >= 10.0:
		_stats_tick = 0.0
		authority.tick(true)            # every settlement stays current, also without visitors
		var t := int(stats["ticks"])
		print("server: %d connected | frame avg %.2f ms max %.2f ms | msgs %d cmds %d rejected %d chat %d | out %d KB" % [_peers.size(), float(stats["tick_ms_sum"]) / maxf(1.0, t), float(stats["tick_ms_max"]), int(stats["messages"]), int(stats["commands"]), int(stats["rejected"]), int(stats["chat"]), int(stats["bytes_out"]) / 1024])
		stats["tick_ms_max"] = 0.0
	_save_tick += delta
	if _save_tick >= float(cfg.get("save_every_s", 60)):
		_save_tick = 0.0
		save()
	var ms := (Time.get_ticks_usec() - us) / 1000.0
	stats["tick_ms_max"] = maxf(float(stats["tick_ms_max"]), ms)
	stats["tick_ms_sum"] = float(stats["tick_ms_sum"]) + ms
	stats["ticks"] = int(stats["ticks"]) + 1


func _accept(tcp: StreamPeerTCP) -> void:
	if _peers.size() >= int(cfg.get("max_players", 64)):
		tcp.disconnect_from_host()
		return
	var ws := WebSocketPeer.new()
	ws.inbound_buffer_size = int(cfg.get("max_message_bytes", 8192)) * 8
	ws.accept_stream(tcp)
	_peers[_next] = {"ws": ws, "player_id": "", "ip": tcp.get_connected_host(), "settlement_id": "", "rate": {}, "presence": {}, "joined": false}
	_next += 1


func _poll(id: int) -> void:
	var p: Dictionary = _peers[id]
	var ws: WebSocketPeer = p["ws"]
	ws.poll()
	var st := ws.get_ready_state()
	if st == WebSocketPeer.STATE_CLOSED:
		_drop(id)
		return
	if st != WebSocketPeer.STATE_OPEN:
		return
	while ws.get_available_packet_count() > 0:
		var text := ws.get_packet().get_string_from_utf8()
		stats["messages"] = int(stats["messages"]) + 1
		var m := NetProtocol.decode_client(text, int(cfg.get("max_message_bytes", 8192)))
		if m.is_empty():
			_send(id, {"t": "error", "reason": "malformed message"})
			continue
		_handle(id, m)


func _drop(id: int) -> void:
	var pid := str(_peers[id].get("player_id", ""))
	var sid := str(_peers[id].get("settlement_id", ""))
	_peers.erase(id)
	if pid != "":
		_broadcast_settlement(sid, {"t": "left", "id": pid})
	if pid != "":
		player_left.emit(pid)


func _send(id: int, msg: Dictionary) -> void:
	var ws: WebSocketPeer = _peers[id]["ws"]
	if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		var txt := NetProtocol.encode(msg)
		stats["bytes_out"] = int(stats["bytes_out"]) + txt.length()
		ws.send_text(txt)


## Token bucket per connection and kind; false = too many.
func _allow(id: int, kind: String, per: float, window_s: float) -> bool:
	var r: Dictionary = _peers[id]["rate"]
	var t := Time.get_ticks_msec() / 1000.0
	var b: Array = r.get(kind, [per, t])
	var tokens := minf(per, float(b[0]) + (t - float(b[1])) * per / window_s)
	if tokens < 1.0:
		r[kind] = [tokens, t]
		return false
	r[kind] = [tokens - 1.0, t]
	return true


func _handle(id: int, m: Dictionary) -> void:
	var p: Dictionary = _peers[id]
	var kind := str(m["t"])
	if kind != "hello" and str(p["player_id"]) == "":
		_send(id, {"t": "error", "reason": "say hello first"})
		return
	match kind:
		"hello":
			_hello(id, m)
		"ping":
			_send(id, {"t": "pong", "n": m.get("n", 0), "time": now()})
		"cmd":
			if not _allow(id, "cmd", float(cfg["rate"]["commands_per_10s"]), 10.0):
				_send(id, {"t": "result", "command_id": str(m.get("command", {}).get("command_id", "")), "ok": false, "reason": "too many commands – slow down"})
				return
			var c: Dictionary = m.get("command", {})
			if not c is Dictionary:
				return
			c = c.duplicate(true)
			c["issuer"] = p["player_id"]          # the connection is the identity – never the payload
			if not c.has("command_id"):
				c["command_id"] = Ids.generate("cmd", 16)
			var res := authority.submit(c)
			stats["commands"] = int(stats["commands"]) + 1
			if not res.get("ok", false):
				stats["rejected"] = int(stats["rejected"]) + 1
			_send(id, {"t": "result", "command_id": c["command_id"], "ok": res.get("ok", false), "reason": res.get("reason", ""), "result": res.get("result", {})})
			if res.get("ok", false):
				var sid := str(c.get("settlement_id", ""))
				var rec := authority.find(sid)
				_broadcast_settlement(sid, {"t": "state", "settlement_id": sid, "hash": WorldAuthority.state_hash(rec).substr(0, 16), "seq": res.get("seq", 0)})
		"fetch":
			var sid2 := str(m.get("settlement_id", ""))
			if _member(p["player_id"], sid2):
				_send(id, {"t": "snapshot", "settlement_id": sid2, "record": authority.snapshot(sid2)})
			else:
				_send(id, {"t": "error", "reason": "not a resident of this settlement"})
		"presence":
			if _allow(id, "presence", float(cfg["rate"]["presence_per_s"]), 1.0):
				_presence(id, m)
		"chat":
			_chat(id, m)
		"mod":
			_moderate(id, m)


func _hello(id: int, m: Dictionary) -> void:
	var p: Dictionary = _peers[id]
	var pid := str(m.get("player_id", ""))
	if int(m.get("protocol", 0)) != NetProtocol.VERSION:
		_send(id, {"t": "error", "reason": "protocol version %d expected" % NetProtocol.VERSION})
		return
	if str(p["player_id"]) != "":
		_send(id, {"t": "error", "reason": "already logged in"})        # one identity per connection
		return
	if not Ids.has_prefix(pid, "plr"):
		_send(id, {"t": "error", "reason": "invalid player id"})
		return
	match str(cfg["auth"]["mode"]):
		"dev":
			if not str(p["ip"]) in ["127.0.0.1", "::1", "0:0:0:0:0:0:0:1"]:
				_send(id, {"t": "error", "reason": "dev login only from this machine"})
				return
		"hmac":
			var secret := OS.get_environment("WORLDS_AUTH_SECRET")
			if secret == "" or not NetProtocol.same_token(str(m.get("token", "")), NetProtocol.hmac_token(secret, pid)):
				_send(id, {"t": "error", "reason": "authentication failed"})
				return
		_:
			_send(id, {"t": "error", "reason": "no login method configured"})
			return
	for other in _peers:
		if other != id and str(_peers[other]["player_id"]) == pid:
			_send(other, {"t": "notice", "text": "Du hast dich an einem anderen Gerät angemeldet."})
			(_peers[other]["ws"] as WebSocketPeer).close()
	p["player_id"] = pid
	p["name"] = str(m.get("name", "Spieler:in")).substr(0, 32)
	p["appearance"] = m.get("appearance", {}) if m.get("appearance", {}) is Dictionary else {}
	var home := ""
	for r in records:
		if pid in r.get("resident_player_ids", []):
			home = str(r["settlement_id"])
	# development server: a newcomer joins the test settlement (with real
	# accounts, joining another settlement is Phase 8 migration)
	if home == "" and str(cfg["auth"]["mode"]) == "dev":
		for r in records:
			if str(r["settlement_id"]) == "stl_server_test":
				(r["resident_player_ids"] as Array).append(pid)
				home = "stl_server_test"
	p["settlement_id"] = home
	# who is here (names and looks once – presence then only carries movement)
	var profiles: Array = []
	for other in _peers:
		var q: Dictionary = _peers[other]
		if other != id and str(q["settlement_id"]) == home and str(q["player_id"]) != "":
			profiles.append({"id": q["player_id"], "name": q["name"], "appearance": q["appearance"]})
			_send(other, {"t": "profiles", "players": [{"id": pid, "name": p["name"], "appearance": p["appearance"]}]})
	_send(id, {"t": "welcome", "player_id": pid, "roles": roles_of(pid, home), "time": now(), "settlement_id": home, "chat": _chat_log.filter(func(c): return c["sid"] == home).slice(-20), "profiles": profiles})
	player_joined.emit(pid)


func roles_of(pid: String, sid: String) -> Array:
	var out: Array = ["player"]
	var rec := authority.find(sid) if sid != "" else {}
	if not rec.is_empty():
		out.append("resident")
		if pid in WorldAuthority.admins_of(rec):
			out.append("administration")
	for role in ["moderator", "developer"]:
		if pid in cfg.get("roles", {}).get(role, []):
			out.append(role)
	return out


func _member(pid: String, sid: String) -> bool:
	var rec := authority.find(sid)
	return not rec.is_empty() and pid in rec.get("resident_player_ids", [])


## Presence: positions are plausibility-checked (no teleporting); only the
## server's accepted position is shown to others.
func _presence(id: int, m: Dictionary) -> void:
	var p: Dictionary = _peers[id]
	if str(m.get("settlement_id", "")) != str(p["settlement_id"]):
		return
	var pos_a: Array = m.get("pos", [0, 0]) if m.get("pos") is Array else [0, 0]
	var pos := Vector2(float(pos_a[0]), float(pos_a[1]))
	var last: Dictionary = p["presence"]
	var t := Time.get_ticks_msec() / 1000.0
	if last.has("pos"):
		var dt := maxf(0.05, t - float(last["t"]))
		var maxd := float(cfg["movement"]["max_speed_px_s"]) * dt + float(cfg["movement"]["slack_px"])
		if pos.distance_to(last["pos"]) > maxd:
			pos = last["pos"] + (pos - last["pos"]).normalized() * maxd          # clamped, not trusted
	p["presence"] = {"pos": pos, "t": t, "facing": clampi(int(m.get("facing", 0)), 0, 7), "anim": str(m.get("anim", "idle")).substr(0, 16), "vehicle": str(m.get("vehicle", "")).substr(0, 24)}


func _broadcast_presence() -> void:
	var by_sid := {}
	for id in _peers:
		var p: Dictionary = _peers[id]
		if p["presence"].has("pos"):
			var pr: Dictionary = p["presence"]
			(by_sid.get_or_add(p["settlement_id"], []) as Array).append({"id": p["player_id"], "pos": [snappedf(pr["pos"].x, 0.1), snappedf(pr["pos"].y, 0.1)], "f": pr["facing"], "a": pr["anim"], "v": pr["vehicle"]})
	for id in _peers:
		var sid := str(_peers[id]["settlement_id"])
		if by_sid.has(sid):
			_send(id, {"t": "presence", "players": (by_sid[sid] as Array).filter(func(x): return x["id"] != _peers[id]["player_id"])})


func _broadcast_settlement(sid: String, msg: Dictionary) -> void:
	for id in _peers:
		if str(_peers[id]["settlement_id"]) == sid:
			_send(id, msg)


func _chat(id: int, m: Dictionary) -> void:
	var p: Dictionary = _peers[id]
	if int(_muted.get(p["player_id"], 0)) > now():
		_send(id, {"t": "notice", "text": "Du bist im Chat vorübergehend stummgeschaltet."})
		return
	if not _allow(id, "chat", float(cfg["rate"]["chat_per_min"]), 60.0):
		_send(id, {"t": "notice", "text": "Bitte nicht so schnell schreiben."})
		return
	var text := NetProtocol.clean_chat(str(m.get("text", "")), int(cfg["chat"]["max_len"]), cfg["chat"]["blocked_words"])
	if text == "" or str(p["settlement_id"]) == "":
		return
	var c := {"sid": p["settlement_id"], "from": p["player_id"], "name": p["name"], "text": text, "ts": now()}
	_chat_log.append(c)
	if _chat_log.size() > int(cfg["chat"]["history"]) * 10:
		_chat_log = _chat_log.slice(_chat_log.size() - int(cfg["chat"]["history"]) * 10)
	stats["chat"] = int(stats["chat"]) + 1
	_broadcast_settlement(str(p["settlement_id"]), {"t": "chat", "from": c["from"], "name": c["name"], "text": text, "ts": c["ts"]})


## Moderation: mute / kick by moderators (global role) or the settlement's
## administration for their own settlement. Logged.
func _moderate(id: int, m: Dictionary) -> void:
	var p: Dictionary = _peers[id]
	var roles := roles_of(p["player_id"], p["settlement_id"])
	var target := str(m.get("target", ""))
	if not ("moderator" in roles or "administration" in roles):
		_send(id, {"t": "error", "reason": "no moderation rights"})
		return
	if "administration" in roles and not "moderator" in roles and not _member(target, p["settlement_id"]):
		_send(id, {"t": "error", "reason": "only for your own settlement"})
		return
	match str(m.get("action", "")):
		"mute":
			_muted[target] = now() + clampi(int(m.get("minutes", 10)), 1, 1440) * 60
		"unmute":
			_muted.erase(target)
		"kick":
			for other in _peers:
				if str(_peers[other]["player_id"]) == target:
					_send(other, {"t": "notice", "text": "Du wurdest von der Moderation getrennt."})
					(_peers[other]["ws"] as WebSocketPeer).close()
					stats["kicked"] = int(stats["kicked"]) + 1
		_:
			return
	_chat_log.append({"sid": p["settlement_id"], "from": "system", "name": "Moderation", "text": "%s: %s" % [str(m["action"]), target], "ts": now(), "mod": p["player_id"]})


func save() -> void:
	var f := FileAccess.open(storage_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"version": 1, "saved_at": now(), "records": records}))
		f.close()


func _load() -> void:
	if not FileAccess.file_exists(storage_path):
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(storage_path))
	if d is Dictionary:
		records = d.get("records", [])


func _exit_tree() -> void:
	save()
