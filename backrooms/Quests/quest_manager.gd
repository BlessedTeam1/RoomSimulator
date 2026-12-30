extends CanvasLayer
## Autoload "Quests": задания уровня + HUD в левом верхнем углу
## (как "Level: Blood Sea / - Jump between rooms / - Don't fall").
##
## Использование из любого скрипта:
##   Quests.set_level("Facility", ["Solve the power puzzle", "Restore the system"])
##   Quests.complete(0)                      # вычеркнуть первое задание
##   var i = Quests.add_objective("Find the keys")
##   Quests.all_completed.connect(_on_level_done)

signal level_changed(title: String)
signal objective_added(index: int)
signal objective_completed(index: int)
signal all_completed

# Стартовое задание для текущего уровня (Blood Sea). Потом убери/замени.
const DEFAULT_TITLE := "Blood Sea"
const DEFAULT_OBJECTIVES := ["Find the exit", "Don't fall"]

const TEXT_COLOR := Color(0.72, 0.72, 0.68)
const DONE_COLOR := "#7a7a6a"

var level_title: String = ""
var objectives: Array = []   # [{"text": String, "done": bool}]

var _label: RichTextLabel
var _tween: Tween


func _ready() -> void:
	layer = 10

	_build_ui()

	_label.show()
	_label.modulate = Color.WHITE

	get_tree().scene_changed.connect(_on_scene_changed)

	set_level(DEFAULT_TITLE, DEFAULT_OBJECTIVES)

	call_deferred("_sync_hud_with_scene")

func _on_scene_changed() -> void:
	_sync_hud_with_scene()


func _sync_hud_with_scene() -> void:
	var scene := get_tree().current_scene

	if scene == null:
		print("[Quests] ERROR: current_scene is NULL")
		return

	var scene_path := scene.scene_file_path.get_file().get_basename().to_lower()
	var scene_name := scene.name.to_lower()

	print("[Quests] Scene path: ", scene.scene_file_path)
	print("[Quests] Scene name: ", scene.name)

	if scene_path == "main_menu" or scene_name == "main_menu":
		_label.hide()
		print("[Quests] HUD hidden")
	else:
		_label.show()
		_label.modulate = Color.WHITE
		_refresh()
		print("[Quests] HUD visible")
	
# ---------- API ----------

func set_level(title: String, texts: Array = []) -> void:
	level_title = title
	objectives.clear()
	for t in texts:
		objectives.append({"text": String(t), "done": false})
	level_changed.emit(title)
	_refresh()
	_fade_in()


func add_objective(text: String) -> int:
	objectives.append({"text": text, "done": false})
	var idx: int = objectives.size() - 1
	objective_added.emit(idx)
	_refresh()
	_flash()
	return idx


func set_objective_text(index: int, text: String) -> void:
	if index < 0 or index >= objectives.size() or objectives[index]["text"] == text:
		return
	objectives[index]["text"] = text
	_refresh()


func complete(index: int) -> void:
	if index < 0 or index >= objectives.size():
		return
	if objectives[index]["done"]:
		return
	objectives[index]["done"] = true
	objective_completed.emit(index)
	_refresh()
	_flash()
	if all_done():
		all_completed.emit()


func is_done(index: int) -> bool:
	return index >= 0 and index < objectives.size() and objectives[index]["done"]


func all_done() -> bool:
	if objectives.is_empty():
		return false
	for o in objectives:
		if not o["done"]:
			return false
	return true


func set_hud_visible(value: bool) -> void:
	if is_instance_valid(_label):
		_label.visible = value


# ---------- ввод (дебаг) ----------

func _unhandled_input(event: InputEvent) -> void:
	# F9 — вычеркнуть следующее невыполненное задание (только в дебаг-билде)
	if OS.is_debug_build() and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F9:
			for i in objectives.size():
				if not objectives[i]["done"]:
					complete(i)
					break


# ---------- UI ----------

func _make_font() -> Font:
	# Найди моно-шрифт (OFL) и положи в res://Fonts/hud.ttf, например:
	# VT323, Share Tech Mono, IBM Plex Mono, Courier Prime (Google Fonts)
	if ResourceLoader.exists("res://Fonts/hud.ttf"):
		return load("res://Fonts/hud.ttf")
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Share Tech Mono", "Consolas", "Courier New", "DejaVu Sans Mono", "monospace"])
	return f


func _build_ui() -> void:
	_label = RichTextLabel.new()
	_label.bbcode_enabled = true
	_label.fit_content = true
	_label.scroll_active = false
	_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.position = Vector2(16, 12)
	_label.custom_minimum_size = Vector2(520, 0)

	var font := _make_font()
	_label.add_theme_font_override("normal_font", font)
	_label.add_theme_font_size_override("normal_font_size", 24)
	_label.add_theme_color_override("default_color", TEXT_COLOR)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 2)

	add_child(_label)


func _refresh() -> void:
	if not is_instance_valid(_label):
		return

	var lines := PackedStringArray()
	lines.append("[color=#ffffff]Level: %s[/color]" % level_title)

	for o in objectives:
		if o["done"]:
			lines.append("[color=%s][s]- %s[/s][/color]" % [DONE_COLOR, o["text"]])
		else:
			lines.append("- %s" % o["text"])

	_label.text = "\n".join(lines)


func _fade_in() -> void:
	if not is_instance_valid(_label):
		return

	if _tween and _tween.is_running():
		_tween.kill()

	_label.modulate = Color(1, 1, 1, 0)

	_tween = create_tween()
	_tween.tween_property(_label, "modulate:a", 1.0, 1.0)


func _flash() -> void:
	if not is_instance_valid(_label):
		return

	if _tween and _tween.is_running():
		_tween.kill()

	_label.modulate = Color(1.0, 1.0, 0.5, 1.0)

	_tween = create_tween()
	_tween.tween_property(_label, "modulate", Color.WHITE, 0.6)
