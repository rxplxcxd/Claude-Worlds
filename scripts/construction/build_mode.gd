class_name BuildMode
extends CanvasLayer
## Build mode of Phase 7 (docs/CONSTRUCTION_SYSTEM.md §6): choose a kind,
## tap a place (green = possible, red = the reason is shown), choose the
## variant, confirm. The plan is a command to the world authority; the
## builders of the settlement build it over the next days.

signal closed

const CATEGORIES := [["wohnen", "Wohnen"], ["laden", "Läden"], ["gastro", "Gastronomie"], ["gewerbe", "Gewerbe"], ["oeffentlich", "Öffentlich"], ["kultur", "Kultur"], ["gruen", "Grün"], ["verkehr", "Verkehr"]]

var scene: Node                   # SettlementScene
var kind := ""
var variant := 0
var cell := Vector2i(-1, -1)
var for_community := false
var _panel: PanelContainer
var _cats: HBoxContainer
var _list: HBoxContainer
var _info: RichTextLabel
var _actions: HBoxContainer
var _ghost: SiteNode
var _category := "wohnen"


func _ready() -> void:
	layer = 6
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", UiTheme.panel_style(UiTheme.BG_SOLID))
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_panel.add_child(box)
	var head := HBoxContainer.new()
	box.add_child(head)
	var title := Label.new()
	title.text = "Bauen"
	title.add_theme_font_size_override("font_size", 20)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	if scene and LocalProfile.player_id in WorldAuthority.admins_of(scene.record):
		var comm := CheckButton.new()
		comm.text = "für die Gemeinde"
		comm.focus_mode = Control.FOCUS_NONE
		comm.toggled.connect(func(on: bool) -> void:
			for_community = on
			_update_info())
		head.add_child(comm)
	var close := Button.new()
	close.text = "×"
	close.custom_minimum_size = Vector2(44, 40)
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(stop)
	head.add_child(close)
	var cs := ScrollContainer.new()
	cs.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	cs.custom_minimum_size = Vector2(0, 44)
	box.add_child(cs)
	_cats = HBoxContainer.new()
	cs.add_child(_cats)
	for c in CATEGORIES:
		var b := Button.new()
		b.text = c[1]
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(func() -> void: _show_category(c[0]))
		_cats.add_child(b)
	var ls := ScrollContainer.new()
	ls.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	ls.custom_minimum_size = Vector2(0, 62)
	box.add_child(ls)
	_list = HBoxContainer.new()
	_list.add_theme_constant_override("separation", 6)
	ls.add_child(_list)
	_info = RichTextLabel.new()
	_info.bbcode_enabled = true
	_info.fit_content = true
	_info.custom_minimum_size = Vector2(0, 40)
	box.add_child(_info)
	_actions = HBoxContainer.new()
	_actions.add_theme_constant_override("separation", 6)
	box.add_child(_actions)
	get_viewport().size_changed.connect(_layout)
	_show_category(_category)
	_layout.call_deferred()
	# the map can be dragged freely while building
	if scene and scene.camera:
		scene.camera.free_pan = true


func _layout() -> void:
	# bottom-left, leaving the right column (map, zoom, the action button) free
	var vs := get_viewport().get_visible_rect().size
	var w := maxf(320.0, vs.x - 190.0)
	_info.custom_minimum_size = Vector2(w - 24.0, 40)
	_panel.size = Vector2(w, 0)
	var h := _panel.get_combined_minimum_size().y
	_panel.size = Vector2(w, h)
	_panel.position = Vector2(8.0, vs.y - h - 8.0)


func _show_category(cat: String) -> void:
	_category = cat
	for i in _cats.get_child_count():
		(_cats.get_child(i) as Button).button_pressed = CATEGORIES[i][0] == cat
	for c in _list.get_children():
		c.queue_free()
	var pop := PropertyCore.population(scene.record)
	if cat == "verkehr":
		_add_kind_button("road", PropertyCore.catalog()["road"], pop)
	var ks: Array = PropertyCore.catalog()["kinds"].keys()
	ks.sort_custom(func(a, b): return int(PropertyCore.kind(a).get("cents", 0)) < int(PropertyCore.kind(b).get("cents", 0)))
	for k in ks:
		var spec := PropertyCore.kind(k)
		if str(spec.get("category", "")) == cat:
			_add_kind_button(k, spec, pop)
	_update_info()
	_layout.call_deferred()


func _add_kind_button(k: String, spec: Dictionary, pop: int) -> void:
	var b := Button.new()
	var need := int(spec.get("min_population", 0))
	b.text = "%s\n%s" % [spec.get("label", k), EconomyCore.fmt(int(spec.get("cents", 0))) if pop >= need else "ab %d Einw." % need]
	b.disabled = pop < need
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(118, 56)
	b.add_theme_font_size_override("font_size", 13)
	b.pressed.connect(func() -> void: choose(k))
	_list.add_child(b)


func choose(k: String) -> void:
	kind = k
	variant = PropertyCore.style_variant(scene.record, k) if k != "road" else 0
	if cell.x < 0:
		cell = _cell_near_player()
	_update_ghost()


func _cell_near_player() -> Vector2i:
	var g := Iso.world_to_grid(scene.player.global_position)
	return Vector2i(int(floor(g.x)) + 1, int(floor(g.y)) + 1)


## Called by the scene for taps on the map while the build mode is open.
func tap_world(world: Vector2) -> void:
	if kind == "":
		return
	var g := Iso.world_to_grid(world)
	var fp := PropertyCore.footprint_of(kind, variant)
	cell = Vector2i(int(floor(g.x - fp.x * 0.5 + 0.5)), int(floor(g.y - fp.y * 0.5 + 0.5)))
	_update_ghost()


func _update_ghost() -> void:
	if _ghost:
		_ghost.queue_free()
		_ghost = null
	if kind != "" and cell.x >= 0:
		var why := PropertyCore.check_place(scene.record, scene.data, kind, variant, cell)
		_ghost = SiteNode.new()
		scene.objects.add_child(_ghost)
		_ghost.setup_ghost(kind, variant, cell, why == "")
		if scene.camera:
			scene.camera.free_pan = true
			# keep the plot above the build panel
			var zoom: float = scene.camera.zoom.y if scene.camera.zoom.y > 0.0 else 1.0
			scene.camera.global_position = _ghost.global_position + Vector2(0, _panel.size.y * 0.5 / zoom)
	_update_info()
	_layout.call_deferred()


func _update_info() -> void:
	for c in _actions.get_children():
		c.queue_free()
	if kind == "":
		_info.text = "Wähle, was gebaut werden soll. Gebaut wird von den Bauleuten des Bauhofs mit Baumaterial aus dem Lager."
		return
	var spec: Dictionary = PropertyCore.catalog()["road"] if kind == "road" else PropertyCore.kind(kind)
	var why := PropertyCore.check_place(scene.record, scene.data, kind, variant, cell) if cell.x >= 0 else "Tippe auf einen Platz."
	var p := PropertyCore.price(scene.record, scene.data, kind, variant, cell)
	var who := "die Gemeindekasse" if for_community else "du"
	var line := "[b]%s[/b] – Bau %s + Grundstück %s + Material %d (%s) = [b]%s[/b], zahlt %s. Bauzeit ≈ %d Arbeitsstunden." % [spec.get("label", kind), EconomyCore.fmt(int(p["build"])),
		EconomyCore.fmt(int(p["land"])) if not for_community else "–", int(p["materials"]), EconomyCore.fmt(int(p["materials_cents"])), EconomyCore.fmt(int(p["total"]) if not for_community else int(p["build"]) + int(p["materials_cents"])), who, int(p["hours"])]
	if spec.has("housing"):
		line += " Wohnraum für %s Personen." % str(spec["housing"])
	_info.text = line + ("\n[color=#ff8a80]%s[/color]" % why if why != "" else "\n[color=#a5d6a7]Hier kann gebaut werden. Ziehen bewegt die Karte, Tippen wählt den Platz.[/color]")
	var vs: Array = spec.get("variants", [])
	if vs.size() > 1:
		_btn("‹ Variante", func() -> void:
			variant = posmod(variant - 1, vs.size())
			_update_ghost())
		_btn("Variante ›", func() -> void:
			variant = posmod(variant + 1, vs.size())
			_update_ghost())
	var ok := _btn("Bauen", confirm)
	ok.disabled = why != ""
	_btn("Zurück", func() -> void:
		kind = ""
		_update_ghost())


func _btn(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 42)
	b.pressed.connect(cb)
	_actions.add_child(b)
	return b


func confirm() -> void:
	if kind == "" or cell.x < 0 or WorldState.client == null:
		return
	var res: Dictionary = WorldState.client.submit({"kind": "plan_construction", "settlement_id": scene.record.get("settlement_id", ""),
		"payload": {"kind": kind, "variant": variant, "grid": [cell.x, cell.y], "for_community": for_community}})
	if res.get("ok", false):
		var stage := str(res.get("result", {}).get("stage", ""))
		EventBus.toast_requested.emit("Bauvorhaben angelegt – %s." % ("die Bauleute beginnen" if stage == "site" else "die Verwaltung muss es noch genehmigen"))
		scene.sync_property()
		scene._emit_wallet()
		scene.persist()
		kind = ""
		cell = Vector2i(-1, -1)
		_update_ghost()
	else:
		EventBus.toast_requested.emit("Nicht möglich: " + str(res.get("reason", "")))


func stop() -> void:
	if _ghost:
		_ghost.queue_free()
	if scene and scene.camera:
		scene.camera.recenter()
	closed.emit()
	queue_free()
