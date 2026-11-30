class_name Traffic
extends Node2D
## Road traffic of a settlement (docs/VEHICLES_AND_TRAFFIC.md).
##
## Traffic is a FUNCTION of the settlement state and the local time, like
## the NPCs' presentation: the day's trips are planned deterministically
## (plan()) from what happens in the settlement –
##   * Ortsbus every 30 min (6–22 h) through the bus stop,
##   * the trade post's truck on trading days, the mail van, the refuse
##     truck (Tue/Fri), a police patrol when there is security staff,
##   * fire engine / ambulance after today's fires and accidents,
##   * private cars of households that can afford one (Phase 6 savings):
##     parked at home, out on an errand once a day.
## Every frame each active trip's position is a function of the time.
## Vehicles keep to the right lane and wait for the player on the road.

const DAY := 86400
## Drivable: roads, and the village square on the crossing (shared space).
const ROAD_TILES := ["road", "plaza"]

var scene: Node                       # SettlementScene (record, data, player, offset)
var data: SettlementData
var objects: Node2D                   # y-sorted parent for vehicle nodes
var road := {}                        # Vector2i -> true
var astar := AStarGrid2D.new()
var trips: Array = []
var parked: Dictionary = {}           # household -> Vehicle (when at home)
var _pool: Dictionary = {}            # trip id -> Vehicle
var _day := -1
var _accum := 0.0
var _player_vehicle_cells := {}


func setup(p_scene: Node, p_data: SettlementData, p_objects: Node2D) -> void:
	scene = p_scene
	data = p_data
	objects = p_objects
	road = road_cells(data)
	astar = road_grid(data, road)


## Road cells of the main network (the largest connected part – short
## isolated pieces of road are not driven on).
static func road_cells(d: SettlementData) -> Dictionary:
	var all := {}
	for y in d.size.y:
		for x in d.size.x:
			if d.get_tile(x, y) in ROAD_TILES:
				all[Vector2i(x, y)] = true
	var best := {}
	var seen := {}
	var keys: Array = all.keys()
	keys.sort()
	for start in keys:
		if seen.has(start):
			continue
		var comp := {}
		var stack: Array = [start]
		seen[start] = true
		while not stack.is_empty():
			var c: Vector2i = stack.pop_back()
			comp[c] = true
			for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = c + o
				if all.has(n) and not seen.has(n):
					seen[n] = true
					stack.append(n)
		if comp.size() > best.size():
			best = comp
	return best


static func road_grid(d: SettlementData, cells: Dictionary) -> AStarGrid2D:
	var g := AStarGrid2D.new()
	g.region = Rect2i(0, 0, d.size.x, d.size.y)
	g.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	g.update()
	for y in d.size.y:
		for x in d.size.x:
			g.set_point_solid(Vector2i(x, y), not cells.has(Vector2i(x, y)))
	return g


## Road cells at the edge of the settlement (where traffic comes in).
static func edges(cells: Dictionary, d: SettlementData) -> Array:
	var out: Array = []
	for c in cells:
		var v: Vector2i = c
		var n := 0
		for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if cells.has(v + o):
				n += 1
		if n == 1:
			out.append(v)
	out.sort()
	return out


## The road cell next to a building (its front, else the nearest).
static func road_near(cells: Dictionary, b: Dictionary) -> Vector2i:
	var g: Vector2 = b.get("grid_v", Vector2(b.get("grid", [0, 0])[0], b.get("grid", [0, 0])[1]))
	var fp: Vector2 = b.get("footprint_v", Vector2(2, 2))
	var centre := g + fp * 0.5
	var best := Vector2i(-1, -1)
	var bd := INF
	for c in cells:
		var d := (Vector2(c) + Vector2(0.5, 0.5)).distance_to(centre)
		if d < bd:
			bd = d
			best = c
	return best


## The day's trips: [{id, kind, t0 (s of local day), cells: [[Vector2i...], ...] legs, waits: [s per leg end], lights, household}]
static func plan(record: Dictionary, d: SettlementData, cells: Dictionary, astar_g: AStarGrid2D, day: int, street_items: Array, offset_min := 0) -> Array:
	var cfg: Dictionary = Vehicle.data()["traffic"]
	var sid := str(record.get("settlement_id", ""))
	var es := edges(cells, d)
	if es.size() < 2 or cells.is_empty():
		return []
	var out: Array = []
	var bpos := {}
	for b in d.buildings:
		bpos[str(b["id"])] = road_near(cells, b)
	var far := _far_pair(es)
	var path := func(a: Vector2i, b: Vector2i) -> Array:
		if a == b:
			return [a]
		return Array(astar_g.get_id_path(a, b))
	var wd := posmod(day + 4, 7)
	# Ortsbus through the bus stop
	var stop := Vector2i(-1, -1)
	for it in street_items:
		if str(it.get("kind", "")) == "bus_stop":
			stop = road_near(cells, {"grid_v": it["grid_v"], "footprint_v": Vector2(1, 1)})
	if stop.x >= 0:
		var m := int(cfg["bus_from"]) * 60
		var k := 0
		while m < int(cfg["bus_to"]) * 60:
			var fw := k % 2 == 0
			var a: Vector2i = far[0] if fw else far[1]
			var b: Vector2i = far[1] if fw else far[0]
			out.append({"id": "bus%d" % k, "kind": "bus_yellow" if k % 3 else "bus_orange", "t0": m * 60, "legs": [path.call(a, stop), path.call(stop, b)], "waits": [float(cfg["bus_stop_wait_s"]), 0.0]})
			m += int(cfg["bus_every_min"])
			k += 1
	var tp: Vector2i = bpos.get("bld_trade_post", Vector2i(-1, -1))
	var evs: Array = record.get("core", {}).get("events", [])
	var day_t := SettlementCore.day_start_utc(day, offset_min)
	var today: Array = evs.filter(func(e): return int(e.get("t", 0)) >= day_t)
	# the trade post's truck on trading days (exports/imports), mail, refuse
	if tp.x >= 0 and float(record.get("core", {}).get("coverage", {}).get("handel", 0.0)) > 0.0:
		for i in 2:
			out.append({"id": "trade%d" % i, "kind": "grocery_truck", "t0": (9 * 60 + 10 + i * 330) * 60, "legs": [path.call(far[0], tp), path.call(tp, far[0])], "waits": [50.0, 0.0]})
	var homes: Array = []
	for b in d.buildings:
		if str(b.get("type", "")) == "house":
			homes.append(bpos[str(b["id"])])
	if wd >= 1 and wd <= 6 and not homes.is_empty():
		var legs: Array = []
		var at: Vector2i = far[1]
		var waits: Array = []
		for h in homes.slice(0, 5):
			legs.append(path.call(at, h))
			waits.append(6.0)
			at = h
		legs.append(path.call(at, far[1]))
		waits.append(0.0)
		out.append({"id": "mail", "kind": "mail_van", "t0": (10 * 60 + 15) * 60, "legs": legs, "waits": waits})
	# trade and supply runs (Phase 6): building materials to the depot on
	# working days, fuel to the energy station on Mondays, ice cream on warm
	# afternoons (weekends)
	var dp: Vector2i = bpos.get("bld_depot", Vector2i(-1, -1))
	if dp.x >= 0 and wd >= 1 and wd <= 5:
		out.append({"id": "materials", "kind": "vox_flatbed_truck_dark", "t0": (13 * 60 + 20) * 60, "legs": [path.call(far[1], dp), path.call(dp, far[1])], "waits": [70.0, 0.0]})
	var en: Vector2i = bpos.get("bld_energy", Vector2i(-1, -1))
	if en.x >= 0 and wd == 1:
		out.append({"id": "fuel", "kind": "vox_tanker_light", "t0": (7 * 60 + 40) * 60, "legs": [path.call(far[0], en), path.call(en, far[0])], "waits": [120.0, 0.0]})
	if (wd == 0 or wd == 6) and not homes.is_empty():
		var legs2: Array = []
		var at2: Vector2i = far[0]
		for h in homes:
			legs2.append(path.call(at2, h))
			at2 = h
		legs2.append(path.call(at2, far[0]))
		var w2: Array = []
		for i in legs2.size():
			w2.append(45.0 if i < legs2.size() - 1 else 0.0)
		out.append({"id": "icecream", "kind": "vox_ice_cream_pink", "t0": (15 * 60 + 30) * 60, "legs": legs2, "waits": w2})
	if wd in [2, 5]:
		out.append({"id": "refuse", "kind": "garbage_truck", "t0": (8 * 60 + 20) * 60, "legs": [path.call(far[0], far[1]), path.call(far[1], far[0])], "waits": [20.0, 0.0]})
	# police patrol when somebody works in security
	if SettlementCore.alive_npcs(record).any(func(r): return str(r.get("role", "")) == "security"):
		for i in 2:
			var a2: Vector2i = es[(i * 3) % es.size()]
			var b2: Vector2i = es[(i * 3 + 1 + es.size() / 2) % es.size()]
			out.append({"id": "patrol%d" % i, "kind": "police", "t0": (12 * 60 + i * 540) * 60, "legs": [path.call(a2, b2), path.call(b2, a2)], "waits": [10.0, 0.0]})
	# emergencies of the day
	var em: Vector2i = bpos.get("bld_emergency", far[0])
	var cl: Vector2i = bpos.get("bld_clinic", far[0])
	var n_em := 0
	for e in today:
		var kind := str(e.get("kind", ""))
		var target := str(e.get("data", e).get("building", ""))
		if kind in ["fire", "accident"] and bpos.has(target) and n_em < 3:
			var from: Vector2i = em if kind == "fire" else cl
			out.append({"id": "em%d" % n_em, "kind": "fire_truck" if kind == "fire" else "ambulance", "t0": (11 * 60 + n_em * 75) * 60,
				"legs": [path.call(from, bpos[target]), path.call(bpos[target], from)], "waits": [90.0, 0.0], "lights": true})
			n_em += 1
	# private cars: households that can afford one (Phase 6 savings); parked at
	# home, several errands a day to shops, work and squares (parked there)
	var goals: Array = []
	for b in d.buildings:
		if str(b.get("type", "")) in ["shop", "trade_post", "farm_shop", "town_hall", "clinic", "workshop", "depot"]:
			goals.append(bpos[str(b["id"])])
	if goals.is_empty():
		goals = es
	for car in private_cars(record, d, cells):
		var h: Vector2i = car["home"]
		var hs := SettlementCore.mix("%s#car#%s#%d" % [sid, car["household"], day])
		var n := int(cfg["errands_min"]) + hs % (int(cfg["errands_max"]) - int(cfg["errands_min"]) + 1)
		var span := 14 * 3600 / n
		for i in n:
			var hi := SettlementCore.mix("%s#err#%s#%d#%d" % [sid, car["household"], day, i])
			var start := 7 * 3600 + i * span + hi % maxi(1, span / 2)
			var goal: Vector2i = goals[hi % goals.size()] if hi % 5 != 0 else es[hi % es.size()]
			if goal == h:
				continue
			var wait := float(int(cfg["errand_wait_min"]) * 60 + (hi / 11) % ((int(cfg["errand_wait_max"]) - int(cfg["errand_wait_min"])) * 60))
			out.append({"id": "car_%s_%d" % [car["household"], i], "kind": car["kind"], "t0": start, "legs": [path.call(h, goal), path.call(goal, h)], "waits": [wait, 0.0], "household": car["household"], "home": h, "kerb": true})
	return out


## Households with a car: enough savings (Phase 6) and a deterministic share.
static func private_cars(record: Dictionary, d: SettlementData, cells: Dictionary) -> Array:
	var cfg: Dictionary = Vehicle.data()["traffic"]
	var ec: Dictionary = record.get("economy", {})
	var acc: Dictionary = ec.get("accounts", {})
	var basic := float(ec.get("prices", {}).get("food", 2400)) + float(ec.get("tariffs", {}).get("water", 450)) + float(ec.get("tariffs", {}).get("energy", 650))
	var bids := {}
	for b in d.buildings:
		bids[str(b["id"])] = b
	var out: Array = []
	var names: Array = Vehicle.data()["private_cars"]
	var keys: Array = acc.keys()
	keys.sort()
	for k in keys:
		if not str(k).begins_with("hh:"):
			continue
		var home := str(k).trim_prefix("hh:")
		if not bids.has(home):
			continue
		var members := SettlementCore.alive_npcs(record).filter(func(r): return str(r.get("home_id", "")) == home).size()
		if members == 0:
			continue
		var days := float(acc[k]) / maxf(1.0, basic * members)
		var hs := SettlementCore.mix("%s#hascar#%s" % [str(record.get("settlement_id", "")), home])
		if days >= float(cfg["car_min_savings_days"]) and float(hs % 1000) / 1000.0 < float(cfg["car_share_of_households"]):
			out.append({"household": home, "home": road_near(cells, bids[home]), "kind": names[hs % names.size()]})
	return out


static func _far_pair(es: Array) -> Array:
	var best := [es[0], es[es.size() - 1]]
	var bd := -1.0
	for a in es:
		for b in es:
			var dd := Vector2(a).distance_to(Vector2(b))
			if dd > bd:
				bd = dd
				best = [a, b]
	return best


## World points of a leg on the right-hand lane.
static func lane_points(cells: Array, offset_cells: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in cells.size():
		var c: Vector2i = cells[i]
		var dir := Vector2.ZERO
		if i + 1 < cells.size():
			dir += Vector2(cells[i + 1] - c)
		if i > 0:
			dir += Vector2(c - cells[i - 1])
		var g := Vector2(c) + Vector2(0.5, 0.5)
		if dir.length_squared() > 0.0:
			dir = dir.normalized()
			g += Vector2(-dir.y, dir.x) * offset_cells
		pts.append(Iso.grid_to_world(g))
	return pts


## Where is a trip at second s of the day? {pos, dir, moving, done, started}
static func trip_state(trip: Dictionary, s: float, speed: float, offset_cells: float) -> Dictionary:
	var t := s - float(trip["t0"])
	if t < 0.0:
		return {"started": false}
	var legs: Array = trip["legs"]
	var waits: Array = trip.get("waits", [])
	var last := Vector2.ZERO
	var last_dir := Vector2(1, 1)
	for li in legs.size():
		var pts := lane_points(legs[li], offset_cells)
		if pts.size() < 2:
			continue
		var length := 0.0
		for i in range(1, pts.size()):
			length += pts[i].distance_to(pts[i - 1])
		var dur := length / speed
		if t <= dur:
			var dist := t * speed
			for i in range(1, pts.size()):
				var seg := pts[i].distance_to(pts[i - 1])
				if dist <= seg:
					var dir := (pts[i] - pts[i - 1]).normalized()
					return {"started": true, "pos": pts[i - 1] + dir * dist, "dir": dir, "moving": true, "done": false}
				dist -= seg
		t -= dur
		last = pts[pts.size() - 1]
		last_dir = (pts[pts.size() - 1] - pts[pts.size() - 2]).normalized()
		var w := float(waits[li]) if li < waits.size() else 0.0
		if t <= w:
			# waiting: errands park at the kerb, buses/vans stop in the lane
			var kp := last + Vector2(-last_dir.y, last_dir.x) * (11.0 if bool(trip.get("kerb", false)) else 0.0)
			return {"started": true, "pos": kp, "dir": last_dir, "moving": false, "done": false}
		t -= w
	return {"started": true, "pos": last, "dir": last_dir, "moving": false, "done": true}


func _process(delta: float) -> void:
	_accum += delta
	if scene == null or not is_instance_valid(scene):
		return
	var unix := float(GameClock.get_utc_unix())
	var off: int = scene.sim.offset_min() if scene.sim else 0
	var day := SettlementCore.day_index(int(unix), off)
	if day != _day:
		_day = day
		trips = plan(scene.record, data, road, astar, day, scene.street_items, off)
		_park_all()
	var s := unix - float(SettlementCore.day_start_utc(day, off))
	var cfg: Dictionary = Vehicle.data()["traffic"]
	var lane := float(cfg["lane_offset_cells"])
	var active := 0
	var player_pos: Vector2 = scene.player.global_position if scene.player else Vector2(INF, INF)
	var away := {}
	for trip in trips:
		var id := str(trip["id"])
		var v: Vector2 = Vector2.ZERO
		var spd := float(Vehicle.data()["families"].get(str(Vehicle.data()["kinds"].get(str(trip["kind"]), {}).get("family", "car")), {}).get("speed", 400))
		var stt := trip_state(trip, s - float(trip.get("delay", 0.0)), spd, lane)
		if trip.has("household") and stt.get("started", false) and not stt.get("done", false):
			away[trip["household"]] = true
		if not stt.get("started", false) or stt.get("done", false) or active >= int(cfg["max_moving"]):
			if _pool.has(id):
				_pool[id].queue_free()
				_pool.erase(id)
			continue
		active += 1
		var veh: Vehicle = _pool.get(id)
		if veh == null:
			veh = Vehicle.create(str(trip["kind"]))
			veh.set_lights(bool(trip.get("lights", false)))
			objects.add_child(veh)
			_pool[id] = veh
		# yield to the player standing/walking on the lane ahead
		var ahead: Vector2 = stt["pos"] + Vector2(stt["dir"]) * float(cfg["yield_distance_px"]) * 0.6
		if stt.get("moving", false) and ahead.distance_to(player_pos) < float(cfg["yield_distance_px"]) and not scene.is_driving():
			trip["delay"] = float(trip.get("delay", 0.0)) + delta
			veh.moving = false
			continue
		veh.global_position = stt["pos"]
		veh.set_heading(stt["dir"])
		veh.moving = stt.get("moving", false)
	# parked private cars: shown while the household is at home
	for h in parked:
		(parked[h] as Vehicle).visible = not away.has(h)


func _park_all() -> void:
	for h in parked:
		(parked[h] as Vehicle).queue_free()
	parked.clear()
	var kerb := float(Vehicle.data()["traffic"]["kerb_offset_cells"])
	for car in private_cars(scene.record, data, road):
		var v := Vehicle.create(str(car["kind"]))
		var c: Vector2i = car["home"]
		var along := Vector2(1, 0) if road.has(c + Vector2i(1, 0)) or road.has(c - Vector2i(1, 0)) else Vector2(0, 1)
		var side := Vector2(-along.y, along.x) * kerb
		v.global_position = Iso.grid_to_world(Vector2(c) + Vector2(0.5, 0.5) + side)
		v.set_heading(Iso.grid_to_world(along) - Iso.grid_to_world(Vector2.ZERO))
		objects.add_child(v)
		parked[car["household"]] = v


func vehicle_count() -> int:
	return _pool.size()
