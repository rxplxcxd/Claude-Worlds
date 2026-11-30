class_name SettlementScene
extends Node2D
## Local, detailed view of ONE settlement (simulation LOD "active").
##
## Builds ground, buildings, props and the player from SettlementData.
## The settlement must have been FOUNDED by a human player (WorldState); on
## the very first launch the local player founds it from the template. The
## global world map / globe (Phase 2) is a separate scene; only the settlement
## the player is in is ever instantiated as nodes (docs/PERFORMANCE.md).

const DEFAULT_TEMPLATE := "res://data/settlement_templates/founding_basic.json"
const PLAYER_SCENE := preload("res://scenes/player/player.tscn")

@export_file("*.json") var founding_template: String = DEFAULT_TEMPLATE

var data: SettlementData
var record: Dictionary = {}
## True when this launch created the settlement (first start).
var just_founded := false
## Set by Main when the player just founded it on the globe.
var founded_now := false
var player: Player
var camera: CameraRig
var interactions: InteractionService
## Generated street furniture (for tests / validation).
var street_items: Array = []
## Inhabitants (Npc nodes) – presentation of the simulation.
var npcs: Array[Npc] = []
## Phase 3: the living world of this settlement (pure data, see docs/LIVING_WORLD.md).
var sim: SettlementSim
var building_nodes: Dictionary = {}   # building_id -> Building
var _names: Dictionary = {}
var _npc_by_id: Dictionary = {}
var _lod_timer := 0.0
var _save_timer := 60.0
var _detail: Dictionary = {}           # npc_id -> true for LOD S0 (visible + detailed)
var _groups: Dictionary = {}
var _preview_sim: SettlementSim
var _preview_key := -1
var _fx_nodes: Dictionary = {}          # effect key -> node
var _vfx_atlas: Texture2D
var _vfx_meta: Dictionary = {}

@onready var ground: GroundLayer = $Ground
@onready var objects: Node2D = $Objects
@onready var ground_lights: Node2D = $GroundLights
@onready var day_night: CanvasModulate = $DayNight


func _ready() -> void:
	record = WorldState.get_settlement_of(LocalProfile.player_id)
	if record.is_empty():
		# The planet has no settlement for this player yet: they found one.
		# Phase 1 founds automatically from the template; choosing location
		# and name on the planet follows with the globe (Phase 2/4).
		record = WorldState.found_settlement(founding_template, LocalProfile.player_id)
		just_founded = true
	if record.is_empty():
		push_error("SettlementScene: founding failed")
		return
	just_founded = just_founded or founded_now
	data = SettlementData.load_from_file(record.get("template_path", founding_template))
	if data == null:
		push_error("SettlementScene: could not load template")
		return
	data.apply_record(record)
	# The sun follows the settlement's latitude on the planet (day length).
	if record.has("position"):
		GameClock.latitude = float(record["position"]["lat"])
	var problems := data.validate()
	for p in problems:
		push_warning("Settlement layout: " + p)

	ground.setup(data)
	_build_surroundings()
	_build_bounds()
	_build_buildings()
	_build_props()
	_build_player()
	_build_npcs()

	interactions = InteractionService.new()
	interactions.name = "InteractionService"
	interactions.settlement = data
	add_child(interactions)
	player.interaction_requested.connect(_on_interaction_requested)   # refresh NPC card first
	player.interaction_requested.connect(interactions.open)
	EventBus.interaction_action.connect(_on_interaction_action)

	camera = CameraRig.new()
	camera.name = "Camera"
	camera.target = player
	camera.bounds = _world_bounds().grow(-120)
	add_child(camera)
	camera.make_current()
	camera.snap_to_target()
	player.moved_by_input.connect(camera.recenter)

	_setup_occlusion()
	add_to_group("perf_view")
	GameClock.minute_changed.connect(_on_minute)
	_on_minute(0)
	# Deferred: sibling nodes (HUD) are ready by then.
	var summary := data.summary()
	summary["just_founded"] = just_founded
	summary["planet_name"] = WorldState.planet_name
	summary["settlements_on_planet"] = WorldState.get_settlements().size()
	summary["continent_name"] = record.get("continent_name", "")
	summary["migrated"] = WorldState.migrated_settlement_ids.has(record.get("settlement_id", ""))
	EventBus.settlement_ready.emit.call_deferred(summary)


## Blocks/unblocks direct control (e.g. while the character editor is open).
## Diagnostics for PerfMonitor: world objects whose position lies in (or
## close to) the camera view. The ground is one drawing with all tiles.
func perf_stats() -> Dictionary:
	var vis := 0
	var total := 0
	if camera:
		var rect := Rect2(camera.get_screen_center_position() - get_viewport_rect().size * 0.5 / camera.zoom, get_viewport_rect().size / camera.zoom).grow(160)
		for c in objects.get_children():
			total += 1
			if c is Node2D and rect.has_point((c as Node2D).global_position):
				vis += 1
	return {"view": "Siedlung", "visible_objects": vis, "total_objects": total,
		"ground_tiles_drawn": data.size.x * data.size.y if data else 0, "npcs": npcs.size()}


func set_input_enabled(on: bool) -> void:
	if player:
		player.input_enabled = on
		if not on:
			player.cancel_move_target()


## Converts a screen position into a world position and handles a tap:
## tap an object -> walk there and use it, tap ground -> walk there.
func handle_tap(screen_pos: Vector2) -> void:
	var world := camera.screen_to_world(screen_pos)
	if _build_mode and is_instance_valid(_build_mode) and interior == null:
		_build_mode.tap_world(world)
		return
	var it := _interactable_at(world)
	if it:
		player.move_to(it.get_approach_point(), it)
	else:
		player.move_to(world)


func _interactable_at(world: Vector2) -> Interactable:
	var q := PhysicsPointQueryParameters2D.new()
	q.position = world
	q.collide_with_areas = true
	q.collide_with_bodies = false
	q.collision_mask = 1 << 2
	var best: Interactable = null
	var best_y := -INF
	for hit in get_world_2d().direct_space_state.intersect_point(q, 8):
		var c: Object = hit.get("collider")
		# Frontmost (largest y) object wins when shapes overlap.
		if c is Interactable and c.global_position.y > best_y:
			best = c
			best_y = c.global_position.y
	return best


func _build_buildings() -> void:
	for entry in data.buildings:
		var b := Building.new()
		b.setup(entry)
		objects.add_child(b)
		building_nodes[entry.get("id", "")] = b


func _build_props() -> void:
	for i in data.props.size():
		var p := Prop.new()
		p.setup(data.props[i], GroundLayer._hash(i, 99))
		objects.add_child(p)
		if data.props[i].has("decor_of"):
			data.props[i]["_spawned"] = true
			var of := str(data.props[i]["decor_of"])
			if not _decor_nodes.has(of):
				_decor_nodes[of] = []
			(_decor_nodes[of] as Array).append(p)
	_build_street_furniture()
	_plant_crops()
	_scatter_vegetation()


## Lamps, hydrants, signs, bus stop, mailboxes: derived from the road network
## by placement rules (StreetPlanner), not hand-placed.
func _build_street_furniture() -> void:
	var planner := StreetPlanner.new(data)
	street_items = planner.plan()
	for it in street_items:
		if it["kind"] == "street_lamp":
			var lamp := StreetLamp.new()
			lamp.setup(it["grid_v"], it["road_dir"])
			objects.add_child(lamp)
			ground_lights.add_child(lamp.make_ground_light())
		else:
			var entry: Dictionary = it.duplicate()
			if entry.has("text"):
				entry["text"] = str(entry["text"]).replace("{settlement}", data.settlement_name)
			var p := Prop.new()
			p.setup(entry, 0.0)
			objects.add_child(p)
		data.props.append({"kind": it["kind"], "grid_v": it["grid_v"]})


## One crop plant per field tile (only with the real Penzilla plants; the
## placeholder ground already draws crop rows).
func _plant_crops() -> void:
	if AssetRegistry.get_texture("exterior.prop.crop") == null:
		return
	for y in data.size.y:
		for x in data.size.x:
			if data.get_tile(x, y) == "field":
				var p := Prop.new()
				p.setup({"kind": "crop", "grid_v": Vector2(x + 0.5, y + 0.55)}, GroundLayer._hash(x, y))
				objects.add_child(p)


## Deterministic vegetation on free grass cells (seeded, reproducible).
func _scatter_vegetation() -> void:
	var blocked := {}
	for b in data.buildings:
		for c in data.get_building_cells(b):
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					blocked[c + Vector2i(dx, dy)] = true
	for p in data.props:
		var g: Vector2 = p["grid_v"]
		blocked[Vector2i(int(g.x), int(g.y))] = true
	var sp := Vector2i(int(data.spawn.x), int(data.spawn.y))
	blocked[sp] = true

	for spec in data.scatter:
		var rng := RandomNumberGenerator.new()
		rng.seed = int(spec.get("seed", 1))
		var placed := 0
		var attempts := 0
		var margin := int(spec.get("margin", 0))
		while placed < int(spec.get("count", 0)) and attempts < 4000:
			attempts += 1
			var x := rng.randi_range(margin, data.size.x - 1 - margin)
			var y := rng.randi_range(margin, data.size.y - 1 - margin)
			var cell := Vector2i(x, y)
			if blocked.has(cell) or data.get_tile(x, y) != "grass":
				continue
			# Trees prefer the outskirts so the centre stays readable.
			var center_dist := Vector2(x, y).distance_to(Vector2(data.size) * 0.5)
			if spec.get("kind") == "tree" and center_dist < 7.0 and rng.randf() < 0.85:
				continue
			blocked[cell] = true
			var p := Prop.new()
			var g := Vector2(x + rng.randf_range(0.25, 0.75), y + rng.randf_range(0.25, 0.75))
			var k := str(spec.get("kind", "tree"))
			if k == "tree":
				k = DecorPlanner.climate_tree(record, rng.randf())     # palms in the south, pines in the north
			p.setup({"kind": k, "grid_v": g}, rng.randf())
			objects.add_child(p)
			_scatter_nodes[cell] = p
			placed += 1


## The founding community: stored in the settlement record (persistent
## identities and appearances), generated once at founding. Older saves
## without NPCs get them on first load.
func _build_npcs() -> void:
	if not CharacterCatalog.is_available():
		return # NPCs need the character art; no placeholder crowd.
	if WorldState.authority:
		WorldState.authority.ensure_population(record)
	var roster: Array = record.get("npcs", [])
	if roster.is_empty():
		roster = NpcRoster.generate(record.get("settlement_id", ""), data.buildings, SettlementSim.load_config().get("founding_population", {}).get("composition", []))
		record["npcs"] = roster
	for b in data.buildings:
		_names[b.get("id", "")] = b.get("name", "")
	# Phase 3: bring the living world to NOW before anything is shown
	# (catch-up after absence is event-driven and invisible), then persist.
	sim = SettlementSim.create(record, data, int(GameClock.get_utc_unix()))
	EconomyCore.ensure(record, data, SettlementCore.day_index(int(GameClock.get_utc_unix()), sim.offset_min()), sim.config)   # Phase 6
	_emit_wallet.call_deferred()
	_setup_traffic()
	PropertyCore.ensure(record, data)
	sync_property()
	if not EventBus.build_mode_requested.is_connected(_toggle_build_mode):
		EventBus.build_mode_requested.connect(_toggle_build_mode)
	_setup_multiplayer()
	if not EventBus.multiplayer_setting_changed.is_connected(_setup_multiplayer):
		EventBus.multiplayer_setting_changed.connect(_setup_multiplayer)
	if WorldState.authority:
		WorldState.authority.attach_hot(sim)   # tier S0/S1 while the scene is open
	sim.store()
	WorldState.save_world()
	_sync_npc_nodes()
	_sync_building_visuals()
	_update_lod(true)


## Building visuals follow the persistent Living-Assets states of the record.
func _sync_building_visuals() -> void:
	var profile := GraphicsProfile.current()
	for bid in building_nodes:
		(building_nodes[bid] as Building).apply_visual_state(VisualEventRouter.visual_state_of(record, bid), profile)


## One node per LIVING inhabitant: newcomers appear, the deceased leave.
func _sync_npc_nodes() -> void:
	var alive := {}
	for r in sim.roster:
		alive[r["npc_id"]] = true
		if not _npc_by_id.has(r["npc_id"]):
			var n := Npc.new()
			n.setup(r, _names, _building_type(str(r.get("employment", {}).get("workplace_id", r.get("workplace_id", "")))))
			objects.add_child(n)
			npcs.append(n)
			_npc_by_id[r["npc_id"]] = n
	for id in _npc_by_id.keys():
		if not alive.has(id):
			var n: Npc = _npc_by_id[id]
			npcs.erase(n)
			_npc_by_id.erase(id)
			_detail.erase(id)
			n.queue_free()


func _build_player() -> void:
	player = PLAYER_SCENE.instantiate()
	player.player_id = LocalProfile.player_id
	player.position = Iso.grid_to_world(_qa_spawn(data.spawn))
	objects.add_child(player)


## QA helper: "?spawn=9.6,5.5" in the page URL overrides the start position.
func _qa_spawn(default_pos: Vector2) -> Vector2:
	if not OS.has_feature("web"):
		return default_pos
	var v := str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('spawn')||''", true)).split(",")
	if v.size() == 2 and v[0].is_valid_float() and v[1].is_valid_float():
		return Vector2(float(v[0]), float(v[1]))
	return default_pos


var surroundings: Surroundings


## The land around the settlement from the planet data (coast, mountains,
## forest, desert, snow …) – no black void at the edge. The climate summary
## is stored with the settlement for later weather and seasons.
func _build_surroundings() -> void:
	var terr := LocalTerrain.generate(record, data.size, 12)
	record["climate"] = terr.get("climate", {})
	record["surroundings_features"] = terr.get("features", [])
	surroundings = Surroundings.new()
	surroundings.name = "Surroundings"
	add_child(surroundings)
	move_child(surroundings, ground.get_index())
	surroundings.setup(terr, data.size)


## Invisible walls along the settlement edge and around water.
func _build_bounds() -> void:
	var walls := StaticBody2D.new()
	walls.name = "Bounds"
	walls.collision_layer = 1
	walls.collision_mask = 0
	var c := Iso.rect_corners(Vector2.ZERO, Vector2(data.size))
	for i in 4:
		var seg := CollisionShape2D.new()
		var s := SegmentShape2D.new()
		s.a = c[i]
		s.b = c[(i + 1) % 4]
		seg.shape = s
		walls.add_child(seg)
	for y in data.size.y:
		for x in data.size.x:
			if SettlementData.BLOCKING_TILES.has(data.get_tile(x, y)):
				var poly := CollisionPolygon2D.new()
				poly.polygon = Iso.rect_corners(Vector2(x, y), Vector2.ONE)
				walls.add_child(poly)
	add_child(walls)


func _world_bounds() -> Rect2:
	var c := Iso.rect_corners(Vector2.ZERO, Vector2(data.size))
	var r := Rect2(c[0], Vector2.ZERO)
	for p in c:
		r = r.expand(p)
	return r


func _on_minute(_m: int) -> void:
	day_night.color = _interior_light() if interior else GameClock.get_ambient_color()


## Inside: daylight through the windows by day, warm lamp light at night.
func _interior_light() -> Color:
	var out := GameClock.get_ambient_color()
	var lum := (out.r + out.g + out.b) / 3.0
	var lamp := Color(0.9, 0.8, 0.68)
	return lamp.lerp(Color(1.0, 0.98, 0.94), clampf((lum - 0.45) / 0.4, 0.0, 1.0))


func _process(delta: float) -> void:
	# Cheap; keeps the time-of-day preview and dawn/dusk transitions fluid.
	day_night.color = _interior_light() if interior else GameClock.get_ambient_color()
	_update_occlusion(delta)
	if sim == null:
		return
	_lod_timer -= delta
	if _lod_timer <= 0.0:
		_lod_timer = 0.25
		var n_before := sim.roster.size()
		sim.advance_to(int(GameClock.get_utc_unix()))
		if sim.roster.size() != n_before or sim.last_events.any(func(e): return e.get("kind", "") in ["died", "arrived", "born", "moved_in", "grown_up"]):
			_sync_npc_nodes()
		if sim.last_events.any(func(e): return e.get("kind", "") in ["building_condition", "fire"]):
			_sync_building_visuals()
		if int(record.get("property", {}).get("rev", 0)) != _property_seen or sim.last_events.any(func(e): return str(e.get("kind", "")).begins_with("construction_") or e.get("kind", "") in ["community_builds", "building_completed", "road_built"]):
			sync_property()
		_update_lod(false)
		_npc_initiative()
	_render_npcs(false)
	_save_timer -= delta
	if _save_timer <= 0.0:
		_save_timer = 60.0
		persist()


## Writes the simulation into the settlement record and saves the world.
func persist() -> void:
	if sim:
		sim.store()
		_emit_wallet()
		WorldState.save_world()


func _exit_tree() -> void:
	persist()
	if sim and WorldState.authority:
		WorldState.authority.detach_hot(record.get("settlement_id", ""))


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
		persist()


# --- Phase 3: presentation of the simulation (LOD) ---------------------------------

## Time shown: real time, or the time-of-day preview (menu / QA) – the
## preview uses a throw-away simulation and never changes the real one.
func render_time() -> float:
	if GameClock.preview_minute_of_day < 0.0:
		return GameClock.get_utc_unix()
	var now := int(GameClock.get_utc_unix())
	return float(NpcBrain.day_start(now, sim.offset_min()) + int(GameClock.preview_minute_of_day * 60.0))


func render_sim() -> SettlementSim:
	if GameClock.preview_minute_of_day < 0.0:
		_preview_sim = null
		return sim
	var t := int(render_time())
	var key := int(t / 300)
	if _preview_sim == null or _preview_key != key:
		_preview_key = key
		_preview_sim = SettlementSim.preview(record, data, t, sim.config)
	return _preview_sim


## LOD classification (4×/s): NPCs whose position lies in the camera view
## are rendered in detail (S0, capped by the graphics profile, nearest to the
## view centre first); all others are data-only (S1): hidden, not processed.
func _update_lod(force: bool) -> void:
	var s := render_sim()
	var t := render_time()
	var rect := _view_rect().grow(220)
	var cap := int(GraphicsProfile.params()["npc_detail_cap"])
	var centre := rect.get_center()
	var cand := []
	for r in s.roster:
		var id: String = r["npc_id"]
		var info := s.render_info(id, t)
		var w := Iso.grid_to_world(info.get("grid", Vector2.ZERO))
		if info.get("visible", false) and rect.has_point(w):
			cand.append([w.distance_squared_to(centre), id])
	cand.sort()
	_detail.clear()
	for i in mini(cap, cand.size()):
		_detail[cand[i][1]] = true
	_groups = s.groups_at(t)
	for id in _detail:
		if _npc_by_id.has(id):
			var nd := s.needs_now(id, int(t))
			(_npc_by_id[id] as Npc).mood = NpcBrain.mood(nd)
			(_npc_by_id[id] as Npc).energy = float(nd.get("energy", 0.6))
	_render_npcs(true)
	_update_effects(s, t)


func _building_type(bid: String) -> String:
	for b in data.buildings:
		if b.get("id", "") == bid:
			return str(b.get("type", ""))
	return ""


func _view_rect() -> Rect2:
	if camera == null:
		return _world_bounds()
	var vp := get_viewport_rect().size / camera.zoom
	return Rect2(camera.get_screen_center_position() - vp * 0.5, vp)


func _render_npcs(all: bool) -> void:
	var s := render_sim()
	var t := render_time()
	var bubbles: bool = GraphicsProfile.params()["chat_bubbles"]
	var infos := {}
	for n in npcs:
		var id := n.npc_id
		if not _detail.has(id):
			if all and n.is_present():
				n.apply_render({"visible": false}, Vector2.ZERO, Vector2.ZERO, Vector2.INF, false)
			n.set_process(false)
			continue
		n.set_process(true)
		infos[id] = s.render_info(id, t)
	_assign_seats(infos)
	_avoid(infos)
	_update_doors(s, t)
	for n in npcs:
		var id := n.npc_id
		if not infos.has(id):
			continue
		var info: Dictionary = infos[id]
		var w := Iso.grid_to_world(info.get("grid", Vector2.ZERO))
		var wd := Iso.grid_to_world(info.get("grid", Vector2.ZERO) + info.get("dir", Vector2.ZERO)) - w
		var partner := Vector2.INF
		var talking := false
		var grp: Array = _groups.get(info.get("place", ""), [])
		if grp.size() > 1 and grp.has(id) and not info.get("walking", false):
			var i := grp.find(id)
			var other: String = grp[(i + 1) % grp.size()]
			partner = Iso.grid_to_world(infos[other].get("grid", Vector2.ZERO) if infos.has(other) else s.render_info(other, t).get("grid", Vector2.ZERO))
			talking = bubbles and grp[int(t / 4.0) % grp.size()] == id
		n.apply_render(info, w, wd, partner, talking)


## Doors open and close with the people passing through them: the opening
## follows the same door phase the NPC animation uses (open_door clip at
## 0.3–0.55 of the passage), the player's door sequence sets its own value.
var player_door := {}   # building id -> open 0..1 (player entering/leaving)


static func door_open_amount(door: String, f: float) -> float:
	if door == "enter":
		# opens while the hand reaches the door, stays open while passing,
		# closes once the person is inside
		if f < 0.3:
			return 0.0
		if f < 0.5:
			return (f - 0.3) / 0.2
		if f < 0.85:
			return 1.0
		return clampf(1.0 - (f - 0.85) / 0.15, 0.0, 1.0)
	if door == "exit":
		if f < 0.6:
			return clampf(f / 0.15, 0.0, 1.0)
		return clampf(1.0 - (f - 0.6) / 0.35, 0.0, 1.0)
	return 0.0


func _update_doors(s: SettlementSim, t: float) -> void:
	var want := {}
	for id in player_door:
		want[id] = float(player_door[id])
	for r in s.roster:
		var st: Dictionary = s.states.get(r["npc_id"], {})
		var tr: Dictionary = st.get("travel", {})
		if tr.is_empty():
			continue
		var info := s.render_info(r["npc_id"], t)
		var door := str(info.get("door", ""))
		if door == "":
			continue
		var place := str(tr["to"] if door == "enter" else tr["from"])
		var bid := str(s.nav.places.get(place, {}).get("building_id", ""))
		if bid != "":
			want[bid] = maxf(float(want.get(bid, 0.0)), door_open_amount(door, float(info.get("door_f", 0.0))))
	for bid in building_nodes:
		(building_nodes[bid] as Building).set_door_open("main", float(want.get(bid, 0.0)))


## Benches are used: people relaxing, chatting or on a break near a free
## bench sit down on it (one person per seat; presentation only).
const SEAT_ACTS := ["leisure", "socialize", "pause", "eat_out"]
var _seats: Array = []


func _seat_positions() -> Array:
	if _seats.is_empty() and data:
		for p in data.props:
			if p.get("kind", "") == "bench":
				var g: Vector2 = p.get("grid_v", Vector2.ZERO)
				_seats.append(g + Vector2(-0.18, 0.12))
				_seats.append(g + Vector2(0.18, 0.12))
	return _seats


func _assign_seats(infos: Dictionary) -> void:
	var free := {}
	for i in _seat_positions().size():
		free[i] = true
	var ids: Array = infos.keys()
	ids.sort()
	for id in ids:
		var info: Dictionary = infos[id]
		if not info.get("visible", false) or info.get("walking", false) or not info.get("act", "") in SEAT_ACTS:
			continue
		var best := -1
		var best_d := 2.2
		for i in free:
			var d: float = (_seats[i] as Vector2).distance_to(info["grid"])
			if d < best_d:
				best_d = d
				best = i
		if best >= 0:
			free.erase(best)
			info["grid"] = _seats[best]
			info["seat"] = true


## Local avoidance (presentation only – never changes the simulation):
## walkers keep to the right of their direction, so oncoming people pass
## each other, and anybody closer than a body width is pushed apart.
static func _avoid(infos: Dictionary) -> void:
	const LANE := 0.2
	const MIN_DIST := 0.42
	var ids: Array = infos.keys()
	ids.sort()
	for id in ids:
		var info: Dictionary = infos[id]
		if info.get("visible", false) and info.get("walking", false):
			var d: Vector2 = info.get("dir", Vector2.ZERO)
			if d.length_squared() > 0.000001:
				info["grid"] = info["grid"] + Vector2(-d.y, d.x).normalized() * LANE
	for iter in 2:
		for i in ids.size():
			var a: Dictionary = infos[ids[i]]
			if not a.get("visible", false):
				continue
			for j in range(i + 1, ids.size()):
				var b: Dictionary = infos[ids[j]]
				if not b.get("visible", false) or (a.get("seat", false) and b.get("seat", false)):
					continue
				var delta: Vector2 = b["grid"] - a["grid"]
				var dist := delta.length()
				if dist < MIN_DIST:
					var push := (delta.normalized() if dist > 0.0001 else Vector2(1, 0).rotated(float(i))) * (MIN_DIST - dist) * 0.5
					# standing people hold their spot, walkers step aside
					var a_moves: bool = a.get("walking", false) or not b.get("walking", false)
					var b_moves: bool = b.get("walking", false) or not a.get("walking", false)
					if a_moves:
						a["grid"] = a["grid"] - push * (1.0 if b_moves else 2.0)
					if b_moves:
						b["grid"] = b["grid"] + push * (1.0 if a_moves else 2.0)


## Effects derived from the simulation state (VisualEventRouter): appear and
## disappear with what the inhabitants actually do right now.
func _update_effects(s: SettlementSim, t: float) -> void:
	var want := {}
	for e in VisualEventRouter.active_effects(s, t):
		if building_nodes.has(e["building_id"]):
			want[e["vfx"] + "|" + e["building_id"]] = e
	for key in _fx_nodes.keys():
		if not want.has(key):
			_fx_nodes[key].queue_free()
			_fx_nodes.erase(key)
	for key in want:
		if not _fx_nodes.has(key):
			var node := _make_effect(want[key])
			if node:
				_fx_nodes[key] = node


func _make_effect(e: Dictionary) -> Node2D:
	if _vfx_atlas == null:
		if not ResourceLoader.exists("res://assets/vfx/vfx_atlas.png"):
			return null
		_vfx_atlas = load("res://assets/vfx/vfx_atlas.png")
		_vfx_meta = JSON.parse_string(FileAccess.get_file_as_string("res://assets/vfx/vfx_atlas.json"))
	var b: Building = building_nodes[e["building_id"]]
	var p := CPUParticles2D.new()
	var k := float(GraphicsProfile.params()["particles"])
	var frame_name := "smoke_light" if e["vfx"] == "chimney_smoke" else "spark"
	var r: Array = _vfx_meta["animations"][frame_name]["frames"][1]
	var at := AtlasTexture.new()
	at.atlas = _vfx_atlas
	at.region = Rect2(r[0], r[1], r[2], r[3])
	p.texture = at
	if e["vfx"] == "chimney_smoke":
		p.position = b.position + Vector2(10, -b.height * 0.95)
		p.amount = maxi(2, int(6 * k))
		p.lifetime = 3.0
		p.direction = Vector2(0.25, -1)
		p.spread = 10
		p.gravity = Vector2(4, -6)
		p.initial_velocity_min = 8
		p.initial_velocity_max = 14
		p.scale_amount_min = 0.12
		p.scale_amount_max = 0.22
		var ramp := Gradient.new()
		ramp.set_color(0, Color(1, 1, 1, 0.85))
		ramp.set_color(1, Color(1, 1, 1, 0))
		p.color_ramp = ramp
	else:
		p.position = b.position + Vector2(18, -18)
		p.amount = maxi(2, int(5 * k))
		p.lifetime = 0.6
		p.explosiveness = 0.5
		p.direction = Vector2(0, -1)
		p.spread = 70
		p.gravity = Vector2(0, 200)
		p.initial_velocity_min = 40
		p.initial_velocity_max = 70
		p.scale_amount_min = 0.1
		p.scale_amount_max = 0.16
	p.z_index = 50
	p.name = "Fx_%s_%s" % [e["vfx"], e["building_id"]]
	objects.add_child(p)
	return p


## Opens an NPC's card with live information (connected before the
## InteractionService so the text is current).
func _on_interaction_requested(it: Interactable) -> void:
	_last_interactable = it
	if it and it.kind == "npc" and _npc_by_id.has(it.interaction_id) and sim:
		(_npc_by_id[it.interaction_id] as Npc).refresh_card(render_sim(), int(render_time()), _names)
	elif it and sim and building_nodes.has(it.interaction_id.trim_suffix(":door")):
		_refresh_building_card(it)


var _last_interactable: Interactable


var _base_cards: Dictionary = {}   # building id -> [text, actions] from the template


## Phase 4: live building cards; the town hall is the administration.
func _refresh_building_card(it: Interactable) -> void:
	var bid := it.interaction_id.trim_suffix(":door")
	if not _base_cards.has(bid):
		_base_cards[bid] = [it.text, it.actions.duplicate()]
	var t := int(GameClock.get_utc_unix())
	var ty := ""
	for b in data.buildings:
		if b.get("id", "") == bid:
			ty = str(b.get("type", ""))
	if ty == "town_hall":
		it.text = SettlementReport.town_hall_text(record, data, sim.config, t, sim.offset_min())
		it.actions = _base_cards[bid][1] + SettlementReport.admin_actions(record, LocalProfile.player_id)
	else:
		it.text = SettlementReport.building_text(record, data, sim.config, bid, _base_cards[bid][0], t, sim.offset_min())
		it.actions = _base_cards[bid][1].duplicate()
	# Phase 6: the business in this building, what it sells, work, own business
	var eco := EconomyCore.business_card(record, bid, LocalProfile.player_id)
	if ty == "town_hall":
		eco = EconomyCore.summary(record)
	if eco != "":
		it.text += "\n\n" + eco
	it.actions = it.actions + _eco_actions(bid, ty) + _property_actions(bid)


func _eco_actions(bid: String, ty: String) -> Array:
	var out: Array = []
	var ec: Dictionary = record.get("economy", {})
	if ec.is_empty():
		return out
	var c := EconomyCore.cfg()
	var b: Dictionary = ec["businesses"].get(bid, {})
	var mine: bool = not b.is_empty() and b["owner"] == EconomyCore.player_account(LocalProfile.player_id)
	if not b.is_empty() and b["status"] != "closed":
		out.append({"id": "eco:work", "label": "Im eigenen Betrieb arbeiten (4 h)" if mine else "Schicht arbeiten (4 h)"})
		for item in c["items"]:
			if not str(item).begins_with("_") and b["key"] in c["items"][item]["seller"]:
				out.append({"id": "eco:buy:" + item, "label": "Kaufen: %s (%s)" % [c["items"][item]["label"], EconomyCore.fmt(EconomyCore.item_price(record, item))]})
	if mine:
		out.append({"id": "eco:withdraw", "label": "Gewinn entnehmen"})
		var pos := int(b.get("positions", 0))
		if pos < int(c["player"]["max_positions"]):
			out.append({"id": "eco:positions:%d" % (pos + 1), "label": "Stelle ausschreiben (%d → %d)" % [pos, pos + 1]})
		if pos > 0:
			out.append({"id": "eco:positions:%d" % (pos - 1), "label": "Stelle streichen (%d → %d)" % [pos, pos - 1]})
		var nxt: String = {"low": "normal", "normal": "high", "high": "low"}[str(b["wage_policy"])]
		out.append({"id": "eco:wage:" + nxt, "label": "Lohnniveau: %s → %s" % [{"low": "niedrig", "normal": "normal", "high": "hoch"}[str(b["wage_policy"])], {"low": "niedrig", "normal": "normal", "high": "hoch"}[nxt]]})
		out.append({"id": "eco:status:" + ("closed" if b["status"] != "closed" else "open"), "label": "Betrieb schließen" if b["status"] != "closed" else "Betrieb wieder öffnen"})
	if bid == "bld_player_home" and (b.is_empty() or b["status"] == "closed") and not mine:
		for k in c["player"]["found_kinds"]:
			if str(k).begins_with("_"):
				continue
			out.append({"id": "eco:found:" + k, "label": "Gründen: %s (%s)" % [c["player"]["found_kinds"][k]["label"], EconomyCore.fmt(int(c["player"]["found_cost"]))]})
	if ty == "town_hall" and LocalProfile.player_id in WorldAuthority.admins_of(record):
		var lv := float(ec["levy"])
		out.append({"id": "eco:levy:%.2f" % maxf(0.0, lv - 0.05), "label": "Gemeinschaftsabgabe senken (%d %%)" % int(round(maxf(0.0, lv - 0.05) * 100))})
		out.append({"id": "eco:levy:%.2f" % minf(0.4, lv + 0.05), "label": "Gemeinschaftsabgabe erhöhen (%d %%)" % int(round(minf(0.4, lv + 0.05) * 100))})
	return out


## Phase 6 actions on a building card: commands to the world authority.
func _eco_action(bid: String, action_id: String) -> void:
	var parts := action_id.split(":")
	var cmd := {"settlement_id": record.get("settlement_id", ""), "payload": {"building": bid}}
	match parts[1]:
		"work":
			cmd["kind"] = "work_shift"
		"buy":
			cmd["kind"] = "buy"
			cmd["payload"]["item"] = parts[2]
		"found":
			cmd["kind"] = "found_business"
			cmd["payload"]["kind"] = parts[2]
		"withdraw":
			cmd["kind"] = "withdraw"
			cmd["payload"]["cents"] = EconomyCore.balance(record, "biz:" + bid)
		"wage", "status", "positions":
			cmd["kind"] = "business_policy"
			cmd["payload"]["key"] = {"wage": "wage_policy", "status": "status", "positions": "positions"}[parts[1]]
			cmd["payload"]["value"] = parts[2]
		"levy":
			cmd["kind"] = "business_policy"
			cmd["payload"]["key"] = "levy"
			cmd["payload"]["value"] = parts[2]
		_:
			return
	var res := WorldState.client.submit(cmd) if WorldState.client else {"ok": false, "reason": "offline"}
	var msg := ""
	if not res.get("ok", false):
		msg = "Nicht möglich: " + str(res.get("reason", ""))
	else:
		var r: Dictionary = res.get("result", {})
		match parts[1]:
			"work":
				msg = "Schicht gearbeitet (%d h) – Lohn %s." % [int(r.get("hours", 0)), EconomyCore.fmt(int(r.get("pay", 0)))] if int(r.get("pay", 0)) > 0 else "Schicht im eigenen Betrieb gearbeitet – das zählt ab morgen in der Produktion."
				player.perform({"clip": "interact"}, player.global_position + Vector2(0, -10))
			"buy":
				msg = "Gekauft: %s für %s." % [EconomyCore.cfg()["items"][parts[2]]["label"], EconomyCore.fmt(int(r.get("price", 0)))]
				if EconomyCore.cfg()["items"][parts[2]].has("vehicle"):
					EventBus.vehicle_owned.emit(str(EconomyCore.cfg()["items"][parts[2]]["vehicle"]))
			"found":
				msg = "Gegründet: %s. Arbeite dort, damit er produziert." % str(r.get("label", ""))
			"withdraw":
				msg = "Entnommen: %s." % EconomyCore.fmt(int(r.get("amount", 0)))
			_:
				msg = "Gespeichert."
	EventBus.toast_requested.emit(msg)
	_emit_wallet()
	persist()
	var node: Building = building_nodes.get(bid)
	if node:
		_refresh_building_card(node._interactable)
		EventBus.interaction_opened.emit(node._interactable.to_info())


# --- property and construction (Phase 7, docs/CONSTRUCTION_SYSTEM.md) ------------

var _build_mode: BuildMode
var _scatter_nodes: Dictionary = {}     # cell -> scattered tree/bush (cleared for new buildings)
var _decor_nodes: Dictionary = {}       # building id -> its decoration props
var _site_nodes: Dictionary = {}        # project id -> SiteNode
var _property_seen := -1


## Multiplayer test (docs/MULTIPLAYER_FOUNDATION.md §6): other players and
## the chat, only while it is switched on in the menu.
var net_presence: NetPresence
var _chat_panel: ChatPanel


func _setup_multiplayer() -> void:
	var on := NetPresence.enabled()
	if net_presence and (not on or net_presence.session.url != NetPresence.server_url()):
		net_presence.queue_free()
		net_presence = null
	if not on:
		if _chat_panel:
			_chat_panel.queue_free()
			_chat_panel = null
		return
	if _chat_panel == null:
		_chat_panel = ChatPanel.new()
		add_child(_chat_panel)
	if net_presence == null:
		net_presence = NetPresence.new()
		net_presence.scene = self
		objects.add_child(net_presence)


func _toggle_build_mode() -> void:
	if _build_mode and is_instance_valid(_build_mode):
		_build_mode.stop()
		return
	if interior != null or is_driving():
		EventBus.toast_requested.emit("Bauen geht draußen und zu Fuß.")
		return
	_build_mode = BuildMode.new()
	_build_mode.scene = self
	_build_mode.closed.connect(func() -> void: _build_mode = null)
	add_child(_build_mode)


## Brings buildings, building sites, roads and traffic in line with the
## property of the record (new buildings appear right away).
func sync_property() -> void:
	_property_seen = int(record.get("property", {}).get("rev", 0))
	var ids := {}
	for entry in data.buildings:
		var bid := str(entry.get("id", ""))
		ids[bid] = true
		if not building_nodes.has(bid):
			var b := Building.new()
			b.setup(entry)
			objects.add_child(b)
			building_nodes[bid] = b
			b.apply_visual_state(VisualEventRouter.visual_state_of(record, bid), GraphicsProfile.current())
	for bid in building_nodes.keys():
		if not ids.has(bid):
			(building_nodes[bid] as Node).queue_free()
			building_nodes.erase(bid)
			for dn in _decor_nodes.get(bid, []):
				(dn as Node).queue_free()
			_decor_nodes.erase(bid)
	# decoration of new buildings; trees and shrubs give way to buildings and sites
	var used := {}
	for entry in data.buildings:
		for c in data.get_building_cells(entry):
			used[c] = true
	for pj in record.get("property", {}).get("projects", {}).values():
		for c in pj["cells"]:
			used[Vector2i(int(c[0]), int(c[1]))] = true
	for p in data.props:
		var gp: Vector2 = p.get("grid_v", Vector2(-9, -9))
		var pc := Vector2i(int(floor(gp.x)), int(floor(gp.y)))
		if p.has("decor_of"):
			used[pc] = true
			var of := str(p["decor_of"])
			if not _decor_nodes.has(of) and building_nodes.has(of):
				_decor_nodes[of] = []
			if _decor_nodes.has(of) and not p.has("_spawned"):
				var pr2 := Prop.new()
				pr2.setup(p, 0.0)
				objects.add_child(pr2)
				(_decor_nodes[of] as Array).append(pr2)
				p["_spawned"] = true
	for c in _scatter_nodes.keys():
		if used.has(c):
			(_scatter_nodes[c] as Node).queue_free()
			_scatter_nodes.erase(c)
	var projects: Dictionary = record.get("property", {}).get("projects", {})
	for pid in _site_nodes.keys():
		if not projects.has(pid):
			(_site_nodes[pid] as Node).queue_free()
			_site_nodes.erase(pid)
	for pid in projects:
		var pj: Dictionary = projects[pid]
		var node: SiteNode = _site_nodes.get(pid)
		if node == null:
			node = SiteNode.new()
			objects.add_child(node)
			node.setup_project(pj, LocalProfile.player_id)
			_site_nodes[pid] = node
		else:
			node.project = pj
			node.refresh(LocalProfile.player_id)
		node._interactable.actions = _site_actions(pj)
	ground.queue_redraw()
	if traffic:
		traffic.setup(self, data, objects)
		traffic._day = -1          # re-plan the day on the new road network


func _site_actions(pj: Dictionary) -> Array:
	var out: Array = []
	var admin := LocalProfile.player_id in WorldAuthority.admins_of(record)
	if pj["stage"] == "planned" and admin:
		out.append({"id": "prop:approve:" + str(pj["id"]), "label": "Bauantrag genehmigen"})
	if float(pj["hours_done"]) <= 0.0 and (str(pj["owner"]) == "player:" + LocalProfile.player_id or admin):
		out.append({"id": "prop:cancel:" + str(pj["id"]), "label": "Bauvorhaben zurückziehen"})
	return out


func _property_actions(bid: String) -> Array:
	var out: Array = []
	var parcel := PropertyCore.parcel_of(record, bid)
	if parcel.is_empty():
		return out
	var mine := str(parcel["owner"]) == "player:" + LocalProfile.player_id
	var e := PropertyCore.built_entry(record, bid)
	if mine and (bid == "bld_player_home" or str(e.get("type", "")) in ["house", "apartment"]) and record.get("property", {}).get("player_home", {}).get(LocalProfile.player_id, "bld_player_home") != bid:
		out.append({"id": "prop:move_in", "label": "Hier einziehen"})
	if not e.is_empty() and (mine or (parcel["owner"] == "settlement" and LocalProfile.player_id in WorldAuthority.admins_of(record))):
		out.append({"id": "prop:demolish", "label": "Abreißen"})
	return out


func _property_action(interaction_id: String, action_id: String) -> void:
	var parts := action_id.split(":")
	var cmd := {"settlement_id": record.get("settlement_id", ""), "payload": {}}
	match parts[1]:
		"approve", "cancel":
			cmd["kind"] = "approve_construction" if parts[1] == "approve" else "cancel_construction"
			cmd["payload"]["project"] = parts[2]
		"move_in", "demolish":
			cmd["kind"] = parts[1]
			cmd["payload"]["building"] = interaction_id.trim_suffix(":door")
		_:
			return
	var res: Dictionary = WorldState.client.submit(cmd) if WorldState.client else {"ok": false, "reason": "offline"}
	EventBus.toast_requested.emit({"approve": "Genehmigt – die Bauleute beginnen.", "cancel": "Bauvorhaben zurückgezogen.", "move_in": "Du wohnst jetzt hier.", "demolish": "Abgerissen."}[parts[1]] if res.get("ok", false) else "Nicht möglich: " + str(res.get("reason", "")))
	if parts[1] == "demolish" and res.get("ok", false):
		sim.rebuild_nav()
	sync_property()
	_emit_wallet()
	persist()


# --- vehicles and traffic (docs/VEHICLES_AND_TRAFFIC.md) ------------------------

var traffic: Traffic
var _my_vehicles: Dictionary = {}      # "car" / "bicycle" -> Vehicle (parked or driven)


func is_driving() -> bool:
	return player != null and player.is_driving()


func _setup_traffic() -> void:
	traffic = Traffic.new()
	traffic.name = "Traffic"
	add_child(traffic)
	traffic.setup(self, data, objects)
	_spawn_my_vehicles()
	if not EventBus.vehicle_owned.is_connected(_on_vehicle_owned):
		EventBus.vehicle_owned.connect(_on_vehicle_owned)
	if player and not player.drive_exit_requested.is_connected(_exit_vehicle):
		player.drive_exit_requested.connect(_exit_vehicle)


func _on_vehicle_owned(_kind: String) -> void:
	_spawn_my_vehicles()


## The player's own vehicles (bought, Phase 6) stand where they were parked.
func _spawn_my_vehicles() -> void:
	var inv := EconomyCore.inventory(record, LocalProfile.player_id)
	var saved: Dictionary = record.get("vehicles", {}).get(LocalProfile.player_id, {})
	for item in ["car", "bicycle"]:
		if int(inv.get(item, 0)) <= 0 or _my_vehicles.has(item):
			continue
		var v := Vehicle.create(str(Vehicle.data()["player"][item]))
		var sp: Dictionary = saved.get(item, {})
		if sp.has("pos"):
			v.global_position = Vector2(float(sp["pos"][0]), float(sp["pos"][1]))
			v.set_heading(Vector2(float(sp["dir"][0]), float(sp["dir"][1])))
		else:
			_default_parking(v, item)
		var r := 34.0 if item == "car" else 18.0
		var poly := PackedVector2Array()
		for i in 10:
			var a := TAU * i / 10
			poly.append(Vector2(cos(a) * r, sin(a) * r * 0.6))
		var it := Interactable.create("veh:" + item, "Dein " + v.label() if item == "car" else "Dein Fahrrad", poly)
		it.text = "Dein eigenes Fahrzeug.\n\n[i]%s[/i]" % ("Fährt auf Straßen und Plätzen. Aussteigen: Aktionstaste." if item == "car" else "Fährt auf Wegen, Straßen, Plätzen und Wiesen. Absteigen: Aktionstaste.")
		it.actions = [{"id": "vehicle:enter:" + item, "label": "Einsteigen und fahren" if item == "car" else "Aufsteigen und fahren"}]
		it.approach_offset = Vector2(0, 14)
		v.add_child(it)
		objects.add_child(v)
		_my_vehicles[item] = v


func _default_parking(v: Vehicle, item: String) -> void:
	var home := {}
	for b in data.buildings:
		if str(b.get("id", "")) == "bld_player_home":
			home = b
	var c := Traffic.road_near(traffic.road, home) if not home.is_empty() and not traffic.road.is_empty() else Vector2i(-1, -1)
	if c.x < 0:
		v.global_position = player.global_position + Vector2(40, 12)
		return
	var along := Vector2(1, 0) if traffic.road.has(c + Vector2i(1, 0)) or traffic.road.has(c - Vector2i(1, 0)) else Vector2(0, 1)
	var side := Vector2(-along.y, along.x) * (0.36 if item == "car" else 0.62)
	var g := Vector2(c) + Vector2(0.5, 0.5) + side
	# park on the side of the road that faces the house
	var hc: Vector2 = home.get("grid_v", Vector2.ZERO) + home.get("footprint_v", Vector2(2, 2)) * 0.5
	if (Vector2(c) + Vector2(0.5, 0.5) - side).distance_to(hc) < g.distance_to(hc):
		g = Vector2(c) + Vector2(0.5, 0.5) - side
	v.global_position = Iso.grid_to_world(g)
	v.set_heading(Iso.grid_to_world(along) - Iso.grid_to_world(Vector2.ZERO))


func _drive_allowed(p: Vector2, item: String) -> bool:
	var g := Iso.world_to_grid(p)
	var x := int(floor(g.x))
	var y := int(floor(g.y))
	if not data.in_bounds(x, y):
		return false
	var tile := data.get_tile(x, y)
	if item == "car":
		return tile in Vehicle.data()["player"]["car_tiles"]
	return not tile in Vehicle.data()["player"]["bicycle_blocked"]


func _enter_vehicle(item: String) -> void:
	if is_driving() or interior != null or not _my_vehicles.has(item):
		return
	var v: Vehicle = _my_vehicles[item]
	for c in v.get_children():
		if c is Interactable:
			(c as Interactable).monitorable = false
			(c as Interactable).visible = false
	player.cancel_move_target()
	player.global_position = v.global_position
	v.get_parent().remove_child(v)
	player.add_child(v)
	player.move_child(v, 0)              # the rider is drawn over the bicycle
	v.position = Vector2.ZERO
	v.set_meta("item", item)
	player.drive = {"speed": v.speed(), "vehicle": v, "allowed": func(p: Vector2) -> bool: return _drive_allowed(p, item)}
	var rig: CharacterRig = player._visual.rig
	if item == "car":
		player._visual.visible = false
	elif rig:
		player._visual.position = Vector2(0, -9)
		rig.play("sit_down", true)
	EventBus.toast_requested.emit("Du fährst. Zum %s die Aktionstaste." % ("Aussteigen" if item == "car" else "Absteigen"))


func _exit_vehicle() -> void:
	if not is_driving():
		return
	var v: Vehicle = player.drive["vehicle"]
	var item := str(v.get_meta("item", "car"))
	player.drive = {}
	var pos := player.global_position
	player.remove_child(v)
	objects.add_child(v)
	v.global_position = pos
	v.moving = false
	for c in v.get_children():
		if c is Interactable:
			(c as Interactable).monitorable = true
			(c as Interactable).visible = true
	player._visual.visible = true
	player._visual.position = Vector2.ZERO
	if player._visual.rig:
		player._visual.rig.play("idle", true)
	# step out to the side (pavement)
	var side := Vector2(-v.heading.y, v.heading.x) * 26.0
	player.global_position = pos + side
	if not record.has("vehicles"):
		record["vehicles"] = {}
	var mine: Dictionary = record["vehicles"].get(LocalProfile.player_id, {})
	mine[item] = {"pos": [snappedf(pos.x, 0.1), snappedf(pos.y, 0.1)], "dir": [snappedf(v.heading.x, 0.001), snappedf(v.heading.y, 0.001)]}
	record["vehicles"][LocalProfile.player_id] = mine
	persist()


func _emit_wallet() -> void:
	if record.has("economy"):
		var inv := EconomyCore.inventory(record, LocalProfile.player_id)
		var things: Array = []
		for k in inv:
			things.append("%s ×%d" % [EconomyCore.cfg()["items"].get(k, {}).get("label", k), int(inv[k])])
		EventBus.wallet_changed.emit("Guthaben: %s%s" % [EconomyCore.fmt(EconomyCore.balance(record, EconomyCore.player_account(LocalProfile.player_id))), ("\n" + ", ".join(PackedStringArray(things))) if not things.is_empty() else ""])


func _on_interaction_action(interaction_id: String, action_id: String) -> void:
	if action_id.begins_with("admin_") and sim and WorldState.client:
		var cmd := SettlementReport.admin_command(record, action_id)
		if not cmd.is_empty():
			var res := WorldState.client.submit(cmd)
			EventBus.toast_requested.emit("Die Verwaltung hat entschieden." if res.get("ok", false) else "Abgelehnt: " + str(res.get("reason", "")))
			persist()
		return
	if action_id.begins_with("prop:"):
		_property_action(interaction_id, action_id)
		return
	if action_id.begins_with("vehicle:enter:"):
		_enter_vehicle(action_id.get_slice(":", 2))
		return
	if action_id.begins_with("eco:") and sim:
		_eco_action(interaction_id.trim_suffix(":door"), action_id)
		return
	if action_id.begins_with("gift:") and sim and _npc_by_id.has(interaction_id):
		var resg := WorldState.client.submit({"kind": "give_gift", "settlement_id": record.get("settlement_id", ""), "payload": {"npc_id": interaction_id, "item": action_id.get_slice(":", 1), "name": LocalProfile.display_name}}) if WorldState.client else {}
		var ng: Npc = _npc_by_id[interaction_id]
		ng.rig.play("greet", true)
		ng.refresh_card(sim, int(GameClock.get_utc_unix()), _names, str(resg.get("result", {}).get("line", resg.get("reason", ""))))
		EventBus.interaction_opened.emit(ng._interactable.to_info())
		_emit_wallet()
		persist()
		return
	if action_id == "enter":
		enter_building(interaction_id.trim_suffix(":door"))
		return
	if action_id == "leave":
		leave_building()
		return
	if action_id == "stairs_up" or action_id == "stairs_down":
		change_floor(1 if action_id == "stairs_up" else -1)
		return
	if action_id != "talk" and not action_id.begins_with("talk:"):
		# object interaction: the player plays the action's clip (shared
		# library with the NPCs); sit/lie take the position first
		var a := ActionLibrary.get_action(action_id)
		if a.has("opens") and a["opens"] == "town_hall" and building_nodes.has("bld_town_hall"):
			var b: Building = building_nodes["bld_town_hall"]
			_refresh_building_card(b._interactable)
			EventBus.interaction_opened.emit(b._interactable.to_info())
		var it := _last_interactable
		if not a.is_empty() and it and is_instance_valid(it):
			var point = it.get_meta("pose_point", null)
			if point is Vector2:
				point = it.get_parent().to_global(point) if it.get_parent() is Node2D and it.get_meta("pose_local", true) else point
			if a.has("pose") and not point is Vector2:
				point = it.global_position
			player.perform(a, it.global_position, point)
		return
	if not _npc_by_id.has(interaction_id) or sim == null:
		player.perform({"clip": "greet"}, player.global_position + Vector2(0, -10))
		return
	var t := int(GameClock.get_utc_unix())
	var n: Npc = _npc_by_id[interaction_id]
	player.perform({"clip": "greet"}, n.global_position)
	n.rig.play("talk" if action_id != "talk" else "greet", true)
	var topic := action_id.get_slice(":", 1) if action_id.begins_with("talk:") else "chat"
	# conversations are commands to the world authority (Phase 5; server-capable)
	var res := {}
	if WorldState.client:
		res = WorldState.client.submit({"kind": "talk", "settlement_id": record.get("settlement_id", ""),
			"payload": {"npc_id": interaction_id, "topic": topic, "name": LocalProfile.display_name, "after": _dialog_after.get(interaction_id, "")}})
	if res.get("ok", false) and res.has("result"):
		var line := str(res["result"]["line"])
		if topic == "farewell":
			EventBus.toast_requested.emit(line)
			_dialog_after.erase(interaction_id)
			n.refresh_card(sim, t, _names)
			persist()
			return
		_dialog_after[interaction_id] = topic
		n.refresh_card(sim, t, _names, line, res["result"].get("next", []))
	else:
		sim.player_talk(interaction_id, t)
		n.refresh_card(sim, t, _names)
	EventBus.interaction_opened.emit(n._interactable.to_info())     # the dialogue goes on in the panel
	persist()


var _dialog_after: Dictionary = {}       # npc id -> the topic answered last (follow-ups)
var _initiative_left := 0.0


## People who know you (or wait for your promised help) start a conversation
## when you pass by: they wave, say their opener, and the card shows it.
func _npc_initiative() -> void:
	_initiative_left -= 0.25
	if _initiative_left > 0.0 or interior or sim == null or player == null:
		return
	_initiative_left = 1.5
	var t := int(GameClock.get_utc_unix())
	var day := SettlementCore.day_index(t, sim.offset_min())
	for id in _npc_by_id:
		var n: Npc = _npc_by_id[id]
		if not n.is_present() or n.global_position.distance_to(player.global_position) > 90.0:
			continue
		var why := SocialCore.wants_to_talk(sim.record, n.record, "player:" + LocalProfile.player_id, day)
		if why == "":
			continue
		n.rig.play("greet", true)
		n.refresh_card(sim, t, _names)
		var first := str(n.record.get("name", "")).get_slice(" ", 0)
		var opener := n._interactable.text.get_slice("[/i]", 0).trim_prefix("[i]")
		EventBus.toast_requested.emit("%s: %s" % [first, opener] if why != "introduce" else opener)
		return


# --- interiors: entering and leaving buildings ----------------------------------

var interior: InteriorScene
var _inside_bid := ""
var _outside_bounds := Rect2()
var _outside_zoom := Vector2.ONE
var _door_busy := false
const INTERIOR_OFFSET := Vector2(0, 60000)   # interiors live far below the town


## The player opens the door (clip event), the door swings open, the player
## steps through and fades; the interior is loaded and the player stands
## inside the entrance; the outside door closes behind.
func enter_building(bid: String) -> void:
	if _door_busy or interior != null or not building_nodes.has(bid):
		return
	if is_driving():
		EventBus.toast_requested.emit("Erst aussteigen – dann kannst du hineingehen.")
		return
	var b: Building = building_nodes[bid]
	var ikey := interior_key(bid)
	if ikey == "" or not InteriorScene.layout_available(ikey):
		EventBus.toast_requested.emit("Dieser Innenraum folgt später.")
		return
	_door_busy = true
	player.input_enabled = false
	var door := b.door_world_point("main")
	player._face_towards(door)
	var rig: CharacterRig = player._visual.rig
	if rig:
		rig.play("open_door", true)
	await get_tree().create_timer(0.3).timeout          # hand reaches the door (clip event frame)
	var tw := create_tween()
	tw.tween_method(func(v: float) -> void: player_door[bid] = v, 0.0, 1.0, 0.25)
	await tw.finished
	var tw2 := create_tween().set_parallel(true)
	tw2.tween_property(player, "global_position", door + Vector2(0, -4), 0.45)
	tw2.tween_property(player, "modulate:a", 0.0, 0.45)
	if rig:
		rig.play("walk")
	await tw2.finished
	# the room
	_open_interior(ikey, bid)
	_outside_return = b.door_world_point("main") + Vector2(0, 26)
	objects.visible = false
	ground.visible = false
	surroundings.visible = false
	ground_lights.visible = false

	var tw3 := create_tween().set_parallel(true)
	tw3.tween_property(player, "modulate:a", 1.0, 0.35)
	tw3.tween_method(func(v: float) -> void: player_door[bid] = v, 1.0, 0.0, 0.4)
	await tw3.finished
	player_door.erase(bid)
	player.input_enabled = true
	_door_busy = false


var _outside_return := Vector2.ZERO


## Prosperity 0..1 for the furnishing variant (until the economy exists,
## Phase 6: from the population and the stock of food).
## The persistent interior of a building: generated once from its real
## footprint, type, a seed and the prosperity at that time, then stored in the
## settlement record (record.interiors) – entering again shows the same rooms.
## A new generator version (or later a rebuilt footprint, Phase 7) makes a new one.
func interior_key(bid: String) -> String:
	var ints: Dictionary = record.get("interiors", {})
	var known: Dictionary = ints.get(bid, {})
	if not known.is_empty() and int(known.get("v", 0)) == InteriorGenerator.VERSION:
		return str(known["key"])
	var entry: Dictionary = {}
	for e in data.buildings:
		if e.get("id", "") == bid:
			entry = e
	var type := InteriorGenerator.type_for_building(str(entry.get("type", "")), entry)
	if type == "":
		return ""
	var spec := Building.footprint_spec(str(entry.get("type", "")), entry)
	var key := InteriorGenerator.key_for_building(type, entry.get("footprint_v", Vector2.ONE), spec,
		SettlementCore.mix(str(record.get("settlement_id", "")) + "#" + bid) % 1000000, _interior_wealth(), int(entry.get("storeys", 0)))
	ints[bid] = {"key": key, "v": InteriorGenerator.VERSION}
	record["interiors"] = ints
	return key


## Builds the interior for a key (also another floor of the same building).
func _open_interior(ikey: String, bid: String) -> void:
	if interior:
		interior.queue_free()
	interior = InteriorScene.create(ikey, _staff_on_duty(bid) if not ikey.contains(":f") else [], SettlementCore.mix(str(record.get("settlement_id", "")) + "#" + bid), _interior_wealth())
	interior.position = INTERIOR_OFFSET
	add_child(interior)
	_inside_bid = bid
	player.reparent(interior.objects)
	player.position = interior.spawn_point
	player.move_y_scale = InteriorScene.MOVE_Y_SCALE
	player._visual.scale = Vector2.ONE * InteriorScene.PERSON_SCALE
	player.facing = Iso.facing_index(Vector2(0, -1))     # looking into the room
	if _outside_bounds == Rect2():
		_outside_bounds = camera.bounds
		_outside_zoom = camera.zoom
	camera.bounds = interior.bounds()
	camera.fit_view = true
	camera.make_current()
	camera.snap_to_target()


## Stairs inside a generated building: the same building, another floor.
func change_floor(step: int) -> void:
	if interior == null:
		return
	var key: String = interior.key
	var storeys := int(interior.layout.get("storeys", 1))
	var f := clampi(int(interior.layout.get("floor", 0)) + step, 0, storeys - 1)
	if f == int(interior.layout.get("floor", 0)):
		return
	var bid := _inside_bid
	player.reparent(self)
	_open_interior(InteriorGenerator.with_floor(key, f), bid)
	if f == 0 and interior.layout.has("stairs_rect"):
		# back down: at the foot of the stairs
		var sr: Array = interior.layout["stairs_rect"]
		player.position = Vector2(float(sr[0]) + float(sr[2]) * 0.5, float(sr[1]) + float(sr[3]) - 0.6) * InteriorScene.T
	EventBus.toast_requested.emit(str(interior.layout.get("label", "")))


func _interior_wealth() -> float:
	var w := EconomyCore.wealth(record)       # Phase 6: savings of the households
	if w >= 0.0:
		return w
	var pop := SettlementCore.alive_npcs(record).size() if record.has("npcs") else 10
	var stocks: Dictionary = record.get("core", {}).get("stocks", {})
	var food_days := float(stocks.get("food", 0.0)) / maxf(1.0, float(pop))
	return clampf(0.25 + 0.4 * minf(1.0, pop / 40.0) + 0.3 * clampf(food_days / 20.0, 0.0, 1.0), 0.0, 1.0)


func leave_building() -> void:
	if _door_busy or interior == null:
		return
	_door_busy = true
	player.input_enabled = false
	var rig: CharacterRig = player._visual.rig
	player._face_towards(interior.to_global(interior.exit_point))
	if rig:
		rig.play("open_door", true)
	await get_tree().create_timer(0.3).timeout
	var tw := create_tween().set_parallel(true)
	tw.tween_property(player, "position", interior.exit_point, 0.4)
	tw.tween_property(player, "modulate:a", 0.0, 0.4)
	await tw.finished
	var bid := _inside_bid
	var b: Building = building_nodes.get(bid)
	objects.visible = true
	ground.visible = true
	surroundings.visible = true
	ground_lights.visible = true
	player.reparent(objects)
	player.move_y_scale = Iso.MOVE_Y_SCALE
	player._visual.scale = Vector2.ONE
	var door := b.door_world_point("main") if b else _outside_return
	player.global_position = door + Vector2(0, -2)
	camera.bounds = _outside_bounds
	_outside_bounds = Rect2()
	camera.fit_view = false
	camera.make_current()
	camera.snap_to_target()
	interior.queue_free()
	interior = null
	_inside_bid = ""
	player_door[bid] = 1.0
	player.facing = 6
	if rig:
		rig.play("walk")
	var tw2 := create_tween().set_parallel(true)
	tw2.tween_property(player, "modulate:a", 1.0, 0.3)
	tw2.tween_property(player, "global_position", _outside_return, 0.45)
	await tw2.finished
	if rig:
		rig.play("idle")
	var tw3 := create_tween()
	tw3.tween_method(func(v: float) -> void: player_door[bid] = v, 1.0, 0.0, 0.35)
	await tw3.finished
	player_door.erase(bid)
	player.input_enabled = true
	_door_busy = false


func is_inside() -> bool:
	return interior != null


## People whose shift at this building is running right now (duty roster).
func _staff_on_duty(bid: String) -> Array:
	var out := []
	if sim == null:
		return out
	var t := int(GameClock.get_utc_unix())
	for r in sim.roster:
		var sh: Array = NpcBrain.next_shift(r, t, sim._ctx.get(r["npc_id"], {}))
		if sh.is_empty() or str(sh[2]) != bid or int(sh[0]) > t:
			continue
		var info := sim.render_info(r["npc_id"], float(t))
		if info.get("walking", false):
			continue
		out.append({"npc_id": r["npc_id"], "name": r.get("name", ""), "appearance": r.get("appearance", {}),
			"role_label": str(r.get("profession", {}).get("title", "")), "text": "Im Dienst: " + sim.schedule_text(r, t)})
		if out.size() >= 2:
			break
	return out


# --- occlusion: keep the player visible behind buildings and trees ---------

const OCCLUDER_SHADER := preload("res://shaders/occluder.gdshader")
const OCCLUSION_FADE_SPEED := 6.0
var _occluder_material: ShaderMaterial
## [node, current strength]
var _occluders: Array = []


func _setup_occlusion() -> void:
	_occluder_material = ShaderMaterial.new()
	_occluder_material.shader = OCCLUDER_SHADER
	for n in objects.get_children():
		if n is Building or (n is Prop and (n as Prop).is_occluder()):
			n.occluder_item().material = _occluder_material
			if n is Building:
				for d in (n as Building)._doors.values():
					(d["sprite"] as Sprite2D).material = _occluder_material   # doors fade with the building
			_occluders.append([n, 0.0])


## An object hides the player when it is drawn after the player (its sort
## position is further front) and its picture overlaps the player's body.
func is_occluding(n: Node2D) -> bool:
	if player == null:
		return false
	if n.global_position.y <= player.global_position.y:
		return false
	var body := Rect2(player.global_position + Vector2(-12, -58), Vector2(24, 58))
	return n.occluder_rect().grow(-4.0).intersects(body)


func _update_occlusion(delta: float) -> void:
	if player == null or _occluder_material == null:
		return
	_occluder_material.set_shader_parameter("player_pos", player.global_position + Vector2(0, -26))
	for entry in _occluders:
		var n: Node2D = entry[0]
		var target := 1.0 if is_occluding(n) else 0.0
		var s: float = entry[1]
		if is_equal_approx(s, target):
			continue
		s = move_toward(s, target, delta * OCCLUSION_FADE_SPEED)
		entry[1] = s
		var item: CanvasItem = n.occluder_item()
		item.modulate.a = 1.0 - 0.5 * s


func occlusion_strength(n: Node2D) -> float:
	for entry in _occluders:
		if entry[0] == n:
			return entry[1]
	return 0.0
