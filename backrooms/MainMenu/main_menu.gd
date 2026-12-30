extends Control

# Путь к главной сцене игры (можно выбрать в инспекторе)
@export_file("*.tscn") var main_scene_path: String = "res://Main.tscn"

# Камера для фона меню: перетащи сюда свою Camera3D из сцены меню (необязательно)
@export var menu_camera: Camera3D


func _ready() -> void:
	show()
	_set_game_hud(false)
	if ResourceLoader.exists("res://Fonts/hud.ttf"):
		var menu_theme := Theme.new()
		menu_theme.default_font = load("res://Fonts/hud.ttf")
		theme = menu_theme
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if menu_camera:
		menu_camera.make_current()


# Меню уходит из дерева (запустили игру) — возвращаем инвентарь
func _exit_tree() -> void:
	_set_game_hud(true)


# Autoload ищем по пути: если он не зарегистрирован, меню всё равно запустится
func _set_game_hud(value: bool) -> void:
	var inventory := get_node_or_null("/root/Inventory")
	if inventory:
		inventory.visible = value
	var quests := get_node_or_null("/root/Quests")
	if quests:
		quests.set_hud_visible(value)


func _on_new_game_pressed() -> void:
	# Мышь захватываем заранее, игрок в Main всё равно тоже её захватит
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var err := get_tree().change_scene_to_file(main_scene_path)
	if err != OK:
		# Не получилось загрузить сцену: возвращаем курсор и пишем причину
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		push_error("Не удалось загрузить сцену: %s (ошибка %d)" % [main_scene_path, err])


func _on_settings_pressed() -> void:
	pass


func _on_exit_pressed() -> void:
	get_tree().quit()


func _on_play_pressed() -> void:
	_on_new_game_pressed()
