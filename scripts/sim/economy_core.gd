class_name EconomyCore
extends RefCounted
## Phase 6 – Economy (docs/ECONOMY_SYSTEM.md).
##
## A money, price and business layer ON the physical supply of Phase 4: the
## settlement still produces and consumes rations, water and energy exactly
## as before (SettlementCore step 6) – the economy books who produced, who
## consumed, who worked and who pays. Additional goods with a real chain:
##   raw wood/stone (import) -> workshop -> building materials -> repairs
##   raw metal (import)      -> smithy   -> tools -> productivity of farms,
##                                                  workshops and builders
## Rules:
##  * money in integer cents, every payment is a transfer between two
##    accounts (double-entry): the sum over all accounts incl. "world"
##    (everything outside the settlement) never changes;
##  * deterministic (sorted iteration, no randomness) – serverable;
##  * every price change has a cause (days of stock vs. target), logged;
##  * players act through commands of the world authority.
##
## record.economy = {version, accounts{}, businesses{}, prices{}, price_hist{},
##   levy, tariffs{}, player_work{}, inventories{}, stats{}, ledger[]}

const VERSION := 1
const LEDGER_MAX := 200
const COMMUNITY := "settlement"
const MARKET := "market"
const WORLD := "world"

static var _cfg: Dictionary = {}


static func cfg() -> Dictionary:
	if _cfg.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/economy/economy.json"))
		_cfg = d if d is Dictionary else {}
	return _cfg


## Business key of a building: the 'business' field (bakery, grocer, smith,
## farm_shop …) or the operating-model type.
static func business_key(entry_type: String, entry: Dictionary) -> String:
	var b := str(entry.get("business", ""))
	if b != "" and cfg()["businesses"].has(b):
		return b
	return entry_type if cfg()["businesses"].has(entry_type) else ""


static func household_of(r: Dictionary) -> String:
	var h := str(r.get("home_id", ""))
	return "hh:" + (h if h != "" else str(r.get("npc_id", "")))


static func fmt(cents: int) -> String:
	var neg := cents < 0
	var c := absi(cents)
	var whole := str(c / 100)
	var grouped := ""
	while whole.length() > 3:
		grouped = "." + whole.right(3) + grouped
		whole = whole.left(whole.length() - 3)
	return ("−" if neg else "") + whole + grouped + "," + ("%02d" % (c % 100)) + " " + str(cfg()["currency"]["symbol"])


# --- setup ------------------------------------------------------------------

static func ensure(record: Dictionary, data: SettlementData, day: int, cfg_sim: Dictionary = {}) -> Dictionary:
	var c := cfg()
	var ec: Dictionary = record.get("economy", {})
	if int(ec.get("version", 0)) == VERSION:
		_ensure_accounts(record, ec, day, cfg_sim)
		return ec
	var core: Dictionary = record["core"]
	var people: int = maxi(1, SettlementCore.alive_npcs(record).size() + record.get("resident_player_ids", []).size())
	var stocks: Dictionary = core["stocks"]
	if not stocks.has("materials"):
		stocks["materials"] = float(c["founding"]["materials_days"]) * _daily_use(record, "materials")
	if not stocks.has("tools"):
		stocks["tools"] = float(c["founding"]["tools_days"]) * _daily_use(record, "tools")
	ec = {"version": VERSION, "since_day": day, "accounts": {COMMUNITY: int(c["founding"]["treasury"]), MARKET: 0, WORLD: 0},
		"businesses": {}, "prices": {}, "price_hist": {}, "levy": float(c["levy"]["default"]),
		"tariffs": {"water": int(c["goods"]["water"]["base"]), "energy": int(c["goods"]["energy"]["base"])},
		"player_work": {}, "inventories": {}, "stats": {}, "ledger": [], "worries": {}}
	for g in c["goods"]:
		ec["prices"][g] = int(c["goods"][g]["base"])
		ec["price_hist"][g] = []
	record["economy"] = ec
	if data != null:
		for e in data.buildings:
			var key := business_key(str(e["type"]), e)
			if key != "":
				_new_business(ec, str(e["id"]), key, COMMUNITY, day)
	_ensure_accounts(record, ec, day, cfg_sim)
	ec["stats"]["people_at_start"] = people
	return ec


static func _new_business(ec: Dictionary, bid: String, key: String, owner: String, day: int, label := "") -> Dictionary:
	var c := cfg()
	var spec: Dictionary = c["businesses"].get(key, c["player"]["found_kinds"].get(key, {}))
	var b := {"id": bid, "key": key, "kind": str(spec.get("kind", "commercial")), "label": label if label != "" else str(spec.get("label", key)),
		"owner": owner, "status": "open", "level": 1, "wage_policy": "normal", "since_day": day,
		"neg_days": 0, "owed": {}, "unpaid_days": {}, "rev": [], "cost": [], "produced": {}, "hired": []}
	ec["businesses"][bid] = b
	var acc := "biz:" + bid
	if not ec["accounts"].has(acc):
		ec["accounts"][acc] = 0
	if b["kind"] != "public" and owner == COMMUNITY:
		_pay(ec, COMMUNITY, acc, int(c["founding"]["business_cash"]), "Startkapital", day)
	return b


static func _ensure_accounts(record: Dictionary, ec: Dictionary, day: int, cfg_sim: Dictionary) -> void:
	var c := cfg()
	var acc: Dictionary = ec["accounts"]
	var adults_of := {}
	for x in SettlementCore.alive_npcs(record):
		if cfg_sim.is_empty() or not SocialCore.is_child(x, day, cfg_sim):
			adults_of[household_of(x)] = int(adults_of.get(household_of(x), 0)) + 1
	for r in SettlementCore.alive_npcs(record):
		var h := household_of(r)
		if not acc.has(h):
			# a household arriving brings its savings from outside (world)
			acc[h] = 0
			var adults := int(adults_of.get(h, 1))
			_pay(ec, WORLD, h, int(c["households"]["start_cash_per_adult"]) * maxi(1, adults), "Ersparnisse beim Zuzug", day)
	for p in record.get("resident_player_ids", []):
		var pa := "player:" + str(p)
		if not acc.has(pa):
			acc[pa] = 0
			_pay(ec, WORLD, pa, int(c["player"]["start_cash"]), "Startguthaben", day)


static func balance(record: Dictionary, account: String) -> int:
	return int(record.get("economy", {}).get("accounts", {}).get(account, 0))


## Moves money. The world (outside) can always pay; everybody else pays at
## most what they have. Returns the amount actually paid.
static func _pay(ec: Dictionary, from: String, to: String, cents: int, why: String, t: int) -> int:
	if cents <= 0 or from == to:
		return 0
	var acc: Dictionary = ec["accounts"]
	var have := int(acc.get(from, 0))
	var amount := cents if from == WORLD else mini(cents, maxi(0, have))
	if amount <= 0:
		return 0
	acc[from] = have - amount
	acc[to] = int(acc.get(to, 0)) + amount
	if amount >= 5000 or from.begins_with("player:") or to.begins_with("player:"):
		var led: Array = ec["ledger"]
		led.append({"t": t, "from": from, "to": to, "c": amount, "why": why})
		if led.size() > LEDGER_MAX:
			ec["ledger"] = led.slice(led.size() - LEDGER_MAX)
	return amount


static func total_money(record: Dictionary) -> int:
	var s := 0
	for k in record["economy"]["accounts"]:
		s += int(record["economy"]["accounts"][k])
	return s


# --- rules that the physical supply uses ----------------------------------------

## Average daily use of a good: the measured use (moving average) once
## there is one, else an estimate (tools wear with work hours, materials with
## repairs).
static func _daily_use(record: Dictionary, good: String) -> float:
	var ema: Dictionary = record.get("economy", {}).get("stats", {}).get("use_ema", {})
	if ema.has(good) and float(ema[good]) > 0.0:
		return float(ema[good])
	var people: int = maxi(1, SettlementCore.alive_npcs(record).size())
	if good == "tools":
		return float(cfg()["tools"]["wear_per_work_hour"]) * 2.0 * people
	if good == "materials":
		return 0.5 + 0.08 * people
	return 1.0 * people


static func _note_use(ec: Dictionary, good: String, qty: float) -> void:
	var st: Dictionary = ec["stats"]
	if not st.has("use_ema"):
		st["use_ema"] = {}
	var old := float(st["use_ema"].get(good, qty))
	st["use_ema"][good] = snappedf(old + (qty - old) * 0.1, 0.0001)


## Farms, builders and workshops without tools work slower.
static func tool_factor(record: Dictionary) -> float:
	if not record.has("economy"):
		return 1.0
	return float(cfg()["tools"]["productivity_without"]) if bool(record["economy"].get("stats", {}).get("tools_short", false)) else 1.0


## Repairs use building materials: without them only makeshift repairs.
static func use_materials(record: Dictionary, repair: float) -> float:
	if not record.has("economy") or repair <= 0.0:
		return repair
	var st: Dictionary = record["core"]["stocks"]
	var need := repair / float(cfg()["materials"]["per_repair"])
	var have := float(st.get("materials", 0.0))
	if have >= need:
		st["materials"] = snappedf(have - need, 0.001)
		record["economy"]["stats"]["materials_used"] = snappedf(need, 0.001)
		return repair
	st["materials"] = 0.0
	var share := have / need if need > 0.0 else 0.0
	record["economy"]["stats"]["materials_used"] = snappedf(have, 0.001)
	return repair * (share + (1.0 - share) * float(cfg()["materials"]["repair_without"]))


# --- the day ----------------------------------------------------------------------

## Called by SettlementCore.day_step after the physical supply (step 6).
## roster: today's shifts; models/types: operating models and building types;
## supply: {served{good: qty}, prod{good: qty}, hours_by_bid{bid: h}}.
static func day_step(record: Dictionary, data: SettlementData, cfg_sim: Dictionary, day: int, t: int, roster: Dictionary, types: Dictionary, supply: Dictionary, events: Array) -> void:
	var c := cfg()
	var ec := ensure(record, data, day, cfg_sim)
	var core: Dictionary = record["core"]
	var stocks: Dictionary = core["stocks"]
	var models: Dictionary = cfg_sim.get("operating_models", {})
	var biz: Dictionary = ec["businesses"]
	var day_rev := {}
	var day_cost := {}
	var wages_total := 0
	var public_wages := 0
	var hours_by_bid: Dictionary = supply.get("hours_by_bid", {})

	# 1. wages from today's real shifts (incl. substitutes and helpers);
	#    the community levy is withheld; sick employees get sick pay
	var pay_list := {}
	for id in roster.get("shifts", {}):
		var sh: Array = roster["shifts"][id]
		var bid := str(sh[2])
		var hours := float(int(sh[1]) - int(sh[0])) / 3600.0
		pay_list[id] = [bid, hours, "Lohn"]
	var wc: Dictionary = c["wages"]
	for r in SettlementCore.alive_npcs(record):
		var e: Dictionary = r.get("employment", {})
		if e.get("status", "") == "employed" and r["health"]["status"] != "healthy" and not pay_list.has(r["npc_id"]):
			if day - int(r["health"].get("since_day", day)) < int(wc["sick_pay_days"]):
				pay_list[r["npc_id"]] = [str(e.get("workplace_id", "")), float(wc["sick_pay_hours"]) * float(wc["sick_pay_share"]), "Lohnfortzahlung"]
	var ids: Array = pay_list.keys()
	ids.sort()
	for id in ids:
		var r := SettlementCore._npc(record, id)
		var bid: String = pay_list[id][0]
		if r.is_empty() or bid == "":
			continue
		var b: Dictionary = biz.get(bid, {})
		var fn := str(models.get(types.get(bid, ""), {}).get("function", ""))
		var rate := wage_rate(b, fn, r)
		var gross := int(round(rate * float(pay_list[id][1])))
		var payer: String = COMMUNITY if b.is_empty() or b["kind"] == "public" else "biz:" + bid
		_fund(ec, record, payer, b, bid, gross, types, models, t, events)
		var paid := _pay(ec, payer, household_of(r), gross, str(pay_list[id][2]), t)
		var levy := int(round(paid * float(ec["levy"])))
		_pay(ec, household_of(r), COMMUNITY, levy, "Gemeinschaftsabgabe", t)
		wages_total += paid
		if payer == COMMUNITY:
			public_wages += paid
		if not b.is_empty():
			day_cost[bid] = int(day_cost.get(bid, 0)) + paid
			if paid < gross:
				b["owed"][id] = int(b["owed"].get(id, 0)) + gross - paid
				b["unpaid_days"][id] = int(b["unpaid_days"].get(id, 0)) + 1
				if int(b["unpaid_days"][id]) >= int(wc["quit_after_unpaid_days"]) and r["employment"].get("status", "") == "employed":
					r["employment"] = {"workplace_id": "", "status": "unemployed", "warnings": [], "since_day": day, "quit_from": bid}
					r["workplace_id"] = ""
					events.append(SettlementCore._ev(t, "quit_unpaid", id, {"building": bid}))
			else:
				b["unpaid_days"].erase(id)
				var owed := int(b["owed"].get(id, 0))
				if owed > 0:
					var back := _pay(ec, payer, household_of(r), owed, "Nachzahlung", t)
					b["owed"][id] = owed - back
					day_cost[bid] = int(day_cost.get(bid, 0)) + back
					if int(b["owed"][id]) <= 0:
						b["owed"].erase(id)

	# 2. player work and player businesses (hours of the previous day)
	var pw: Dictionary = ec["player_work"].get(str(day - 1), {})
	var player_food := 0.0
	for pid in pw:
		for bid in pw[pid]:
			hours_by_bid[bid] = float(hours_by_bid.get(bid, 0.0)) + float(pw[pid][bid])
			if not biz.get(bid, {}).is_empty() and str(_spec(biz[bid]).get("produces", "")) == "food":
				player_food += float(pw[pid][bid]) * float(cfg_sim.get("supply", {}).get("food_per_shop_hour", 0.2)) * float(c["player"]["food_hour_factor"])
	ec["player_work"].erase(str(day - 2))
	ec["player_work"].erase(str(day - 1))

	# 3. production sold into the community store at wholesale prices
	var tf := tool_factor(record)
	var prod: Dictionary = supply.get("prod", {})
	var food_hours := 0.0
	var food_makers := []
	var bids: Array = biz.keys()
	bids.sort()
	for bid in bids:
		var b: Dictionary = biz[bid]
		if b["status"] == "closed":
			continue
		var spec := _spec(b)
		if str(spec.get("produces", "")) == "food" and float(hours_by_bid.get(bid, 0.0)) > 0.0:
			food_hours += float(hours_by_bid[bid])
			food_makers.append(bid)
	# what players baked/grew yesterday adds to the stores (physically)
	stocks["food"] = snappedf(float(stocks.get("food", 0.0)) + player_food, 0.01)
	var food_made := float(prod.get("food_own", 0.0)) + player_food
	for bid in food_makers:
		var share := float(hours_by_bid[bid]) / food_hours
		_sell_to_store(ec, biz[bid], "food", food_made * share, t, day_rev)
	for bid in bids:
		var b: Dictionary = biz[bid]
		var g := str(_spec(b).get("produces", ""))
		if b["status"] == "closed" or not g in ["materials", "tools"]:
			continue
		var h := float(hours_by_bid.get(bid, 0.0))
		if h <= 0.0:
			continue
		var gs: Dictionary = c["goods"][g]
		var qty := h * float(gs["per_hour"]) * tf * (1.0 + float(c["development"]["level_bonus"]) * (int(b["level"]) - 1))
		var raw := int(round(qty * float(gs["raw_cost"])))
		var got := _pay(ec, "biz:" + bid, WORLD, raw, "Rohstoffe (%s)" % gs["label"], t)
		day_cost[bid] = int(day_cost.get(bid, 0)) + got
		qty *= float(got) / float(raw) if raw > 0 else 1.0
		stocks[g] = snappedf(float(stocks.get(g, 0.0)) + qty, 0.001)
		_sell_to_store(ec, b, g, qty, t, day_rev)

	# 4. imports through the trade post (the physical supply already counts
	#    them as food from trade hours): the store pays the outside price
	var imported := float(prod.get("food_import", 0.0))
	var tp := _first_of(biz, "trade_post")
	if imported > 0.0:
		var ip := int(round(imported * _outside_price(record, "food") * (1.0 + float(c["trade"]["import_markup"]))))
		_ensure_store_cash(ec, ip, t)
		_pay(ec, MARKET, WORLD, ip, "Import Lebensmittel", t)
		if tp != "":
			var fee := int(round(ip * float(c["retail"]["import_fee"])))
			var fp := _pay(ec, MARKET, "biz:" + tp, fee, "Importabwicklung", t)
			day_rev[tp] = int(day_rev.get(tp, 0)) + fp

	# 5. households pay for what they consumed; shops earn the retail margin
	var served: Dictionary = supply.get("served", {})
	var members := {}
	for r in SettlementCore.alive_npcs(record):
		var h := household_of(r)
		members[h] = int(members.get(h, 0)) + 1
	var people := 0
	for h in members:
		people += int(members[h])
	var hh: Array = members.keys()
	hh.sort()
	var retail_hours := {}
	var retail_total := 0.0
	for bid in bids:
		if bool(_spec(biz[bid]).get("retail", false)) and biz[bid]["status"] != "closed" and float(hours_by_bid.get(bid, 0.0)) > 0.0:
			var wgt := minf(float(hours_by_bid[bid]), float(c["retail"]["retail_weight_cap_hours"]))
			retail_hours[bid] = wgt
			retail_total += wgt
	var food_share := float(served.get("food", 0.0)) / maxf(1.0, float(people + record.get("resident_player_ids", []).size()))
	var worries: Dictionary = ec["worries"]
	for h in hh:
		var n := int(members[h])
		var bill_food := int(round(food_share * n * float(ec["prices"]["food"])))
		var bill_util := {}
		for g in ["water", "energy"]:
			var sh2 := float(served.get(g, 0.0)) / maxf(1.0, float(people + record.get("resident_player_ids", []).size()))
			bill_util[g] = int(round(sh2 * n * float(ec["tariffs"][g])))
		var paid_food := _pay(ec, h, MARKET, bill_food, "Lebensmittel", t)
		var short: bool = paid_food < bill_food
		for g in ["water", "energy"]:
			var ub := _first_of(biz, "water_works" if g == "water" else "energy_station")
			var to: String = "biz:" + ub if ub != "" else COMMUNITY
			var pu := _pay(ec, h, to, int(bill_util[g]), "Tarif " + str(c["goods"][g]["label"]), t)
			if ub != "":
				day_rev[ub] = int(day_rev.get(ub, 0)) + pu
			short = short or pu < int(bill_util[g])
		# everyday needs and small pleasures from savings above a buffer
		var basic := bill_food + int(bill_util["water"]) + int(bill_util["energy"])
		var spare := int(ec["accounts"].get(h, 0)) - basic * int(c["households"]["buffer_days"])
		if spare > 0 and retail_total > 0.0:
			var spend := int(spare * float(c["households"]["spend_propensity"]))
			for bid in retail_hours:
				var part := int(spend * float(retail_hours[bid]) / retail_total)
				var got := _pay(ec, h, "biz:" + bid, part, "Einkauf", t)
				day_rev[bid] = int(day_rev.get(bid, 0)) + got
		# basic support: nobody goes without food because of money
		var bal := int(ec["accounts"].get(h, 0))
		if short or bal <= int(c["households"]["support_floor"]):
			var gap := maxi(0, basic - bal)
			if short and gap > 0:
				_pay(ec, COMMUNITY, h, gap, "Grundsicherung", t)
			worries[h] = int(worries.get(h, 0)) + 1
		else:
			worries.erase(h)
	# retail margin of the food sold
	var food_rev := int(round(float(served.get("food", 0.0)) * float(ec["prices"]["food"])))
	if retail_total > 0.0:
		var margin := int(food_rev * float(c["retail"]["margin"]))
		for bid in retail_hours:
			var m := _pay(ec, MARKET, "biz:" + bid, int(margin * float(retail_hours[bid]) / retail_total), "Ladenmarge", t)
			day_rev[bid] = int(day_rev.get(bid, 0)) + m

	# 6. tools wear with work; materials are bought for repairs (community)
	var wear_by := {}
	var wear := 0.0
	for id in roster.get("shifts", {}):
		var sh: Array = roster["shifts"][id]
		if str(models.get(types.get(sh[2], ""), {}).get("function", "")) in c["tools"]["users"]:
			var w := float(int(sh[1]) - int(sh[0])) / 3600.0 * float(c["tools"]["wear_per_work_hour"])
			wear_by[str(sh[2])] = float(wear_by.get(str(sh[2]), 0.0)) + w
			wear += w
	var tools_before := float(stocks.get("tools", 0.0))
	var avail := minf(1.0, tools_before / wear) if wear > 0.0 else 1.0
	stocks["tools"] = snappedf(maxf(0.0, tools_before - wear), 0.001)
	_note_use(ec, "tools", wear)
	var wb: Array = wear_by.keys()
	wb.sort()
	for bid in wb:
		var b: Dictionary = biz.get(bid, {})
		var payer: String = COMMUNITY if b.is_empty() or b["kind"] == "public" else "biz:" + bid
		var got := _pay(ec, payer, MARKET, int(round(float(wear_by[bid]) * avail * float(ec["prices"]["tools"]))), "Werkzeugverschleiß", t)
		if not b.is_empty() and b["kind"] != "public":
			day_cost[bid] = int(day_cost.get(bid, 0)) + got
	ec["stats"]["tools_short"] = float(stocks["tools"]) <= 0.0
	var used := float(ec["stats"].get("materials_used", 0.0))
	_note_use(ec, "materials", used)
	_pay(ec, COMMUNITY, MARKET, int(round(used * float(ec["prices"]["materials"]))), "Baumaterial für Reparaturen", t)
	ec["stats"]["materials_used"] = 0.0

	# 7. exports of surpluses (trade post staffed)
	if tp != "" and float(hours_by_bid.get(tp, 0.0)) > 0.0:
		for g in ["food", "materials", "tools"]:
			var use := _use_per_day(record, g, served)
			var days := float(stocks.get(g, 0.0)) / maxf(0.001, use)
			var above := float(c["trade"]["export_above_days"])
			if days > above:
				var qty := minf((days - above) * use, float(hours_by_bid[tp]) * float(c["trade"]["export_per_trade_hour"]))
				stocks[g] = snappedf(float(stocks[g]) - qty, 0.001)
				var earn := int(round(qty * _outside_price(record, g) * float(c["trade"]["export_factor"])))
				_pay(ec, WORLD, MARKET, earn, "Export " + str(c["goods"][g]["label"]), t)
				var fee2 := _pay(ec, MARKET, "biz:" + tp, int(earn * float(c["retail"]["export_fee"])), "Exportabwicklung", t)
				day_rev[tp] = int(day_rev.get(tp, 0)) + fee2
				events.append(SettlementCore._ev(t, "export", "", {"good": g, "qty": snappedf(qty, 0.1)}))

	# 8. the community store hands its surplus to the community fund
	var store := int(ec["accounts"].get(MARKET, 0))
	var keep := int(round(_use_per_day(record, "food", served) * float(ec["prices"]["food"]) * 5.0))
	if store > keep:
		_pay(ec, MARKET, COMMUNITY, store - keep, "Überschuss Gemeindelager", t)

	# 8b. the community repays what it had to borrow
	var debt := int(ec.get("debt", 0))
	var reserve := public_wages * int(c["community"]["reserve_days"])
	if debt > 0 and int(ec["accounts"][COMMUNITY]) > reserve:
		var back := _pay(ec, COMMUNITY, WORLD, mini(debt, int(ec["accounts"][COMMUNITY]) - reserve), "Tilgung Gemeindekredit", t)
		ec["debt"] = debt - back
		if int(ec["debt"]) <= 0:
			events.append(SettlementCore._ev(t, "community_debt_repaid", ""))

	# 9. prices follow scarcity (days of stock vs. target), max ±5 % a day
	for g in ["food", "materials", "tools"]:
		var gs: Dictionary = c["goods"][g]
		var use := _use_per_day(record, g, served)
		var days := float(stocks.get(g, 0.0)) / maxf(0.001, use)
		var pc: Dictionary = c["price"]
		var f := clampf(pow(float(gs["target_days"]) / maxf(0.5, days), float(pc["elasticity"])), float(pc["min_factor"]), float(pc["max_factor"]))
		var target := float(gs["base"]) * f
		var old := float(ec["prices"][g])
		var step := clampf(target - old, -old * float(pc["max_change_per_day"]), old * float(pc["max_change_per_day"]))
		var newp := int(round(old + step))
		ec["prices"][g] = newp
		var hist: Array = ec["price_hist"][g]
		hist.append(newp)
		if hist.size() > int(pc["history_days"]):
			ec["price_hist"][g] = hist.slice(hist.size() - int(pc["history_days"]))
		var week_ago := int(hist[maxi(0, hist.size() - 8)])
		if hist.size() >= 8 and absf(float(newp - week_ago)) / float(week_ago) >= float(pc["report_change"]) and int(ec.get("price_reported", {}).get(g, -99)) < day - 7:
			var why := "knapp" if newp > week_ago else "reichlich vorhanden"
			events.append(SettlementCore._ev(t, "price_change", "", {"good": g, "from": week_ago, "to": newp, "cause": why, "days": snappedf(days, 0.1)}))
			if not ec.has("price_reported"):
				ec["price_reported"] = {}
			ec["price_reported"][g] = day

	# 10. books, trouble, closing and growth of businesses
	var dev: Dictionary = c["development"]
	for bid in bids:
		var b: Dictionary = biz[bid]
		if b["kind"] == "public":
			continue
		b["rev"].append(int(day_rev.get(bid, 0)))
		b["cost"].append(int(day_cost.get(bid, 0)))
		if b["rev"].size() > 28:
			b["rev"] = b["rev"].slice(b["rev"].size() - 28)
			b["cost"] = b["cost"].slice(b["cost"].size() - 28)
		var cash := int(ec["accounts"].get("biz:" + bid, 0))
		var in_debt: bool = not b["owed"].is_empty() or cash <= 0
		b["neg_days"] = int(b["neg_days"]) + 1 if in_debt else 0
		if b["status"] == "open" and int(b["neg_days"]) >= int(dev["trouble_days"]):
			b["status"] = "trouble"
			events.append(SettlementCore._ev(t, "business_trouble", "", {"building": bid}))
		elif b["status"] == "trouble" and int(b["neg_days"]) == 0:
			b["status"] = "open"
			events.append(SettlementCore._ev(t, "business_recovered", "", {"building": bid}))
		if b["status"] == "trouble" and b["owner"] == COMMUNITY:
			# the community stands behind its own businesses while it can
			var need := 0
			for k in b["owed"]:
				need += int(b["owed"][k])
			var weekly := 0
			for x in b["cost"].slice(maxi(0, b["cost"].size() - 7)):
				weekly += int(x)
			_pay(ec, COMMUNITY, "biz:" + bid, need + weekly, "Stützung durch die Gemeinde", t)
		elif b["status"] == "trouble" and int(b["neg_days"]) >= int(dev["close_days"]):
			b["status"] = "closed"
			events.append(SettlementCore._ev(t, "business_closed", "", {"building": bid}))
		# growth: steady profit and enough cash -> a bigger workshop/shop
		var profit := 0
		for k in b["rev"].size():
			profit += int(b["rev"][k]) - int(b["cost"][k])
		var avg_cost := 0
		for x in b["cost"]:
			avg_cost += int(x)
		avg_cost = avg_cost / maxi(1, b["cost"].size())
		if b["status"] == "open" and int(b["level"]) < int(dev["max_level"]) and b["rev"].size() >= 28 and profit > 0 \
				and cash > avg_cost * int(dev["expand_cash_days"]) + int(dev["expand_cost"]) and float(stocks.get("materials", 0.0)) >= float(dev["expand_materials"]):
			_pay(ec, "biz:" + bid, MARKET, int(dev["expand_cost"]), "Ausbau", t)
			stocks["materials"] = float(stocks["materials"]) - float(dev["expand_materials"])
			b["level"] = int(b["level"]) + 1
			events.append(SettlementCore._ev(t, "business_expanded", "", {"building": bid, "level": b["level"]}))
		# community businesses pass large surpluses to the community fund
		if b["owner"] == COMMUNITY and cash > avg_cost * 60 + 200000:
			_pay(ec, "biz:" + bid, COMMUNITY, cash - avg_cost * 60 - 200000, "Gewinnabführung", t)

	# 11. statistics (wealth index for interiors, mood, attraction)
	var sum_hh := 0
	for h in hh:
		sum_hh += int(ec["accounts"].get(h, 0))
	var basic_day := int(round(float(ec["prices"]["food"]) + float(ec["tariffs"]["water"]) + float(ec["tariffs"]["energy"])))
	var st: Dictionary = ec["stats"]
	st["wages_day"] = wages_total
	st["avg_savings_days"] = snappedf(float(sum_hh) / maxf(1.0, float(people)) / maxf(1.0, float(basic_day)), 0.1)
	st["worried_households"] = worries.size()
	st["day"] = day
	var hist2: Array = ec.get("history", [])
	if posmod(day, 7) == 0:
		hist2.append({"day": day, "treasury": int(ec["accounts"][COMMUNITY]), "food": int(ec["prices"]["food"]), "savings_days": st["avg_savings_days"], "wages": wages_total})
		if hist2.size() > 104:
			hist2 = hist2.slice(hist2.size() - 104)
		ec["history"] = hist2


## Makes sure a payer can pay `need`: community businesses are topped up by
## the community fund; the community borrows from outside for public wages
## and critical supply (water, energy) when its fund is empty.
static func _fund(ec: Dictionary, record: Dictionary, payer: String, b: Dictionary, bid: String, need: int, types: Dictionary, models: Dictionary, t: int, events: Array) -> void:
	var have := int(ec["accounts"].get(payer, 0))
	if have >= need:
		return
	var critical: bool = b.is_empty() or b["kind"] == "public" or bool(models.get(types.get(bid, ""), {}).get("critical", false))
	if payer != COMMUNITY:
		if b.is_empty() or b["owner"] != COMMUNITY:
			return
		var top := need - have
		if int(ec["accounts"][COMMUNITY]) < top and critical:
			_borrow(ec, top - int(ec["accounts"][COMMUNITY]), t, events)
		_pay(ec, COMMUNITY, payer, top, "Stützung durch die Gemeinde", t)
		return
	if critical:
		_borrow(ec, need - have, t, events)


static func _borrow(ec: Dictionary, cents: int, t: int, events: Array) -> void:
	if cents <= 0:
		return
	if int(ec.get("debt", 0)) == 0:
		events.append(SettlementCore._ev(t, "community_loan", "", {}))
	_pay(ec, WORLD, COMMUNITY, cents, "Gemeindekredit", t)
	ec["debt"] = int(ec.get("debt", 0)) + cents


static func _spec(b: Dictionary) -> Dictionary:
	var c := cfg()
	return c["businesses"].get(b["key"], c["player"]["found_kinds"].get(b["key"], {}))


static func _first_of(biz: Dictionary, key: String) -> String:
	var ks: Array = biz.keys()
	ks.sort()
	for k in ks:
		if biz[k]["key"] == key and biz[k]["status"] != "closed":
			return k
	return ""


static func _use_per_day(record: Dictionary, g: String, served: Dictionary) -> float:
	if g == "food":
		return maxf(1.0, float(served.get("food", 0.0)))
	return maxf(0.05, _daily_use(record, g))


## Price outside the settlement: base, cheaper where the region is rich in it.
static func _outside_price(record: Dictionary, g: String) -> float:
	var c := cfg()
	var key: String = {"food": "food", "materials": "materials", "tools": "materials"}.get(g, "")
	var rich := float(record.get("region_factors", {}).get(key, 1.0)) if key != "" else 1.0
	var w := float(c["trade"]["region_price_weight"])
	return float(c["goods"][g]["base"]) * clampf(1.0 + w * (1.0 - rich), 0.6, 1.6)


static func _ensure_store_cash(ec: Dictionary, need: int, t: int) -> void:
	var have := int(ec["accounts"].get(MARKET, 0))
	if have < need:
		_pay(ec, COMMUNITY, MARKET, need - have, "Vorschuss Gemeindelager", t)


static func _sell_to_store(ec: Dictionary, b: Dictionary, g: String, qty: float, t: int, day_rev: Dictionary) -> void:
	if qty <= 0.0:
		return
	var price := float(ec["prices"][g]) * float(cfg()["goods"][g]["wholesale"])
	var amount := int(round(qty * price))
	_ensure_store_cash(ec, amount, t)
	var got := _pay(ec, MARKET, "biz:" + str(b["id"]), amount, "Verkauf " + str(cfg()["goods"][g]["label"]), t)
	day_rev[b["id"]] = int(day_rev.get(b["id"], 0)) + got
	b["produced"][g] = snappedf(float(b["produced"].get(g, 0.0)) + qty, 0.01)


## Hourly wage of a person at a business: function, skill, wage policy.
static func wage_rate(b: Dictionary, fn: String, r: Dictionary) -> float:
	var wc: Dictionary = cfg()["wages"]
	var skill := float(r.get("profession", {}).get("skill", 0.0))
	var pol := float(wc["policy"].get(str(b.get("wage_policy", "normal")), 1.0))
	return float(wc["base_per_hour"]) * float(wc["by_function"].get(fn, 0.9)) * (1.0 + float(wc["skill_bonus"]) * skill) * pol


## Wealth of the settlement 0..1 (interiors, attractiveness): savings in days
## of basic needs, 0 days -> 0.15, 60+ days -> 0.95.
static func wealth(record: Dictionary) -> float:
	if not record.has("economy"):
		return -1.0
	var d := float(record["economy"].get("stats", {}).get("avg_savings_days", 30.0))
	return clampf(0.15 + d / 75.0, 0.15, 0.95)


static func worried(record: Dictionary, r: Dictionary) -> bool:
	return int(record.get("economy", {}).get("worries", {}).get(household_of(r), 0)) >= int(cfg()["households"]["worry_days"])


# --- player commands (called by the world authority) ---------------------------------

static func player_account(pid: String) -> String:
	return "player:" + pid


## Buy an item at a business. Returns {ok, reason, item, price}.
static func buy(record: Dictionary, pid: String, bid: String, item: String, t: int) -> Dictionary:
	var c := cfg()
	var ec: Dictionary = record.get("economy", {})
	var it: Dictionary = c["items"].get(item, {})
	var b: Dictionary = ec.get("businesses", {}).get(bid, {})
	if it.is_empty() or b.is_empty():
		return {"ok": false, "reason": "Das gibt es hier nicht."}
	if b["status"] == "closed":
		return {"ok": false, "reason": "Geschlossen."}
	if not b["key"] in it["seller"]:
		return {"ok": false, "reason": "Das wird hier nicht verkauft."}
	var price := item_price(record, item)
	var st: Dictionary = record["core"]["stocks"]
	for g in it.get("consumes", {}):
		if float(st.get(g, 0.0)) < float(it["consumes"][g]):
			return {"ok": false, "reason": "Zurzeit nicht vorrätig (%s fehlt)." % c["goods"][g]["label"]}
	var acc := player_account(pid)
	if int(ec["accounts"].get(acc, 0)) < price:
		return {"ok": false, "reason": "Nicht genug Geld (%s nötig)." % fmt(price)}
	for g in it.get("consumes", {}):
		st[g] = float(st[g]) - float(it["consumes"][g])
	_pay(ec, acc, "biz:" + bid, price, "Kauf: " + str(it["label"]), t)
	var b_rev: Array = b["rev"]
	if not b_rev.is_empty():
		b_rev[b_rev.size() - 1] = int(b_rev[b_rev.size() - 1]) + price
	var inv: Dictionary = ec["inventories"].get(acc, {})
	inv[item] = int(inv.get(item, 0)) + 1
	ec["inventories"][acc] = inv
	return {"ok": true, "item": item, "price": price}


static func item_price(record: Dictionary, item: String) -> int:
	var c := cfg()
	var it: Dictionary = c["items"].get(item, {})
	var p := float(it.get("price", 0))
	# goods made of tools follow the tool price
	if it.get("consumes", {}).has("tools"):
		p *= 0.6 + 0.4 * float(record["economy"]["prices"]["tools"]) / float(c["goods"]["tools"]["base"])
	return int(round(p))


static func inventory(record: Dictionary, pid: String) -> Dictionary:
	return record.get("economy", {}).get("inventories", {}).get(player_account(pid), {})


static func take_item(record: Dictionary, pid: String, item: String) -> bool:
	var inv := inventory(record, pid)
	if int(inv.get(item, 0)) <= 0:
		return false
	inv[item] = int(inv[item]) - 1
	if int(inv[item]) <= 0:
		inv.erase(item)
	return true


## A shift of work by the player: paid now, the hours count tomorrow in the
## business's production/coverage. Returns {ok, reason, pay, hours}.
static func work_shift(record: Dictionary, pid: String, bid: String, day: int, t: int, cfg_sim: Dictionary, types: Dictionary) -> Dictionary:
	var c := cfg()
	var ec: Dictionary = record.get("economy", {})
	var b: Dictionary = ec.get("businesses", {}).get(bid, {})
	if b.is_empty() or b["status"] == "closed":
		return {"ok": false, "reason": "Hier kann man nicht arbeiten."}
	var pw: Dictionary = ec["player_work"].get(str(day), {})
	var mine: Dictionary = pw.get(pid, {})
	var done := 0.0
	for k in mine:
		done += float(mine[k])
	var hours := minf(float(c["player"]["shift_hours"]), float(c["player"]["max_hours_per_day"]) - done)
	if hours <= 0.0:
		return {"ok": false, "reason": "Für heute hast du genug gearbeitet."}
	var fn := str(cfg_sim.get("operating_models", {}).get(types.get(bid, ""), {}).get("function", "laden"))
	var own: bool = b["owner"] == player_account(pid)
	var payer: String = COMMUNITY if b["kind"] == "public" else "biz:" + bid
	var gross := 0 if own else int(round(wage_rate(b, fn, {"profession": {"skill": 0.2}}) * hours))
	var paid := _pay(ec, payer, player_account(pid), gross, "Lohn (Schicht)", t)
	if not own and paid < gross:
		return {"ok": false, "reason": "Der Betrieb kann gerade keinen Lohn zahlen."}
	_pay(ec, player_account(pid), COMMUNITY, int(round(paid * float(ec["levy"]))), "Gemeinschaftsabgabe", t)
	mine[bid] = float(mine.get(bid, 0.0)) + hours
	pw[pid] = mine
	ec["player_work"][str(day)] = pw
	return {"ok": true, "pay": paid, "hours": hours}


## A player founds a small business in their own home.
static func found_business(record: Dictionary, pid: String, bid: String, kind: String, day: int, t: int) -> Dictionary:
	var c := cfg()
	var ec: Dictionary = record.get("economy", {})
	if not c["player"]["found_kinds"].has(kind):
		return {"ok": false, "reason": "Unbekannte Betriebsart."}
	if ec["businesses"].has(bid) and ec["businesses"][bid]["status"] != "closed":
		return {"ok": false, "reason": "Hier gibt es schon einen Betrieb."}
	for k in ec["businesses"]:
		if ec["businesses"][k]["owner"] == player_account(pid) and ec["businesses"][k]["status"] != "closed":
			return {"ok": false, "reason": "Du führst schon einen Betrieb."}
	var cost := int(c["player"]["found_cost"])
	if int(ec["accounts"].get(player_account(pid), 0)) < cost:
		return {"ok": false, "reason": "Startkapital fehlt (%s nötig)." % fmt(cost)}
	var b := _new_business(ec, bid, kind, player_account(pid), day, str(c["player"]["found_kinds"][kind]["label"]))
	b["kind"] = "commercial"
	_pay(ec, player_account(pid), "biz:" + bid, cost, "Startkapital eigener Betrieb", t)
	return {"ok": true, "business": b}


static func set_policy(record: Dictionary, pid: String, bid: String, key: String, value: String, is_admin: bool) -> Dictionary:
	var ec: Dictionary = record.get("economy", {})
	if key == "levy" or key.begins_with("tariff_"):
		if not is_admin:
			return {"ok": false, "reason": "Nur die Verwaltung."}
		var v := float(value)
		if key == "levy":
			ec["levy"] = clampf(v, float(cfg()["levy"]["min"]), float(cfg()["levy"]["max"]))
		else:
			var g := key.trim_prefix("tariff_")
			if not ec["tariffs"].has(g):
				return {"ok": false, "reason": "Unbekannter Tarif."}
			var base := float(cfg()["goods"][g]["base"])
			ec["tariffs"][g] = int(round(clampf(v, base * 0.5, base * 2.0)))
		return {"ok": true}
	var b: Dictionary = ec.get("businesses", {}).get(bid, {})
	if b.is_empty():
		return {"ok": false, "reason": "Kein Betrieb."}
	if not (b["owner"] == player_account(pid) or (b["owner"] == COMMUNITY and is_admin)):
		return {"ok": false, "reason": "Nur wer den Betrieb führt."}
	if key == "wage_policy" and value in cfg()["wages"]["policy"]:
		b["wage_policy"] = value
		return {"ok": true}
	if key == "status" and value in ["open", "closed"] and b["owner"] == player_account(pid):
		b["status"] = value
		return {"ok": true}
	return {"ok": false, "reason": "Ungültige Einstellung."}


## Owner advertises (1) or withdraws (0) a position; the administration
## fills it from the people looking for work (SettlementCore._vacancy).
static func set_positions(record: Dictionary, pid: String, bid: String, n: int, day: int, events: Array, t: int) -> Dictionary:
	var b: Dictionary = record.get("economy", {}).get("businesses", {}).get(bid, {})
	if b.is_empty() or b["owner"] != player_account(pid):
		return {"ok": false, "reason": "Nur im eigenen Betrieb."}
	b["positions"] = clampi(n, 0, int(cfg()["player"]["max_positions"]))
	var staff := SettlementCore.staff_of(record, bid)
	while staff.size() > int(b["positions"]):
		var r: Dictionary = staff.pop_back()
		r["employment"] = {"workplace_id": "", "status": "unemployed", "warnings": [], "since_day": day, "released_from": bid}
		r["workplace_id"] = ""
		events.append(SettlementCore._ev(t, "released", r["npc_id"], {"building": bid}))
	return {"ok": true, "positions": b["positions"]}


static func withdraw(record: Dictionary, pid: String, bid: String, cents: int, t: int) -> Dictionary:
	var ec: Dictionary = record.get("economy", {})
	var b: Dictionary = ec.get("businesses", {}).get(bid, {})
	if b.is_empty() or b["owner"] != player_account(pid):
		return {"ok": false, "reason": "Nur aus dem eigenen Betrieb."}
	var got := _pay(ec, "biz:" + bid, player_account(pid), cents, "Entnahme", t)
	return {"ok": got > 0, "reason": "Keine Mittel." if got <= 0 else "", "amount": got}


# --- texts ---------------------------------------------------------------------------

static func business_card(record: Dictionary, bid: String, viewer_pid := "") -> String:
	var ec: Dictionary = record.get("economy", {})
	var b: Dictionary = ec.get("businesses", {}).get(bid, {})
	if b.is_empty():
		return ""
	var c := cfg()
	var lines: Array = []
	var owner: String = "Gemeinde" if b["owner"] == COMMUNITY else ("dein Betrieb" if b["owner"] == player_account(viewer_pid) else "privat")
	var st: String = {"open": "geöffnet", "trouble": "in Schwierigkeiten", "closed": "geschlossen"}.get(b["status"], b["status"])
	lines.append("[b]Betrieb:[/b] %s · %s · %s · Stufe %d" % [b["label"], owner, st, int(b["level"])])
	if b["kind"] == "public":
		lines.append("Öffentliche Einrichtung – Löhne aus der Gemeindekasse.")
		return "\n".join(lines)
	var spec := _spec(b)
	if b["kind"] == "utility":
		var g := str(spec.get("good", ""))
		lines.append("Tarif: %s je %s" % [fmt(int(ec["tariffs"].get(g, 0))), c["goods"][g]["unit"]])
	if spec.has("produces"):
		var g2 := str(spec["produces"])
		lines.append("Stellt her: %s · Marktpreis %s" % [c["goods"][g2]["label"], fmt(int(ec["prices"][g2]))])
	var rev := 0
	var cost := 0
	var n := mini(7, b["rev"].size())
	for k in range(b["rev"].size() - n, b["rev"].size()):
		rev += int(b["rev"][k])
		cost += int(b["cost"][k])
	lines.append("Letzte 7 Tage: Umsatz %s, Kosten %s, Ergebnis %s" % [fmt(rev), fmt(cost), fmt(rev - cost)])
	lines.append("Kasse: %s · Lohnniveau: %s" % [fmt(int(ec["accounts"].get("biz:" + bid, 0))), {"low": "niedrig", "normal": "normal", "high": "hoch"}.get(b["wage_policy"], "normal")])
	var staff := SettlementCore.staff_of(record, bid).size()
	if str(b["owner"]).begins_with("player:"):
		lines.append("Beschäftigte: %d · ausgeschriebene Stellen: %d" % [staff, int(b.get("positions", 0))])
	else:
		lines.append("Beschäftigte: %d" % staff)
	var items: Array = []
	for k in c["items"]:
		if not str(k).begins_with("_") and b["key"] in c["items"][k]["seller"]:
			items.append("%s %s" % [c["items"][k]["label"], fmt(item_price(record, k))])
	if not items.is_empty():
		lines.append("Angebot: " + ", ".join(PackedStringArray(items)))
	return "\n".join(lines)


static func summary(record: Dictionary) -> String:
	var ec: Dictionary = record.get("economy", {})
	if ec.is_empty():
		return ""
	var c := cfg()
	var st: Dictionary = record["core"]["stocks"]
	var lines: Array = ["[b]Wirtschaft[/b]"]
	lines.append("Gemeindekasse: %s · Abgabe %d %% der Löhne" % [fmt(int(ec["accounts"].get(COMMUNITY, 0))), int(round(float(ec["levy"]) * 100.0))])
	var pr: Array = []
	for g in ["food", "materials", "tools"]:
		pr.append("%s %s" % [c["goods"][g]["label"], fmt(int(ec["prices"][g]))])
	lines.append("Preise: " + ", ".join(PackedStringArray(pr)))
	lines.append("Lager: Baumaterial %.0f, Werkzeug %.0f · Tarife Wasser %s, Energie %s" % [float(st.get("materials", 0.0)), float(st.get("tools", 0.0)), fmt(int(ec["tariffs"]["water"])), fmt(int(ec["tariffs"]["energy"]))])
	lines.append("Ersparnisse im Schnitt: %.0f Tage Grundbedarf · Haushalte mit Geldsorgen: %d" % [float(ec["stats"].get("avg_savings_days", 0.0)), int(ec["stats"].get("worried_households", 0))])
	return "\n".join(lines)
