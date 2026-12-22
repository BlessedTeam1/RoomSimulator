extends CanvasLayer
## Autoload "Inventory": данные инвентаря + весь UI (хотбар снизу, панель по Tab).
## Управление: 1-6 / колесо мыши — выбор слота, Q — использовать, Tab — открыть список.

signal changed
signal selected_changed(slot: int)
signal item_used(item_id: String)

const SLOT_COUNT := 6
const SEL_COLOR := Color(1.0, 0.9, 0.45)
const IDLE_COLOR := Color(0.45, 0.45, 0.4)

# База предметов. Новый предмет = новая строка здесь.
const ITEMS := {
	"camera": {"name": "Camera", "desc": "Take photos of anomalies.", "color": Color(0.75, 0.78, 0.85), "max": 1, "consumable": false},
	"battery": {"name": "Battery", "desc": "Recharges the camera.", "color": Color(0.9, 0.8, 0.2), "max": 4, "consumable": true},
	"almond_water": {"name": "Almond Water", "desc": "Restores sanity.", "color": Color(0.85, 0.9, 0.7), "max": 3, "consumable": true},
	"key": {"name": "Key", "desc": "Opens a locked door.", "color": Color(0.8, 0.5, 0.2), "max": 1, "consumable": false},
	"diary": {"name": "Diary", "desc": "Your photos and notes.", "color": Color(0.6, 0.35, 0.3), "max": 1, "consumable": false},
}

var slots: Array = []   # null или {"id": String, "count": int}
var selected: int = 0

var _slot_nodes: Array = []
var _name_label: Label
var _toast_label: Label
var _panel: Control
var _list_label: Label
var _toast_tween: Tween
var _font: Font


func _ready() -> void:
	layer = 10
	slots.resize(SLOT_COUNT)
	slots.fill(null)
	_font = _make_font()
	_build_ui()
	changed.connect(_refresh)
	get_tree().scene_changed.connect(_sync_scene_visibility)
	_refresh()
	_sync_scene_visibility()


# Autoload остаётся активным между сценами, но UI инвентаря нужен только в игровом уровне.
func _sync_scene_visibility() -> void:
	var scene := get_tree().current_scene
	visible = scene != null and scene.scene_file_path != "res://MainMenu/main_menu.tscn"


# ---------- API ----------

## Добавляет предмет. Возвращает, сколько НЕ поместилось (0 = всё добавлено).
func add(id: String, count: int = 1) -> int:
	if count <= 0:
		return count
	if not ITEMS.has(id):
		push_warning("Inventory: неизвестный предмет '%s'" % id)
		return count
	var max_stack: int = ITEMS[id]["max"]
	var left: int = count
	# 1) докладываем в существующие стаки
	for i in SLOT_COUNT:
		if left <= 0:
			break
		var s = slots[i]
		if s != null and s["id"] == id and s["count"] < max_stack:
			var put: int = mini(left, max_stack - int(s["count"]))
			s["count"] += put
			left -= put
	# 2) занимаем пустые слоты
	for i in SLOT_COUNT:
		if left <= 0:
			break
		if slots[i] == null:
			var put: int = mini(left, max_stack)
			slots[i] = {"id": id, "count": put}
			left -= put
	if left < count:
		_show_toast("+ %s x%d" % [ITEMS[id]["name"], count - left])
		changed.emit()
	else:
		_show_toast("Inventory full")
	return left


func count_of(id: String) -> int:
	var total: int = 0
	for s in slots:
		if s != null and s["id"] == id:
			total += int(s["count"])
	return total


func has(id: String, count: int = 1) -> bool:
	return count_of(id) >= count


func remove(id: String, count: int = 1) -> bool:
	if count <= 0:
		return false
	if not ITEMS.has(id) or count_of(id) < count:
		return false
	var left: int = count
	for i in range(SLOT_COUNT - 1, -1, -1):
		if left <= 0:
			break
		var s = slots[i]
		if s != null and s["id"] == id:
			var take: int = mini(left, int(s["count"]))
			s["count"] -= take
			left -= take
			if s["count"] <= 0:
				slots[i] = null
	changed.emit()
	return true


func select(index: int) -> void:
	selected = wrapi(index, 0, SLOT_COUNT)
	selected_changed.emit(selected)
	_refresh()


func selected_item_id() -> String:
	var s = slots[selected]
	return "" if s == null else String(s["id"])


func use_selected() -> void:
	var s = slots[selected]
	if s == null:
		return
	var id: String = s["id"]
	item_used.emit(id)
	if ITEMS[id]["consumable"] and slots[selected] != null:
		s["count"] -= 1
		if s["count"] <= 0:
			slots[selected] = null
		changed.emit()


# ---------- ввод ----------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_TAB:
			_panel.visible = not _panel.visible
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_Q:
			use_selected()
		elif event.keycode == KEY_F10 and OS.is_debug_build():
			# дебаг: выдать набор предметов для теста
			add("camera")
			add("battery", 2)
			add("almond_water", 2)
			add("key")
		else:
			var idx: int = int(event.keycode) - int(KEY_1)
			if idx >= 0 and idx < SLOT_COUNT:
				select(idx)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			select(selected - 1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			select(selected + 1)


# ---------- UI ----------

func _make_font() -> Font:
	# Положи свой моно-шрифт сюда, чтобы совпадал со стилем заданий
	if ResourceLoader.exists("res://Fonts/hud.ttf"):
		return load("res://Fonts/hud.ttf")
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Share Tech Mono", "Consolas", "Courier New", "DejaVu Sans Mono", "monospace"])
	return f


func _make_label(font_size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 4)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func _make_style(bg: Color, border: Color, margin: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_content_margin_all(margin)
	return sb


func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# --- хотбар снизу по центру ---
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_bottom", 24)
	root.add_child(margin)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.size_flags_vertical = Control.SIZE_SHRINK_END
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 6)
	margin.add_child(col)

	_toast_label = _make_label(14)
	_toast_label.modulate.a = 0.0
	col.add_child(_toast_label)

	_name_label = _make_label(16)
	col.add_child(_name_label)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	col.add_child(row)
	for i in SLOT_COUNT:
		row.add_child(_make_slot(i))

	# --- панель со списком (Tab) ---
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(480, 0)
	panel.add_theme_stylebox_override("panel", _make_style(Color(0, 0, 0, 0.8), IDLE_COLOR, 16))
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.visible = false
	center.add_child(panel)
	_panel = panel

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(v)

	var title := _make_label(20)
	title.text = "Inventory"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	v.add_child(title)

	_list_label = _make_label(15)
	_list_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	v.add_child(_list_label)


func _make_slot(i: int) -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(64, 64)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := _make_style(Color(0, 0, 0, 0.55), IDLE_COLOR, 4)
	panel.add_theme_stylebox_override("panel", style)

	var icon := ColorRect.new()
	icon.custom_minimum_size = Vector2(34, 34)
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(icon)

	var num := _make_label(12)
	num.text = str(i + 1)
	num.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	panel.add_child(num)

	var cnt := _make_label(14)
	cnt.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cnt.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	panel.add_child(cnt)

	_slot_nodes.append({"style": style, "icon": icon, "count": cnt})
	return panel


func _refresh() -> void:
	var lines := PackedStringArray()
	for i in SLOT_COUNT:
		var n: Dictionary = _slot_nodes[i]
		var style: StyleBoxFlat = n["style"]
		var icon: ColorRect = n["icon"]
		var cnt: Label = n["count"]
		style.border_color = SEL_COLOR if i == selected else IDLE_COLOR
		var s = slots[i]
		if s == null:
			icon.visible = false
			cnt.text = ""
		else:
			var def: Dictionary = ITEMS[s["id"]]
			icon.visible = true
			icon.color = def["color"]
			cnt.text = str(s["count"]) if int(s["count"]) > 1 else ""
			lines.append("[%d] %s x%d - %s" % [i + 1, def["name"], s["count"], def["desc"]])
	if lines.is_empty():
		lines.append("(empty)")
	_list_label.text = "\n".join(lines)

	var sel = slots[selected]
	_name_label.text = "" if sel == null else String(ITEMS[sel["id"]]["name"])


func _show_toast(text: String) -> void:
	if _toast_label == null:
		return
	_toast_label.text = text
	_toast_label.modulate.a = 1.0
	if _toast_tween:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(1.5)
	_toast_tween.tween_property(_toast_label, "modulate:a", 0.0, 0.6)
