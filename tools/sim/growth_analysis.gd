extends Node
## Phase 7 calibration: does the founding settlement grow by itself?
## Two simulated years per seed: population, homes, what the community built,
## money and building materials (docs/CONSTRUCTION_SYSTEM.md §8).
## Run: godot --headless --path . res://tools/sim/growth_analysis.tscn
func _ready() -> void:
	var cfg := SettlementSim.load_config()
	for sd in [0, 1]:
		var data := SettlementData.load_from_file("res://data/settlement_templates/founding_basic.json")
		var sid := "stl_grow_%d" % sd
		var r := {"settlement_id": sid, "npcs": NpcRoster.generate(sid, data.buildings, cfg.get("founding_population", {}).get("composition", [])), "resident_player_ids": ["plr_a"], "founder_player_id": "plr_a", "region_factors": {"food": 1.0, "water": 1.0, "energy": 1.0, "materials": 1.0}}
		var day0 := 20800
		SettlementCore.ensure(r, cfg, day0)
		var us := Time.get_ticks_usec()
		var built := []
		var m0 := -1
		for d in 720:
			var evs := SettlementCore.day_step(r, data, cfg, day0 + d, 60)
			if m0 < 0:
				m0 = EconomyCore.total_money(r)
			for e in evs:
				if e["kind"] == "building_completed":
					built.append("%d:%s" % [d, e.get("build_kind", "?")])
			if d % 60 == 59:
				var pr: Dictionary = r["property"]
				var proj: Array = pr["projects"].values().map(func(p): return "%s %s %d%%" % [p["kind"], p["stage"], int(100.0 * float(p["hours_done"]) / float(p["hours_needed"]))])
				print("seed %d day %3d pop %3d free %d | kasse %7d | mat %5.1f %d | buildings %d | projects %s" % [sd, d + 1, SettlementCore.alive_npcs(r).size(), SettlementCore.housing_free(r, data, cfg), int(r["economy"]["accounts"]["settlement"]) / 100, float(r["core"]["stocks"]["materials"]), int(r["economy"]["prices"]["materials"]), pr["buildings"].size(), proj])
		print("seed %d built: %s" % [sd, built])
		print("seed %d money conserved: %s, %.1f ms/day" % [sd, str(EconomyCore.total_money(r) == m0), (Time.get_ticks_usec() - us) / 1000.0 / 720.0])
	get_tree().quit()
