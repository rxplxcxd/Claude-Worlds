class_name DevPanel
extends PanelContainer
## Owner-only developer panel (docs/DEV_TOOLS.md). Opened from the menu once
## unlocked. Every change goes to the separate test world.

signal closed

var scene_provider: Callable          # () -> settlement scene or null
var _status: Label
var _body: VBoxContainer


func _ready() -> void:
	add_theme_stylebox_override("panel", UiTheme.panel_style(UiTheme.BG_SOLID))
	mouse_filter = Control.MOUSE_FILTER_STOP
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 8)
	add_child(outer)
	var head := HBoxContainer.new()
	outer.add_child(head)
	var title := Label.new()
	title.text = "Entwickler-Testwelt"
	title.add_theme_font_size_override("font_size", 22)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close := Button.new()
	close.text = "×"
	close.custom_minimum_size = Vector2(44, 44)
	close.pressed.connect(func() -> void:
		visible = false
		closed.emit())
	head.add_child(close)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_font_size_override("font_size", 13)
	outer.add_child(_status)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 6)
	scroll.add_child(_body)
	rebuild()


func rebuild() -> void:
	for c in _body.get_children():
		c.queue_free()
	var inside := DevTools.in_dev_world()
	_status.text = ("Du bist in der TESTWELT (getrennter Spielstand, Zeit +%d Tage). Die echte Welt bleibt unverändert." % int(GameClock.server_offset_seconds / 86400.0)) if inside else "Du bist in der echten Welt. Werkzeuge gibt es nur in der Testwelt – sie startet als Kopie deines aktuellen Stands."
	if not inside:
		_row("Testwelt", [["Testwelt öffnen", func(): _switch(true, false)], ["Neu aus echter Welt", func(): _switch(true, true)]])
		return
	var year := float(SettlementSim.load_config().get("demography", {}).get("days_per_year", 28)) * 86400.0
	_row("Zeit vorspulen", [["+1 h", func(): _do(DevTools.warp(3600, _scene()))], ["+1 Tag", func(): _do(DevTools.warp(86400, _scene()))], ["+1 Woche", func(): _do(DevTools.warp(7 * 86400, _scene()))]])
	_row("", [["+1 Jahr", func(): _do(DevTools.warp(year, _scene()))], ["+5 Jahre", func(): _do(DevTools.warp(5 * year, _scene()))]])
	_row("Gebäude (Alterung, Schäden)", [["neu", func(): _do(DevTools.set_all_buildings(_scene(), "01_neu"))], ["verwittert", func(): _do(DevTools.set_all_buildings(_scene(), "05_vernachlaessigt"))], ["überwuchert", func(): _do(DevTools.set_all_buildings(_scene(), "06_heruntergekommen"))]])
	_row("", [["beschädigt", func(): _do(DevTools.set_all_buildings(_scene(), "07_beschaedigt"))], ["schwer beschädigt", func(): _do(DevTools.set_all_buildings(_scene(), "08_schwer_beschaedigt"))], ["ausgebrannt", func(): _do(DevTools.set_all_buildings(_scene(), "09_ausgebrannt"))], ["restauriert", func(): _do(DevTools.set_all_buildings(_scene(), "12_restauriert"))]])
	_row("Versorgung", [["Essen leer", func(): _do(DevTools.set_value(_scene(), "food_empty"))], ["Essen voll", func(): _do(DevTools.set_value(_scene(), "food_full"))], ["Material leer", func(): _do(DevTools.set_value(_scene(), "materials_empty"))], ["Werkzeug leer", func(): _do(DevTools.set_value(_scene(), "tools_empty"))]])
	_row("Wirtschaft", [["+10.000 Kr", func(): _do(DevTools.set_value(_scene(), "money"))], ["Gemeindekasse leeren", func(): _do(DevTools.set_value(_scene(), "treasury_empty"))]])
	_row("Bevölkerung, Ereignisse", [["+3 Einwohner", func(): _do(DevTools.set_value(_scene(), "settlers"))], ["alle gesund", func(): _do(DevTools.set_value(_scene(), "heal"))], ["Brand auslösen", func(): _do(DevTools.set_value(_scene(), "fire"))]])
	_row("Tageszeit", [["Ansicht: Menü → Vorschau-Regler", func(): _do("Den Tageszeit-Regler findest du im Menü.")]])
	_row("Testwelt", [["Zurück zur echten Welt", func(): _switch(false, false)], ["Testwelt neu anlegen", func(): _switch(true, true)]])


func _scene() -> Node:
	return scene_provider.call() if scene_provider.is_valid() else null


func _row(title: String, buttons: Array) -> void:
	if title != "":
		var l := Label.new()
		l.text = title
		l.add_theme_font_size_override("font_size", 14)
		l.add_theme_color_override("font_color", UiTheme.ACCENT)
		_body.add_child(l)
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 6)
	_body.add_child(row)
	for b in buttons:
		var btn := Button.new()
		btn.text = str(b[0])
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(0, 42)
		btn.pressed.connect(b[1])
		row.add_child(btn)


func _do(msg: String) -> void:
	EventBus.toast_requested.emit(msg)
	rebuild()


## Switching worlds reloads the game so every system starts from the chosen world.
func _switch(to_dev: bool, fresh: bool) -> void:
	var sc := _scene()
	if sc and sc.has_method("persist"):
		sc.persist()
	if to_dev:
		DevTools.enter(fresh)
	else:
		DevTools.leave()
	get_tree().reload_current_scene()
