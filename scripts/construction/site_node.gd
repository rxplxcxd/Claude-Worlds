class_name SiteNode
extends Node2D
## A building site of Phase 7 (docs/CONSTRUCTION_SYSTEM.md):
##   planned – marked plot (pegs and tape), waiting for the permit,
##   site    – the Penzilla construction site (fence, cones, dirt),
##   shell   – the future building rises: its sprite shown as a pale shell
##             behind scaffolding lines, the site fence in front,
## then the regular Building replaces it. Also usable as the placement ghost
## of the build mode (ghost = true: tinted green / red).

var project: Dictionary = {}
var ghost := false
var valid := true
var _grid := Vector2i.ZERO
var _fp := Vector2i.ONE
var _site: Sprite2D
var _shell: Sprite2D
var _interactable: Interactable


static func sprite_for(path: String, anchor_src: Array, size_src: Array, bottom_world: Vector2, origin_world: Vector2) -> Sprite2D:
	if not ResourceLoader.exists(path):
		return null
	var tex: Texture2D = load(path)
	var sp := Sprite2D.new()
	sp.texture = tex
	sp.centered = false
	var file_scale := float(tex.get_width()) / float(size_src[0])
	sp.scale = Vector2.ONE * (Iso.WORLD_PER_SRC_PX / file_scale)
	sp.position = bottom_world - origin_world - Vector2(float(anchor_src[0]), float(anchor_src[1])) * Iso.WORLD_PER_SRC_PX
	return sp


func setup_project(pj: Dictionary, viewer_pid: String) -> void:
	project = pj
	_place(Vector2i(int(pj["grid"][0]), int(pj["grid"][1])), Vector2i(int(pj["footprint"][0]), int(pj["footprint"][1])))
	refresh(viewer_pid)


func setup_ghost(k: String, variant: int, grid: Vector2i, ok: bool) -> void:
	ghost = true
	valid = ok
	project = {"kind": k, "variant": variant, "stage": "ghost"}
	var fp := PropertyCore.footprint_of(k, variant)
	_place(grid, fp)
	_rebuild_sprites()
	modulate = Color(0.75, 1.0, 0.75, 0.82) if ok else Color(1.0, 0.55, 0.55, 0.75)
	queue_redraw()


func _place(grid: Vector2i, fp: Vector2i) -> void:
	_grid = grid
	_fp = fp
	position = Iso.grid_to_world(Vector2(grid) + Vector2(fp) * 0.5)


func refresh(viewer_pid: String) -> void:
	_rebuild_sprites()
	if not ghost:
		if _interactable == null:
			var corners := Iso.rect_corners(Vector2(_grid), Vector2(_fp))
			var poly := PackedVector2Array()
			for p in corners:
				poly.append(p - position)
			_interactable = Interactable.create("site:" + str(project["id"]), "Baustelle", poly)
			_interactable.verb = "Ansehen"
			add_child(_interactable)
		_interactable.title = PropertyCore.kind(str(project["kind"])).get("label", "Straße") if project["kind"] != "road" else "Straßenbau"
		_interactable.text = PropertyCore.project_text(project, viewer_pid)
	queue_redraw()


func _rebuild_sprites() -> void:
	for sp in [_site, _shell]:
		if sp:
			sp.queue_free()
	_site = null
	_shell = null
	var k := str(project["kind"])
	var stage := str(project.get("stage", "ghost"))
	var bottom := Iso.grid_to_world(Vector2(_grid) + Vector2(_fp))
	if k == "road":
		return
	var vs: Array = PropertyCore.kind(k).get("variants", [])
	if vs.is_empty():
		return
	var v: Dictionary = vs[posmod(int(project.get("variant", 0)), vs.size())]
	if stage in ["shell", "ghost"]:
		_shell = sprite_for(str(v["path"]), v["anchor_src"], v["size_src"], bottom, position)
		if _shell:
			_shell.modulate = Color(1, 1, 1, 1) if stage == "ghost" else Color(0.92, 0.88, 0.82, 0.55)
			add_child(_shell)
	if stage in ["site", "shell"]:
		var cs: Dictionary = PropertyCore.catalog().get("construction_sites", {}).get("%dx%d" % [_fp.x, _fp.y], {})
		if not cs.is_empty():
			_site = sprite_for(str(cs["path"]), cs["anchor_src"], cs["size_src"], bottom, position)
			if _site:
				add_child(_site)


func _draw() -> void:
	var corners := Iso.rect_corners(Vector2(_grid), Vector2(_fp))
	var poly := PackedVector2Array()
	for p in corners:
		poly.append(p - position)
	var stage := str(project.get("stage", "ghost"))
	if ghost or stage == "planned" or str(project.get("kind", "")) == "road":
		var col := Color(0.4, 0.95, 0.5, 0.35) if (not ghost or valid) else Color(1.0, 0.3, 0.3, 0.4)
		if str(project.get("kind", "")) == "road" and not ghost:
			col = Color(0.45, 0.42, 0.48, 0.55)
		draw_colored_polygon(poly, col)
		draw_polyline(poly + PackedVector2Array([poly[0]]), Color(1, 1, 1, 0.9) if valid else Color(1, 0.4, 0.4, 0.9), 2.0)
	if stage == "shell" and _shell:
		# scaffolding: vertical poles and planks in front of the shell
		var top := _shell.position.y + 10.0
		var w := _shell.texture.get_width() * _shell.scale.x
		var x0 := _shell.position.x + w * 0.12
		var x1 := _shell.position.x + w * 0.88
		var steps := 4
		for i in steps + 1:
			var x := lerpf(x0, x1, float(i) / steps)
			draw_line(Vector2(x, poly[2].y - 4.0), Vector2(x, top + 18.0), Color("6b4e3a"), 2.0)
		for j in 3:
			var y := lerpf(poly[2].y - 10.0, top + 24.0, float(j + 1) / 4.0)
			draw_line(Vector2(x0, y), Vector2(x1, y), Color("c9a26b"), 3.0)
