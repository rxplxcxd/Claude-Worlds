class_name ChatPanel
extends CanvasLayer
## Chat of the multiplayer test (docs/MULTIPLAYER_FOUNDATION.md §6): a small
## button at the top centre shows the connection state and unread lines; open,
## it shows the last lines of the settlement chat and an input line. The
## server cleans every line (length, control characters, blocked words) and
## limits the rate – the client only displays what the server sent.

const MAX_LINES := 40

var _button: Button
var _panel: PanelContainer
var _log: RichTextLabel
var _input: LineEdit
var _status := "Mehrspieler"
var _unread := 0
var _lines: Array = []


func _ready() -> void:
	layer = 11
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UiTheme.build()
	add_child(root)
	_button = Button.new()
	_button.name = "ChatButton"
	_button.focus_mode = Control.FOCUS_NONE
	_button.custom_minimum_size = Vector2(0, 40)
	_button.add_theme_font_size_override("font_size", 14)
	_button.pressed.connect(toggle)
	root.add_child(_button)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", UiTheme.panel_style(UiTheme.BG_SOLID))
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.visible = false
	root.add_child(_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_panel.add_child(box)
	_log = RichTextLabel.new()
	_log.bbcode_enabled = true
	_log.scroll_following = true
	_log.custom_minimum_size = Vector2(0, 150)
	_log.add_theme_font_size_override("normal_font_size", 14)
	box.add_child(_log)
	var row := HBoxContainer.new()
	box.add_child(row)
	_input = LineEdit.new()
	_input.placeholder_text = "Nachricht …"
	_input.max_length = 240
	_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input.custom_minimum_size = Vector2(0, 42)
	_input.text_submitted.connect(func(_t: String) -> void: _send())
	row.add_child(_input)
	var send := Button.new()
	send.text = "Senden"
	send.focus_mode = Control.FOCUS_NONE
	send.custom_minimum_size = Vector2(0, 42)
	send.pressed.connect(_send)
	row.add_child(send)
	EventBus.chat_line.connect(add_line)
	EventBus.multiplayer_status.connect(func(t: String, _on: bool) -> void:
		_status = t
		_update_button())
	get_viewport().size_changed.connect(_layout)
	_update_button()
	_layout.call_deferred()


func add_line(sender: String, text: String, own: bool) -> void:
	var col := "#a5d6a7" if own else "#90caf9"
	_lines.append("[color=%s][b]%s:[/b][/color] %s" % [col, sender.replace("[", "("), text.replace("[", "(")])
	if _lines.size() > MAX_LINES:
		_lines = _lines.slice(_lines.size() - MAX_LINES)
	_log.text = "\n".join(_lines)
	if not _panel.visible and not own:
		_unread += 1
	_update_button()


func toggle() -> void:
	_panel.visible = not _panel.visible
	if _panel.visible:
		_unread = 0
		_input.grab_focus()
	else:
		_input.release_focus()
	_update_button()
	_layout()


func is_open() -> bool:
	return _panel.visible


func _send() -> void:
	var t := _input.text.strip_edges()
	if t == "":
		return
	EventBus.chat_send_requested.emit(t)
	_input.text = ""


func _update_button() -> void:
	_button.text = "Chat" + (" (%d neu)" % _unread if _unread > 0 else "") + " · " + _status.trim_prefix("Mehrspieler: ")


func _layout() -> void:
	var vs := get_viewport().get_visible_rect().size
	_button.reset_size()
	_button.position = Vector2((vs.x - _button.size.x) * 0.5, 8)
	var w := clampf(vs.x - 420.0, 280.0, 520.0)
	_panel.size = Vector2(w, 0)
	_panel.reset_size()
	_panel.size.x = w
	_panel.position = Vector2((vs.x - w) * 0.5, 54)
