class_name PropertyCore
extends RefCounted
## Phase 7 – Property & Construction (docs/CONSTRUCTION_SYSTEM.md).
##
## Land, buildings and roads of a settlement as part of its persistent state:
##   record.property = {version, parcels{}, buildings[], projects{}, roads[],
##                      player_home{}, next_id, log[]}
## * Parcels: every building stands on a parcel with an owner (the
##   community or a player). Building on free land buys the land.
## * Projects: planned -> (permit) -> site -> shell -> finished. The
##   builders of the depot work on them (hours left after repairs), building
##   materials are used as the work goes on, the owner pays the price.
## * Finished buildings become regular entries of the settlement data –
##   housing, businesses, jobs, interiors, NPC places and traffic use them
##   without special cases. Roads are tile changes of the record.
## * Urbanisation: the community plans housing when homes run out and
##   amenities when the settlement reaches their size – the town grows.
## Deterministic, no randomness; every change is a world-authority command
## or part of the daily step.

const VERSION := 1
const BUILDABLE := ["grass", "dirt", "sand", "path"]
const ACCESS := ["road", "sidewalk", "plaza", "path"]
const STAGES := ["planned", "site", "shell", "finished"]

static var _cat: Dictionary = {}


static func catalog() -> Dictionary:
	if _cat.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/construction/catalog.json"))
		_cat = d if d is Dictionary else {"kinds": {}}
	return _cat


static func kind(k: String) -> Dictionary:
	return catalog()["kinds"].get(k, {})


static func ensure(record: Dictionary, data: SettlementData) -> Dictionary:
	var pr: Dictionary = record.get("property", {})
	if int(pr.get("version", 0)) == VERSION:
		return pr
	pr = {"version": VERSION, "parcels": {}, "buildings": [], "projects": {}, "roads": [], "player_home": {}, "next_id": 1, "log": [], "rev": 0, "template_decor": []}
	if data != null:
		for b in data.buildings:
			var owner := "settlement"
			if str(b.get("type", "")) == "player_home":
				owner = "player:" + str(record.get("founder_player_id", ""))
			pr["parcels"]["prc_" + str(b["id"]).trim_prefix("bld_")] = {"cells": _cells_of(b), "owner": owner, "building": str(b["id"]), "since_day": int(record.get("core", {}).get("day", 0))}
	record["property"] = pr
	# the founding buildings get their gardens, planters and art once
	if data != null:
		# a template shared by several records (tests, tools) keeps only one set
		data.props = data.props.filter(func(p): return not p.get("template_decor", false))
		for b in data.buildings:
			var e := {"id": str(b["id"]), "type": str(b.get("type", "")), "grid": [int(b["grid_v"].x), int(b["grid_v"].y)], "footprint": [int(b["footprint_v"].x), int(b["footprint_v"].y)]}
			for d in DecorPlanner.decor_for(record, data, e):
				pr["template_decor"].append(d)
				var pd := _prop_for_data(d)
				pd["template_decor"] = true
				data.props.append(pd)
	return pr


static func _cells_of(b: Dictionary) -> Array:
	var g: Vector2 = b.get("grid_v", Vector2(b.get("grid", [0, 0])[0], b.get("grid", [0, 0])[1]))
	var f: Vector2 = b.get("footprint_v", Vector2(b.get("footprint", [1, 1])[0], b.get("footprint", [1, 1])[1]))
	var out: Array = []
	for y in range(int(g.y), int(g.y + f.y)):
		for x in range(int(g.x), int(g.x + f.x)):
			out.append([x, y])
	return out


## Applies built buildings and roads to the settlement data (called by
## SettlementData.apply_record and when something is finished).
static func apply_to_data(record: Dictionary, data: SettlementData) -> void:
	var pr: Dictionary = record.get("property", {})
	for c in pr.get("roads", []):
		data.set_tile(int(c[0]), int(c[1]), "road")
	for d in pr.get("template_decor", []):
		var pd := _prop_for_data(d)
		pd["template_decor"] = true
		data.props.append(pd)
	var have := {}
	for b in data.buildings:
		have[str(b["id"])] = true
	for e in pr.get("buildings", []):
		if not have.has(str(e["id"])):
			data.buildings.append(_entry_for_data(e))
			for d in e.get("decor", []):
				data.props.append(_prop_for_data(d))


static func _prop_for_data(d: Dictionary) -> Dictionary:
	var out := d.duplicate(true)
	out["grid_v"] = Vector2(float(d["grid"][0]), float(d["grid"][1]))
	return out


static func _entry_for_data(e: Dictionary) -> Dictionary:
	var out := e.duplicate(true)
	out["grid_v"] = Vector2(float(e["grid"][0]), float(e["grid"][1]))
	out["footprint_v"] = Vector2(float(e["footprint"][0]), float(e["footprint"][1]))
	return out


# --- where can something be built ---------------------------------------------------

static func occupied(record: Dictionary, data: SettlementData) -> Dictionary:
	var occ := {}
	for b in data.buildings:
		for c in data.get_building_cells(b):
			occ[c] = str(b["id"])
	for p in data.props:
		var g: Vector2 = p.get("grid_v", Vector2(-9, -9))
		occ[Vector2i(int(floor(g.x)), int(floor(g.y)))] = "prop"
	for pid in record.get("property", {}).get("projects", {}):
		var pj: Dictionary = record["property"]["projects"][pid]
		for c in pj.get("cells", []):
			occ[Vector2i(int(c[0]), int(c[1]))] = pid
	return occ


static func zone_of(data: SettlementData, cell: Vector2i) -> String:
	return "gewerbe" if Vector2(cell).distance_to(plaza_centre(data)) <= 7.5 else "wohnen"


static var _plaza_cache: Dictionary = {}


## Centre of the village square (the commercial heart of the zoning).
static func plaza_centre(data: SettlementData) -> Vector2:
	var key := data.get_instance_id()
	if _plaza_cache.has(key):
		return _plaza_cache[key]
	var n := 0
	var sum := Vector2.ZERO
	for y in data.size.y:
		for x in data.size.x:
			if data.get_tile(x, y) == "plaza":
				sum += Vector2(x + 0.5, y + 0.5)
				n += 1
	var c := sum / n if n > 0 else Vector2(data.size) * 0.5
	_plaza_cache[key] = c
	return c


## "" if the thing fits there, else the reason (German, shown to the player).
static func check_place(record: Dictionary, data: SettlementData, k: String, variant: int, grid: Vector2i, occ: Dictionary = {}) -> String:
	var fp := footprint_of(k, variant)
	if fp == Vector2i.ZERO:
		return "Unbekannte Bauart."
	if occ.is_empty():
		occ = occupied(record, data)
	var access := false
	for y in range(grid.y, grid.y + fp.y):
		for x in range(grid.x, grid.x + fp.x):
			if x < 1 or y < 1 or x >= data.size.x - 1 or y >= data.size.y - 1:
				return "Zu nah am Rand der Siedlung."
			if occ.has(Vector2i(x, y)):
				return "Hier steht schon etwas."
			var tile := data.get_tile(x, y)
			if not tile in BUILDABLE:
				return "Auf %s kann man nicht bauen." % {"road": "der Straße", "sidewalk": "dem Gehweg", "plaza": "dem Platz", "water": "dem Wasser", "field": "dem Feld"}.get(tile, "diesem Boden")
	if k == "road":
		for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if data.get_tile(grid.x + o.x, grid.y + o.y) in ["road", "plaza"]:
				return ""
		return "Eine neue Straße muss an eine bestehende anschließen."
	for y in range(grid.y - 1, grid.y + fp.y + 1):
		for x in range(grid.x - 1, grid.x + fp.x + 1):
			if data.get_tile(x, y) in ACCESS:
				access = true
	if not access:
		return "Das Grundstück braucht einen Zugang (Straße, Gehweg oder Weg daneben)."
	return ""


static func footprint_of(k: String, variant: int) -> Vector2i:
	if k == "road":
		return Vector2i(1, 1)
	var vs: Array = kind(k).get("variants", [])
	if vs.is_empty():
		return Vector2i.ZERO
	var f: Array = vs[posmod(variant, vs.size())]["footprint"]
	return Vector2i(int(f[0]), int(f[1]))


static func population(record: Dictionary) -> int:
	return SettlementCore.alive_npcs(record).size() + record.get("resident_player_ids", []).size()


## Price of building there for an owner: construction price (to the builders
## of the depot) + land (to the community) + materials at the market price.
static func price(record: Dictionary, data: SettlementData, k: String, variant: int, grid: Vector2i) -> Dictionary:
	var spec: Dictionary = catalog()["road"] if k == "road" else kind(k)
	var fp := footprint_of(k, variant)
	var land := 0
	if k != "road":
		var centre := Vector2(data.size) * 0.5
		var near := 1.0 - clampf(Vector2(grid).distance_to(centre) / 14.0, 0.0, 0.7)
		land = int(round(fp.x * fp.y * 80000 * (0.6 + near)))
	var mat_price := int(record.get("economy", {}).get("prices", {}).get("materials", 4000))
	return {"build": int(spec.get("cents", 0)), "land": land, "materials": int(spec.get("materials", 0)), "materials_cents": int(spec.get("materials", 0)) * mat_price,
		"hours": float(spec.get("hours", 10)), "total": int(spec.get("cents", 0)) + land + int(spec.get("materials", 0)) * mat_price}


# --- commands -----------------------------------------------------------------------------

## Plans a building (or a road cell). actor = "player:<id>" or "settlement".
## Players pay now; the community pays from its fund. Returns {ok, reason, project}.
static func plan(record: Dictionary, data: SettlementData, actor: String, k: String, variant: int, grid: Vector2i, day: int, t: int, approved: bool) -> Dictionary:
	var pr := ensure(record, data)
	var spec: Dictionary = catalog()["road"] if k == "road" else kind(k)
	if spec.is_empty():
		return {"ok": false, "reason": "Unbekannte Bauart."}
	if population(record) < int(spec.get("min_population", 0)):
		return {"ok": false, "reason": "%s gibt es erst ab %d Einwohnern." % [spec.get("label", k), int(spec["min_population"])]}
	var why := check_place(record, data, k, variant, grid)
	if why != "":
		return {"ok": false, "reason": why}
	var p := price(record, data, k, variant, grid)
	var ec: Dictionary = record.get("economy", {})
	if ec.is_empty():
		return {"ok": false, "reason": "Wirtschaft nicht bereit."}
	var depot := _depot(record)
	var builder: String = "biz:" + depot if depot != "" else EconomyCore.COMMUNITY
	var payments: Array = []
	if actor.begins_with("player:"):
		if int(ec["accounts"].get(actor, 0)) < int(p["total"]):
			return {"ok": false, "reason": "Nicht genug Geld (%s nötig)." % EconomyCore.fmt(int(p["total"]))}
		payments = [[builder, EconomyCore._pay(ec, actor, builder, int(p["build"]), "Bauauftrag", t)],
			[EconomyCore.COMMUNITY, EconomyCore._pay(ec, actor, EconomyCore.COMMUNITY, int(p["land"]), "Grundstück", t)],
			[EconomyCore.MARKET, EconomyCore._pay(ec, actor, EconomyCore.MARKET, int(p["materials_cents"]), "Baumaterial", t)]]
	else:
		if int(ec["accounts"].get(EconomyCore.COMMUNITY, 0)) < int(p["build"]) + int(p["materials_cents"]):
			return {"ok": false, "reason": "Die Gemeindekasse reicht nicht."}
		if builder != EconomyCore.COMMUNITY:
			payments.append([builder, EconomyCore._pay(ec, EconomyCore.COMMUNITY, builder, int(p["build"]), "Bauauftrag der Gemeinde", t)])
		payments.append([EconomyCore.MARKET, EconomyCore._pay(ec, EconomyCore.COMMUNITY, EconomyCore.MARKET, int(p["materials_cents"]), "Baumaterial", t)])
	var fp := footprint_of(k, variant)
	var cells: Array = []
	for y in range(grid.y, grid.y + fp.y):
		for x in range(grid.x, grid.x + fp.x):
			cells.append([x, y])
	var id := "prj_%d" % int(pr["next_id"])
	pr["next_id"] = int(pr["next_id"]) + 1
	var pj := {"id": id, "kind": k, "variant": variant, "grid": [grid.x, grid.y], "footprint": [fp.x, fp.y], "cells": cells, "owner": actor,
		"stage": "site" if approved else "planned", "hours_done": 0.0, "hours_needed": float(p["hours"]), "materials_needed": float(p["materials"]),
		"materials_used": 0.0, "planned_day": day, "payments": payments}
	pr["projects"][id] = pj
	_log(pr, t, "planned", id, actor)
	return {"ok": true, "project": pj, "price": p}


static func approve(record: Dictionary, id: String, by: String, t: int) -> Dictionary:
	var pj: Dictionary = record.get("property", {}).get("projects", {}).get(id, {})
	if pj.is_empty() or pj["stage"] != "planned":
		return {"ok": false, "reason": "Kein Bauantrag offen."}
	pj["stage"] = "site"
	pj["approved_by"] = by
	_log(record["property"], t, "approved", id, by)
	return {"ok": true}


## Withdraws a plan that has not started yet; players get their money back.
static func cancel(record: Dictionary, id: String, by: String, t: int) -> Dictionary:
	var pr: Dictionary = record.get("property", {})
	var pj: Dictionary = pr.get("projects", {}).get(id, {})
	if pj.is_empty():
		return {"ok": false, "reason": "Unbekanntes Bauvorhaben."}
	if float(pj["hours_done"]) > 0.0:
		return {"ok": false, "reason": "Die Bauarbeiten haben schon begonnen."}
	# every receiver pays back what it got (what it still has)
	var payer := str(pj["owner"]) if str(pj["owner"]).begins_with("player:") else EconomyCore.COMMUNITY
	for pay in pj.get("payments", []):
		if str(pay[0]) != payer:
			EconomyCore._pay(record["economy"], str(pay[0]), payer, int(pay[1]), "Rückzahlung Bauvorhaben", t)
	pr["projects"].erase(id)
	_log(pr, t, "cancelled", id, by)
	return {"ok": true}


## A player moves into a home they own (Wohnraum).
static func move_in(record: Dictionary, pid: String, bid: String, t: int) -> Dictionary:
	var pr: Dictionary = record.get("property", {})
	var parcel := parcel_of(record, bid)
	if parcel.is_empty() or parcel["owner"] != "player:" + pid:
		return {"ok": false, "reason": "Nur in ein eigenes Haus."}
	var e := built_entry(record, bid)
	if e.is_empty() and bid != "bld_player_home":
		return {"ok": false, "reason": "Kein Wohnhaus."}
	if not e.is_empty() and not str(e.get("type", "")) in ["house", "apartment"]:
		return {"ok": false, "reason": "Das ist kein Wohnhaus."}
	pr["player_home"][pid] = bid
	_log(pr, t, "moved_in", bid, "player:" + pid)
	return {"ok": true}


static func parcel_of(record: Dictionary, bid: String) -> Dictionary:
	for k in record.get("property", {}).get("parcels", {}):
		if str(record["property"]["parcels"][k].get("building", "")) == bid:
			return record["property"]["parcels"][k]
	return {}


static func built_entry(record: Dictionary, bid: String) -> Dictionary:
	for e in record.get("property", {}).get("buildings", []):
		if str(e["id"]) == bid:
			return e
	return {}


## Demolishes a building that was built (Phase 7) – only empty ones (nobody
## lives or works there). The land stays with the owner.
static func demolish(record: Dictionary, data: SettlementData, bid: String, by: String, t: int) -> Dictionary:
	var e := built_entry(record, bid)
	if e.is_empty():
		return {"ok": false, "reason": "Nur selbst errichtete Gebäude können abgerissen werden."}
	for r in SettlementCore.alive_npcs(record):
		if str(r.get("home_id", "")) == bid or str(r.get("workplace_id", "")) == bid:
			return {"ok": false, "reason": "Dort wohnt oder arbeitet noch jemand."}
	record["property"]["buildings"].erase(e)
	for i in range(data.buildings.size() - 1, -1, -1):
		if str(data.buildings[i]["id"]) == bid:
			data.buildings.remove_at(i)
	for i in range(data.props.size() - 1, -1, -1):
		if str(data.props[i].get("decor_of", "")) == bid:
			data.props.remove_at(i)
	var parcel := parcel_of(record, bid)
	if not parcel.is_empty():
		parcel["building"] = ""
	var biz: Dictionary = record.get("economy", {}).get("businesses", {}).get(bid, {})
	if not biz.is_empty():
		biz["status"] = "closed"
	record["property"]["rev"] = int(record["property"]["rev"]) + 1
	_log(record["property"], t, "demolished", bid, by)
	return {"ok": true}


# --- the daily step ------------------------------------------------------------------------

## Builders' hours after repairs go into the projects (oldest first);
## materials are used as the work goes on. Returns the hours used.
static func day_step(record: Dictionary, data: SettlementData, cfg: Dictionary, day: int, t: int, hours: float, events: Array) -> float:
	var pr := ensure(record, data)
	var used := 0.0
	var ids: Array = pr["projects"].keys()
	ids.sort_custom(func(a, b): return int(str(a).trim_prefix("prj_")) < int(str(b).trim_prefix("prj_")))
	var stocks: Dictionary = record["core"]["stocks"]
	for id in ids:
		if hours - used <= 0.01:
			break
		var pj: Dictionary = pr["projects"][id]
		if pj["stage"] == "planned":
			continue
		var need := float(pj["hours_needed"]) - float(pj["hours_done"])
		var h := minf(need, hours - used)
		# materials in step with the work: without them the site waits
		var mat_need := float(pj["materials_needed"]) * (float(pj["hours_done"]) + h) / float(pj["hours_needed"]) - float(pj["materials_used"])
		var have := float(stocks.get("materials", 0.0))
		if mat_need > have:
			h *= have / mat_need if mat_need > 0.0 else 1.0
			mat_need = have
		if h <= 0.01:
			if int(pj.get("waiting_since", -1)) < 0:
				pj["waiting_since"] = day
				events.append(SettlementCore._ev(t, "construction_waiting", "", {"project": id, "for": "materials"}))
			continue
		pj.erase("waiting_since")
		stocks["materials"] = snappedf(have - maxf(0.0, mat_need), 0.001)
		pj["materials_used"] = snappedf(float(pj["materials_used"]) + maxf(0.0, mat_need), 0.001)
		pj["hours_done"] = snappedf(float(pj["hours_done"]) + h, 0.01)
		used += h
		var share := float(pj["hours_done"]) / float(pj["hours_needed"])
		var stage := "finished" if share >= 0.999 else ("shell" if share >= 0.35 else "site")
		if stage != pj["stage"]:
			pj["stage"] = stage
			events.append(SettlementCore._ev(t, "construction_" + stage, "", {"project": id, "build_kind": pj["kind"]}))
		if stage == "finished":
			_finish(record, data, cfg, pj, day, t, events)
	urbanise(record, data, cfg, day, t, events)
	return used


static func _finish(record: Dictionary, data: SettlementData, cfg: Dictionary, pj: Dictionary, day: int, t: int, events: Array) -> void:
	var pr: Dictionary = record["property"]
	pr["projects"].erase(pj["id"])
	pr["rev"] = int(pr["rev"]) + 1
	if pj["kind"] == "road":
		var c: Array = pj["cells"][0]
		pr["roads"].append(c)
		data.set_tile(int(c[0]), int(c[1]), "road")
		events.append(SettlementCore._ev(t, "road_built", "", {"cell": c}))
		return
	var spec := kind(str(pj["kind"]))
	var vs: Array = spec["variants"]
	var v: Dictionary = vs[posmod(int(pj["variant"]), vs.size())]
	var n := int(pr["next_id"])
	pr["next_id"] = n + 1
	var bid := "bld_c%d" % n
	var label := str(spec.get("label", pj["kind"]))
	if v.has("label"):
		label = str(v["label"])
	var e := {"id": bid, "type": str(spec["type"]), "name": _name_for(record, label, n), "grid": pj["grid"], "footprint": pj["footprint"],
		"sprite": str(v["path"]), "anchor_src": v["anchor_src"], "size_src": v["size_src"], "kind": pj["kind"], "built_day": day,
		"function": label, "text": "Gebaut am %s Tag der Siedlung. Bauherr: %s." % [str(day - int(record.get("lifecycle", {}).get("since_day", day)) + 1) + ".", "die Gemeinde" if pj["owner"] == "settlement" else "ein:e Bewohner:in"]}
	if spec.has("business"):
		e["business"] = str(spec["business"])
	if spec.has("housing"):
		var hv = spec["housing"]
		e["housing"] = int(hv[clampi(int(v.get("level", 1)) - 1, 0, hv.size() - 1)]) if hv is Array else int(hv)
	if v.has("level"):
		e["storeys"] = int(v["level"]) + 1
	if bool(spec.get("walkable", false)):
		e["walkable"] = true
	pr["buildings"].append(e)
	data.buildings.append(_entry_for_data(e))
	# its surroundings get matching details (gardens, terraces, benches …)
	e["decor"] = DecorPlanner.decor_for(record, data, e)
	for d in e["decor"]:
		data.props.append(_prop_for_data(d))
	pr["parcels"]["prc_c%d" % n] = {"cells": pj["cells"], "owner": pj["owner"], "building": bid, "since_day": day}
	# the business opens (Phase 6) – private owners run their own
	var ec: Dictionary = record.get("economy", {})
	if not ec.is_empty():
		var key := EconomyCore.business_key(str(spec["type"]), e)
		if key != "":
			var b := EconomyCore._new_business(ec, bid, key, str(pj["owner"]), day, label)
			if str(pj["owner"]).begins_with("player:"):
				b["kind"] = "commercial" if b["kind"] != "public" else b["kind"]
	events.append(SettlementCore._ev(t, "building_completed", "", {"building": bid, "build_kind": pj["kind"], "owner": pj["owner"]}))


static func _name_for(record: Dictionary, label: String, n: int) -> String:
	var streets := ["am Birkenweg", "an der Linde", "am Markt", "am Bach", "Am Hang", "an der Brücke", "am Feld", "im Grund", "am Weiher", "Zur Sonne"]
	return "%s %s" % [label, streets[n % streets.size()]]


static func _depot(record: Dictionary) -> String:
	for bid in record.get("economy", {}).get("businesses", {}):
		if str(record["economy"]["businesses"][bid].get("key", "")) == "depot":
			return bid
	return ""


static func _log(pr: Dictionary, t: int, what: String, id: String, by: String) -> void:
	var l: Array = pr["log"]
	l.append({"t": t, "what": what, "id": id, "by": by})
	if l.size() > 200:
		pr["log"] = l.slice(l.size() - 200)


# --- urbanisation ----------------------------------------------------------------------

## The community grows the settlement: homes when they run out, amenities
## when the settlement reaches their size. One community project at a time;
## only with money in the fund and some building material in store.
static func urbanise(record: Dictionary, data: SettlementData, cfg: Dictionary, day: int, t: int, events: Array) -> void:
	if posmod(day, 3) != 0 or record.get("lifecycle", {}).get("status", "active") != "active":
		return
	var pr: Dictionary = record["property"]
	for id in pr["projects"]:
		if pr["projects"][id]["owner"] == "settlement":
			return
	# no new community buildings on credit: a loan is paid back first
	if int(record.get("economy", {}).get("debt", 0)) > 0:
		return
	var pop := population(record)
	var free := SettlementCore.housing_free(record, data, cfg)
	var want := ""
	var att := float(record.get("core", {}).get("stats", {}).get("attractiveness", 0.5))
	if free <= 1 and att >= 0.3:
		want = "house" if pop < 40 else ("apartment_s" if pop < 60 else ("apartment_m" if pop < 100 else "apartment_l"))
	else:
		var have := {}
		for b in data.buildings:
			have[str(b.get("kind", b.get("type", "")))] = int(have.get(str(b.get("kind", b.get("type", ""))), 0)) + 1
		for step in AMENITIES:
			if pop >= int(step[1]) and int(have.get(step[0], 0)) < int(step[2]):
				want = step[0]
				break
	if want == "":
		return
	var spot := best_spot(record, data, want)
	if spot.is_empty():
		return
	var res := plan(record, data, "settlement", want, int(spot["variant"]), spot["grid"], day, t, true)
	if res["ok"]:
		events.append(SettlementCore._ev(t, "community_builds", "", {"build_kind": want, "project": res["project"]["id"]}))


## [kind, from population, how many]
const AMENITIES := [["cafe", 32, 1], ["park_pond", 36, 1], ["school", 40, 1], ["grocery_store", 44, 1], ["post_office", 46, 1],
	["restaurant", 50, 1], ["library", 55, 1], ["bar", 60, 1], ["police_station", 65, 1], ["hotel", 75, 1], ["cinema", 80, 1],
	["museum", 90, 1], ["restaurant", 100, 2], ["theater", 110, 1], ["hospital", 130, 1]]


## The best free place for a kind: right zone, next to a road, close to the
## centre. The variant follows the settlement's style (wealth, region).
static func best_spot(record: Dictionary, data: SettlementData, k: String) -> Dictionary:
	var spec := kind(k)
	var vs: Array = spec.get("variants", [])
	if vs.is_empty():
		return {}
	var variant := style_variant(record, k)
	var fp := footprint_of(k, variant)
	var occ := occupied(record, data)
	var zone := str(spec.get("zone", "any"))
	var centre := Vector2(data.size) * 0.5
	var best := {}
	var bscore := INF
	for y in range(1, data.size.y - fp.y):
		for x in range(1, data.size.x - fp.x):
			var g := Vector2i(x, y)
			if zone in ["wohnen", "gewerbe"] and zone_of(data, g) != zone:
				continue
			if check_place(record, data, k, variant, g, occ) != "":
				continue
			var road_next := false
			for yy in range(y - 1, y + fp.y + 1):
				for xx in range(x - 1, x + fp.x + 1):
					if data.get_tile(xx, yy) in ["road", "sidewalk"]:
						road_next = true
			var score := Vector2(g).distance_to(centre) + (0.0 if road_next else 4.0)
			if score < bscore:
				bscore = score
				best = {"grid": g, "variant": variant}
	return best


## Settlement identity (docs/SETTLEMENT_IDENTITY.md): which variant a new
## building gets – wealthier places build larger/finer house types, colours
## follow the region's climate, nothing repeats next door.
static func style_variant(record: Dictionary, k: String) -> int:
	var vs: Array = kind(k).get("variants", [])
	if vs.size() <= 1:
		return 0
	var n := int(record.get("property", {}).get("next_id", 1))
	var w := EconomyCore.wealth(record)
	w = 0.5 if w < 0.0 else w
	var lat := absf(float(record.get("position", {}).get("lat", 45.0)))
	var h := SettlementCore.mix("%s#style#%s#%d" % [str(record.get("settlement_id", "")), k, n])
	if k == "house":
		# house types 1..20: richer settlements pick from the larger, more
		# elaborate half; warm (low latitude) places prefer light colours
		var types_lo := 1 if w < 0.55 else 8
		var types_hi := 12 if w < 0.55 else 20
		var t := types_lo + h % (types_hi - types_lo + 1)
		var light := lat < 35.0
		var best := 0
		for i in vs.size():
			if int(vs[i].get("style", 0)) == t:
				best = i
				var nm := str(vs[i]["name"])
				if light == (nm.ends_with("white") or nm.ends_with("yellow") or nm.ends_with("pink")):
					return i
		return best
	if vs[0].has("level"):
		# taller apartment levels where the settlement is larger and richer
		var lv := clampi(1 + int(w * 2.4) + (1 if population(record) > 90 else 0), 1, 3)
		var cands: Array = []
		for i in vs.size():
			if int(vs[i]["level"]) == lv:
				cands.append(i)
		return int(cands[h % cands.size()]) if not cands.is_empty() else 0
	return h % vs.size()


# --- texts ------------------------------------------------------------------------------

static func project_text(pj: Dictionary, viewer_pid := "") -> String:
	var spec: Dictionary = catalog()["road"] if pj["kind"] == "road" else kind(str(pj["kind"]))
	var pct := int(round(100.0 * float(pj["hours_done"]) / maxf(1.0, float(pj["hours_needed"]))))
	var st: String = {"planned": "beantragt – wartet auf die Genehmigung", "site": "Baustelle", "shell": "Rohbau", "finished": "fertig"}.get(str(pj["stage"]), str(pj["stage"]))
	var who: String = "Gemeinde" if pj["owner"] == "settlement" else ("du" if str(pj["owner"]) == "player:" + viewer_pid else "ein:e Bewohner:in")
	return "[b]%s[/b] – %s, %d %%\nBauherr: %s · Material %.0f / %.0f · Arbeitsstunden %.0f / %.0f%s" % [spec.get("label", pj["kind"]), st, pct, who,
		float(pj["materials_used"]), float(pj["materials_needed"]), float(pj["hours_done"]), float(pj["hours_needed"]), "\n[i]Wartet auf Baumaterial.[/i]" if pj.has("waiting_since") else ""]
