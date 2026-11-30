class_name DevTools
extends RefCounted
## Developer test world – owner only (docs/DEV_TOOLS.md).
##
## Unlocked once with the owner's code (only its salted hash is in
## data/dev/dev.json). All tools work in a SEPARATE world: entering copies the
## current local world into user://dev_world.json and switches storage; the
## test world has its own clock offset (time warp only goes forward there).
## Leaving switches back to the real world, which was never touched.

static var _cfg: Dictionary = {}


static func cfg() -> Dictionary:
	if _cfg.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/dev/dev.json"))
		_cfg = d if d is Dictionary else {}
	return _cfg


static func check_code(code: String) -> bool:
	var c := cfg()
	if c.is_empty() or code.strip_edges() == "":
		return false
	return (str(c["salt"]) + code.strip_edges().to_upper()).sha256_text() == str(c["code_sha256"])


static func unlock(code: String) -> bool:
	if not check_code(code):
		return false
	LocalProfile.set_setting("dev_unlocked", true)
	return true


static func is_unlocked() -> bool:
	return bool(LocalProfile.get_setting("dev_unlocked", false))


static func in_dev_world() -> bool:
	return bool(LocalProfile.get_setting("dev_world", false)) and WorldState.save_path == dev_path()


static func dev_path() -> String:
	return str(cfg().get("dev_world_path", "user://dev_world.json"))


## Applied at start-up (main.gd) so a reload stays in the test world.
static func apply_at_startup() -> void:
	if is_unlocked() and bool(LocalProfile.get_setting("dev_world", false)):
		WorldState.use_storage(dev_path(), false)
		GameClock.server_offset_seconds = float(LocalProfile.get_setting("dev_time_offset", 0.0))


## Copies the real world into the test world (fresh = start again from the real state).
static func enter(fresh: bool) -> void:
	if not is_unlocked():
		return
	WorldState.save_world()
	var real := WorldState.DEFAULT_SAVE_PATH
	if fresh or not FileAccess.file_exists(dev_path()):
		var txt := FileAccess.get_file_as_string(real)
		var f := FileAccess.open(dev_path(), FileAccess.WRITE)
		if f:
			f.store_string(txt)
			f.close()
		LocalProfile.set_setting("dev_time_offset", 0.0)
	LocalProfile.set_setting("dev_world", true)
	apply_at_startup()


static func leave() -> void:
	if WorldState.save_path == dev_path():
		WorldState.save_world()
	LocalProfile.set_setting("dev_world", false)
	GameClock.server_offset_seconds = 0.0
	WorldState.use_storage(WorldState.DEFAULT_SAVE_PATH, false)


## Time warp in the test world: the simulation really runs every day step.
static func warp(seconds: float, scene: Node) -> String:
	if not in_dev_world():
		return "Nur in der Testwelt."
	GameClock.server_offset_seconds += seconds
	LocalProfile.set_setting("dev_time_offset", GameClock.server_offset_seconds)
	var us := Time.get_ticks_usec()
	var t := int(GameClock.get_utc_unix())
	if scene and scene.get("sim") != null:
		scene.sim.fast_forward(t)
		scene._sync_building_visuals()
		scene._sync_npc_nodes()
		scene.persist()
	if WorldState.authority:
		WorldState.authority.tick(true)
	WorldState.save_world()
	return "Zeit vorgespult: +%s (%.0f ms Simulation)." % [_span(seconds), (Time.get_ticks_usec() - us) / 1000.0]


static func _span(s: float) -> String:
	if s < 86400.0:
		return "%d h" % int(s / 3600.0)
	return "%d Tage" % int(s / 86400.0)


## Living-Assets state of every building (presets of the state matrix).
static func set_all_buildings(scene: Node, preset: String) -> String:
	if not in_dev_world() or scene == null:
		return "Nur in der Testwelt."
	var rec: Dictionary = scene.record
	var all: Dictionary = rec.get("visual_states", {})
	var t := int(GameClock.get_utc_unix())
	for bid in scene.building_nodes:
		var vs := VisualState.preset(preset)
		vs.changed_at_unix = t
		all[bid] = vs.to_dict()
		if rec.get("core", {}).has("condition"):
			rec["core"]["condition"][bid] = {"01_neu": 1.0, "05_vernachlaessigt": 0.45, "06_heruntergekommen": 0.25, "07_beschaedigt": 0.5, "08_schwer_beschaedigt": 0.2, "09_ausgebrannt": 0.05, "12_restauriert": 1.0}.get(preset, 1.0)
	rec["visual_states"] = all
	scene._sync_building_visuals()
	scene.persist()
	return "Alle Gebäude: " + preset.substr(3).replace("_", " ")


## Changes values of the test settlement.
static func set_value(scene: Node, what: String) -> String:
	if not in_dev_world() or scene == null:
		return "Nur in der Testwelt."
	var rec: Dictionary = scene.record
	var st: Dictionary = rec["core"]["stocks"]
	var people: int = maxi(1, SettlementCore.alive_npcs(rec).size())
	match what:
		"food_empty":
			st["food"] = 0.0
		"food_full":
			st["food"] = 50.0 * people
		"materials_empty":
			st["materials"] = 0.0
		"tools_empty":
			st["tools"] = 0.0
		"money":
			EconomyCore._pay(rec["economy"], EconomyCore.WORLD, EconomyCore.player_account(LocalProfile.player_id), 1000000, "Testwelt: Guthaben", int(GameClock.get_utc_unix()))
		"treasury_empty":
			var acc: Dictionary = rec["economy"]["accounts"]
			EconomyCore._pay(rec["economy"], EconomyCore.COMMUNITY, EconomyCore.WORLD, int(acc.get(EconomyCore.COMMUNITY, 0)), "Testwelt: Kasse geleert", int(GameClock.get_utc_unix()))
		"settlers":
			var day := int(rec["core"]["day"])
			for i in 3:
				if SettlementCore.housing_free(rec, scene.data, scene.sim.config) > 0:
					SettlementCore.new_settler(rec, scene.data, scene.sim.config, day)
			scene._sync_npc_nodes()
		"heal":
			for r in SettlementCore.alive_npcs(rec):
				r["health"] = {"status": "healthy", "until_day": 0}
		"fire":
			var bids: Array = scene.building_nodes.keys()
			bids.sort()
			var bid: String = bids[int(GameClock.get_utc_unix()) % bids.size()]
			VisualEventRouter.apply_building_event(rec, bid, "fire_small", int(GameClock.get_utc_unix()), scene.sim.config)
			rec["core"]["events"].append({"t": int(GameClock.get_utc_unix()), "kind": "fire", "npc": "", "data": {"building": bid, "contained": true}})
			scene._sync_building_visuals()
		_:
			return "Unbekannt."
	scene.persist()
	scene._emit_wallet()
	return {"food_empty": "Lebensmittelvorrat geleert.", "food_full": "Lebensmittelvorrat aufgefüllt (50 Tage).", "materials_empty": "Baumaterial geleert.", "tools_empty": "Werkzeug geleert.",
		"money": "+10.000 Kr Guthaben.", "treasury_empty": "Gemeindekasse geleert.", "settlers": "Neue Einwohner (sofern Wohnraum frei).", "heal": "Alle gesund.", "fire": "Ein Brand wurde ausgelöst."}[what]
