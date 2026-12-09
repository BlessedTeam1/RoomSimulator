extends Control

# Путь к главной сцене игры (можно выбрать в инспекторе)
@export_file("*.tscn") var main_scene_path: String = "res://Main.tscn"

# Камера для фона меню: перетащи сюда свою Camera3D из сцены меню (необязательно)
@export var menu_camera: Camera3D


func _ready() -> void:
	show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if menu_camera:
		menu_camera.make_current()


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
