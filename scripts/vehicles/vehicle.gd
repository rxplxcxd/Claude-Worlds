class_name Vehicle
extends Node2D
## A vehicle in the settlement (docs/VEHICLES_AND_TRAFFIC.md): body sprite in
## 4 road directions (front/back + mirrored), animated wheels while moving,
## flashing lights for emergency vehicles. Position = ground centre; the node
## is y-sorted with the other objects.

static var _data: Dictionary = {}

var kind := ""
var spec: Dictionary = {}
var family: Dictionary = {}
var heading := Vector2(1, 1)      # world direction
var moving := false
var lights_on := false
var _body: Sprite2D
var _wheels: Sprite2D
var _lights: Sprite2D
var _t := 0.0
var _side := ""
var _flip := false
var _fallback := false


static func data() -> Dictionary:
	if _data.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/vehicles/vehicles.json"))
		_data = d if d is Dictionary else {"families": {}, "kinds": {}}
	return _data


static func create(p_kind: String) -> Vehicle:
	var v := Vehicle.new()
	v.setup(p_kind)
	return v


func setup(p_kind: String) -> void:
	kind = p_kind
	spec = data()["kinds"].get(kind, data()["kinds"]["car1_red"])
	family = data()["families"].get(str(spec["family"]), {})
	_body = Sprite2D.new()
	_body.centered = false
	add_child(_body)
	if family.has("wheels"):
		_wheels = Sprite2D.new()
		_wheels.centered = false
		_wheels.hframes = 3
		add_child(_wheels)
	if spec.has("lights"):
		_lights = Sprite2D.new()
		_lights.centered = false
		_lights.hframes = 2
		_lights.visible = false
		add_child(_lights)
	_apply()


func label() -> String:
	return str(spec.get("label", "Fahrzeug"))


func speed() -> float:
	return float(family.get("speed", 400))


func is_bicycle() -> bool:
	return str(spec.get("family", "")) == "bicycle"


static var _metas: Dictionary = {}


static func _meta(path: String) -> Dictionary:
	if not _metas.has(path):
		var m = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}
		_metas[path] = m if m is Dictionary else {}
	return _metas[path]


static func _tex(path: String) -> Texture2D:
	return load(path) if ResourceLoader.exists(path) else null


func set_heading(dir: Vector2) -> void:
	if dir.length_squared() < 0.01:
		return
	heading = dir.normalized()
	_apply()


func _apply() -> void:
	# front: screen down-right; back: up-left; mirrored for the other two
	var side := "front" if heading.y >= 0.0 else "back"
	var flip := heading.x < 0.0 if side == "front" else heading.x > 0.0
	if side == _side and flip == _flip and _body.texture != null:
		return
	_side = side
	_flip = flip
	var body := str(spec.get("body", ""))
	var own := bool(family.get("own", false))
	var path := ("res://assets/vehicles/" + str(family.get("dir", "")) + "%s_%s.png" if own else "res://assets/penzilla/vehicles/%s_%s.png") % [body, side]
	var tex := _tex(path)
	_fallback = tex == null
	_body.texture = tex
	var anchor := Vector2(32, 48)
	if own:
		var meta := _meta("res://assets/vehicles/" + str(family.get("meta", "bicycle.json")))
		var a: Array = meta.get("files", {}).get("%s_%s.png" % [body, side], {}).get("anchor", [32, 48])
		anchor = Vector2(float(a[0]), float(a[1]))
	else:
		var a2: Array = family.get("anchor" if side == "front" else "anchor_back", [101, 146])
		anchor = Vector2(float(a2[0]), float(a2[1]))
	# files are at source scale x 0.5: world = file px x (WORLD_PER_SRC_PX / 0.5)
	var s := Iso.WORLD_PER_SRC_PX / 0.5
	for sp in [_body, _wheels, _lights]:
		if sp == null:
			continue
		sp.scale = Vector2(s, s)
		sp.flip_h = flip
	var w := float(tex.get_width()) if tex else 0.0
	var ax := (w - anchor.x) if flip else anchor.x
	_body.position = Vector2(-ax, -anchor.y) * s
	if _wheels:
		_wheels.texture = _tex("res://assets/penzilla/vehicles/wheels_%s%s.png" % [str(family["wheels"]), side])
		_wheels.position = _body.position
		_wheels.visible = _wheels.texture != null
	if _lights:
		_lights.texture = _tex("res://assets/penzilla/vehicles/lights_%s_%s.png" % [str(spec["lights"]), side])
		_lights.position = _body.position
	queue_redraw()


func set_lights(on: bool) -> void:
	lights_on = on
	if _lights:
		_lights.visible = on and _lights.texture != null


func _process(delta: float) -> void:
	_t += delta
	if _wheels and _wheels.visible and moving:
		_wheels.frame = int(_t * 14.0) % 3
	if _lights and _lights.visible:
		_lights.frame = int(_t * 5.0) % 2


## Placeholder only in builds without the licensed Penzilla files.
func _draw() -> void:
	if not _fallback:
		return
	var l := float(family.get("length_px", 60)) * 0.5
	var d := heading if heading.length_squared() > 0.0 else Vector2(1, 0.57)
	var n := Vector2(-d.y, d.x) * l * 0.45
	var pts := PackedVector2Array([d * l + n, d * l - n, -d * l - n, -d * l + n])
	for i in pts.size():
		pts[i].y *= Iso.MOVE_Y_SCALE * 1.4
		pts[i].y -= 8.0
	draw_colored_polygon(pts, Color("c8443a"))
	draw_polyline(pts + PackedVector2Array([pts[0]]), Color("2b0f2a"), 2.0)
