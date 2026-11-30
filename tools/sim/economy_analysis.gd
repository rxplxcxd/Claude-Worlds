extends Node
## Phase 6 calibration: one simulated year of the founding settlement per
## seed – money is conserved, prices stay bounded, businesses and households
## remain solvent (docs/ECONOMY_SYSTEM.md §9).
## Run: godot --headless --path . res://tools/sim/economy_analysis.tscn
func _ready() -> void:
	var cfg := SettlementSim.load_config()
	var data := SettlementData.load_from_file("res://data/settlement_templates/founding_basic.json")
	for sd in [0, 1, 2]:
		var sid := "stl_econ_%d" % sd
		var r := {"settlement_id": sid, "npcs": NpcRoster.generate(sid, data.buildings, cfg.get("founding_population", {}).get("composition", [])), "resident_player_ids": ["plr_a"], "region_factors": {"food": 1.0, "water": 1.0, "energy": 1.0, "materials": 1.0}}
		var day0 := 20800
		SettlementCore.ensure(r, cfg, day0)
		var us := Time.get_ticks_usec()
		var m0 := -1
		var evc := {}
		for d in 364:
			var evs := SettlementCore.day_step(r, data, cfg, day0 + d, 60)
			for e in evs:
				evc[e["kind"]] = int(evc.get(e["kind"], 0)) + 1
			if m0 < 0:
				m0 = EconomyCore.total_money(r)
			if d % 28 == 27:
				var ec: Dictionary = r["economy"]
				var bz := []
				for bid in ec["businesses"]:
					var b: Dictionary = ec["businesses"][bid]
					if b["kind"] != "public":
						bz.append("%s:%s%s" % [b["key"].substr(0, 5), str(int(ec["accounts"]["biz:" + bid]) / 100), "" if b["status"] == "open" else "!" + b["status"]])
				print("seed %d day %3d pop %2d | kasse %8d | food %4d mat %4d tools %4d | stock f %5.0f m %5.1f t %5.1f | savings %5.1f d worried %d | money %s | %s" % [sd, d + 1, r["core"]["stats"]["population"], int(ec["accounts"]["settlement"]) / 100, ec["prices"]["food"], ec["prices"]["materials"], ec["prices"]["tools"], r["core"]["stocks"]["food"], r["core"]["stocks"]["materials"], r["core"]["stocks"]["tools"], ec["stats"]["avg_savings_days"], ec["stats"]["worried_households"], "ok" if EconomyCore.total_money(r) == m0 else "DRIFT %d" % (EconomyCore.total_money(r) - m0), " ".join(PackedStringArray(bz))])
		var ms := (Time.get_ticks_usec() - us) / 1000.0
		print("seed %d: %.1f ms/day | events %s" % [sd, ms / 364.0, str(evc.keys().filter(func(k): return k in ["price_change", "business_trouble", "business_closed", "business_expanded", "quit_unpaid", "export", "shortage_start"]).map(func(k): return "%s %d" % [k, evc[k]]))])
	get_tree().quit()
