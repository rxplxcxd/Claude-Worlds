class_name DecorPlanner
extends RefCounted
## Decoration of the settlement (docs/SETTLEMENT_IDENTITY.md): when a
## building is finished, its free surroundings get matching Penzilla details
## – deterministic, decided once and stored with the building:
##   homes        a small garden next door: shrubs, plants and a hedge, a
##                picket fence (wealthy) or a simple fence (modest)
##   cafés/bars   tables with parasols in front
##   shops        planters and a waste bin
##   parks        benches (NPC leisure spots) and a waste bin
##   schools      a swing set
##   public       a sculpture once the settlement is larger and richer
## Decorations never take a cell next to a road junction and never block a
## door: they use free grass cells around the building.

const RULES := {
	"house": ["garden"], "apartment": ["garden", "bins"],
	"gastro": ["terrace"], "shop": ["planters"], "stand": ["planters"],
	"park": ["benches"], "garden": [], "school": ["playground", "planters"],
	"library": ["planters", "art"], "museum": ["art"], "theater": ["art", "planters"],
	"post_office": ["planters"], "police_station": ["bins"], "hospital": ["planters", "bins"], "cinema": ["planters"],
	"carpark": [], "workshop": ["bins"],
	# the founding buildings (dressed once when Phase 7 arrives in a settlement)
	"player_home": ["garden"], "town_hall": ["planters", "art"], "clinic": ["planters"], "trade_post": ["bins"],
}


## Decoration props for a finished building (grid positions in cells).
static func decor_for(record: Dictionary, data: SettlementData, e: Dictionary) -> Array:
	var out: Array = []
	var rules: Array = RULES.get(str(e.get("type", "")), [])
	if rules.is_empty():
		return out
	var occ := PropertyCore.occupied(record, data)
	var g := Vector2i(int(e["grid"][0]), int(e["grid"][1]))
	var fp := Vector2i(int(e["footprint"][0]), int(e["footprint"][1]))
	var free: Array = []
	# ring of neighbour cells, front (larger x+y) first – what one sees
	for y in range(g.y - 1, g.y + fp.y + 1):
		for x in range(g.x - 1, g.x + fp.x + 1):
			var c := Vector2i(x, y)
			if x >= g.x and x < g.x + fp.x and y >= g.y and y < g.y + fp.y:
				continue
			if x < 1 or y < 1 or x >= data.size.x - 1 or y >= data.size.y - 1:
				continue
			if occ.has(c) or data.get_tile(x, y) != "grass":
				continue
			free.append(c)
	free.sort_custom(func(a, b): return (a.x + a.y) > (b.x + b.y) or ((a.x + a.y) == (b.x + b.y) and a.x < b.x))
	var w := EconomyCore.wealth(record)
	w = 0.5 if w < 0.0 else w
	var h := SettlementCore.mix("%s#decor#%s" % [str(record.get("settlement_id", "")), str(e["id"])])
	var bid := str(e["id"])
	for rule in rules:
		if free.is_empty():
			break
		var c: Vector2i = free.pop_front()
		var base := Vector2(c)
		match rule:
			"garden":
				var fence := "picket" if w >= 0.62 else ("hedge" if w >= 0.38 else "fence")
				# the fence runs along the garden's outer edge, parallel to the house side
				var along_y := c.x != g.x - 1 and c.x != g.x + fp.x
				out.append(_p("bushes", base + Vector2(0.35, 0.4), h, bid))
				out.append(_p("planter", base + Vector2(0.7, 0.65), h / 3, bid))
				out.append(_p(fence, base + (Vector2(0.5, 0.95) if along_y else Vector2(0.95, 0.5)), h / 7, bid, not along_y))
			"bins":
				out.append(_p("trash_large", base + Vector2(0.5, 0.5), h, bid))
			"terrace":
				out.append(_p("table_set", base + Vector2(0.45, 0.45), h, bid))
				out.append(_p("parasol", base + Vector2(0.45, 0.42), h, bid))
				if not free.is_empty():
					var c2: Vector2i = free.pop_front()
					out.append(_p("table_set", Vector2(c2) + Vector2(0.5, 0.5), h / 5, bid))
			"planters":
				out.append(_p("planter", base + Vector2(0.3, 0.6), h, bid))
				out.append(_p("planter", base + Vector2(0.65, 0.35), h / 11, bid))
				out.append(_p("trash_small", base + Vector2(0.75, 0.75), 0, bid))
			"benches":
				out.append(_p("bench", base + Vector2(0.5, 0.5), 0, bid))
				if not free.is_empty():
					out.append(_p("bench", Vector2(free.pop_front()) + Vector2(0.5, 0.5), 0, bid))
				out.append(_p("trash_small", base + Vector2(0.15, 0.85), 0, bid))
			"playground":
				out.append(_p("swingset", base + Vector2(0.5, 0.55), 0, bid))
			"art":
				if PropertyCore.population(record) >= 45 and w >= 0.35:
					out.append(_p("sculpture", base + Vector2(0.5, 0.5), 0, bid))
	return out


static func _p(kind: String, grid_v: Vector2, variant: int, of: String, flip := false) -> Dictionary:
	var d := {"kind": kind, "grid": [snappedf(grid_v.x, 0.01), snappedf(grid_v.y, 0.01)], "variant": absi(variant), "decor_of": of}
	if flip:
		d["flip"] = true
	return d


## The kind of tree for the region's climate (scatter vegetation).
static func climate_tree(record: Dictionary, roll: float) -> String:
	var lat := absf(float(record.get("position", {}).get("lat", 45.0)))
	if lat < 26.0 and roll < 0.55:
		return "palm"
	if lat > 56.0 and roll < 0.6:
		return "pine"
	if lat > 46.0 and roll < 0.25:
		return "pine"
	return "tree"
