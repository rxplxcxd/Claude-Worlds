extends Node
## Load test (docs/MULTIPLAYER_FOUNDATION.md §7): N bot clients against a
## running simulation server (godot --headless --path . res://server/sim_server.tscn -- --seed-test 50).
## Each bot walks (presence 5 Hz), works a shift / buys something every
## ~15 s, chats every ~25 s. Measures command latency and losses.
## Run: godot --headless --path . res://tools/net/load_test.tscn -- ws://127.0.0.1:8787 50 60
var bots: Array = []
var url := "ws://127.0.0.1:8787"
var n := 50
var seconds := 60.0
var _t := 0.0
var _results := {"ok": 0, "rejected": 0, "chat": 0, "presence": 0, "welcome": 0, "notices": 0}
var _next_act: Dictionary = {}
var _pos: Dictionary = {}
var _lat_ping: Array = []


func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() > 0:
		url = a[0]
	if a.size() > 1:
		n = int(a[1])
	if a.size() > 2:
		seconds = float(a[2])
	for i in n:
		var s := NetSession.new()
		add_child(s)
		var pid := "plr_bot_%03d" % i
		s.open(url, pid, "Bot %d" % i)
		s.welcomed.connect(func(_w): _results["welcome"] += 1)
		s.command_result.connect(func(_id, r): _results["ok" if r.get("ok", false) else "rejected"] += 1)
		s.chat_received.connect(func(_m): _results["chat"] += 1)
		s.presence_updated.connect(func(_p): _results["presence"] += 1)
		s.notice.connect(func(_x): _results["notices"] += 1)
		bots.append(s)
		_next_act[i] = randf() * 15.0
		_pos[i] = Iso.grid_to_world(Vector2(12.5 + randf_range(-3, 3), 12.5 + randf_range(-3, 3)))
	print("load test: %d bots -> %s for %.0f s" % [n, url, seconds])


func _process(delta: float) -> void:
	_t += delta
	for i in bots.size():
		var s: NetSession = bots[i]
		if not s.is_open():
			continue
		var sid := str(s.welcomed_info.get("settlement_id", ""))
		_pos[i] = _pos[i] + Vector2(randf_range(-1, 1), randf_range(-0.6, 0.6)) * 160.0 * delta
		if Engine.get_process_frames() % 12 == i % 12:
			s.send_presence(sid, _pos[i], randi() % 8, "walk")
		_next_act[i] = float(_next_act[i]) - delta
		if float(_next_act[i]) <= 0.0:
			_next_act[i] = 12.0 + randf() * 6.0
			if randf() < 0.5:
				s.submit("work_shift", sid, {"building": "bld_farm_shop"})
			else:
				s.submit("buy", sid, {"building": "bld_shop_bakery", "item": "pastry"})
			if randf() < 0.5:
				s.chat("Hallo aus dem Lasttest %d" % i)
	if _t >= seconds:
		var lat: Array = []
		for s in bots:
			lat.append_array((s as NetSession).latencies)
		lat.sort()
		var p50: float = lat[lat.size() / 2] if not lat.is_empty() else -1
		var p95: float = lat[int(lat.size() * 0.95)] if not lat.is_empty() else -1
		print("RESULT bots %d welcomed %d | commands ok %d rejected %d | latency p50 %s ms p95 %s ms max %s ms | presence msgs %d | chat msgs %d | notices %d" % [n, _results["welcome"], _results["ok"], _results["rejected"], str(p50), str(p95), str(lat.back() if not lat.is_empty() else -1), _results["presence"], _results["chat"], _results["notices"]])
		get_tree().quit()
