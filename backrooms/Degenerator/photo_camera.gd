
extends Node
## Камера: ПКМ — видоискатель, колесо — зум, ЛКМ — фото.

const MAX_CHARGE := 10
const PHOTO_DIR := "user://photos"
const MAX_ZOOM := 6.0
const ZOOM_STEP := 1.25

var charge := MAX_CHARGE
var photo_count := 0

var _players := {}
var _inventory: Node
var _busy := false
var _zoom := 1.0
var _aim_camera: Camera3D
var _base_fov := 75.0
var _finder: CanvasLayer
var _zoom_label: Label

# Отдельные уведомления, чтобы они не накладывались.
var _notification_layer: CanvasLayer
var _notification_label: Label
var _notification_tween: Tween


func _ready() -> void:
	process_priority = 100
	_build_finder()
	_build_notification()

	_add_sound("ocean", "res://Audio/ocean.wav", -18.0, true)
	_add_sound("music", "res://Audio/music.ogg", -20.0, true)
	_add_sound("music_mp3", "res://Audio/music.mp3", -20.0, true)

	for s in ["shutter", "empty", "splash", "exit"]:
		_add_sound(s, "res://Audio/%s.wav" % s, -12.0, false)

	play("ocean")
	play("music" if _players.has("music") else "music_mp3")


func give_camera() -> void:
	_inventory = get_node_or_null("/root/Inventory")

	if _inventory == null:
		push_warning("PHOTO: Inventory not found")
		return

	if not _inventory.has("camera"):
		_inventory.add("camera")

	if not _inventory.item_used.is_connected(_on_item_used):
		_inventory.item_used.connect(_on_item_used)


func play(id: String) -> void:
	if _players.has(id):
		_players[id].play()


func _add_sound(id: String, path: String, db: float, loop: bool) -> void:
	if not ResourceLoader.exists(path):
		return

	var stream: AudioStream = load(path)

	if loop:
		if stream is AudioStreamWAV:
			stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
			stream.loop_end = int(stream.get_length() * stream.mix_rate)
		else:
			stream.set("loop", true)

	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = db
	add_child(p)
	_players[id] = p


func _on_item_used(id: String) -> void:
	if id == "battery":
		charge = MAX_CHARGE
		_show_text("BATTERY RECHARGED")


func _can_use() -> bool:
	return (
		_inventory != null
		and _inventory.visible
		and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
		and _inventory.selected_item_id() == "camera"
		and get_parent().get("_dead") != true
	)


func _unhandled_input(event: InputEvent) -> void:
	if _busy or not (event is InputEventMouseButton) or not _can_use():
		return

	var button: int = event.button_index

	if button == MOUSE_BUTTON_RIGHT:
		if event.pressed:
			_start_aim()
		else:
			_stop_aim()

	elif button == MOUSE_BUTTON_LEFT and event.pressed:
		if _aim_camera != null:
			_take_photo()

	elif _aim_camera and event.pressed and button in [
		MOUSE_BUTTON_WHEEL_UP,
		MOUSE_BUTTON_WHEEL_DOWN
	]:
		var factor := ZOOM_STEP if button == MOUSE_BUTTON_WHEEL_UP else 1.0 / ZOOM_STEP
		_zoom = clampf(_zoom * factor, 1.0, MAX_ZOOM)

	else:
		return

	get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if _aim_camera == null:
		return

	if not _busy and (
		not _can_use()
		or not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	):
		_stop_aim()
		return

	_aim_camera.fov = rad_to_deg(
		2.0 * atan(
			tan(deg_to_rad(_base_fov) / 2.0) / _zoom
		)
	)

	_zoom_label.text = "x%.1f    %d/%d" % [_zoom, charge, MAX_CHARGE]


func _start_aim() -> void:
	if _aim_camera != null:
		return

	_aim_camera = get_viewport().get_camera_3d()

	if _aim_camera != null:
		_base_fov = _aim_camera.fov
		_zoom = 1.0
		_finder.visible = true


func _stop_aim() -> void:
	if _aim_camera == null:
		return

	_aim_camera.fov = _base_fov
	_aim_camera = null
	_finder.visible = false


func _build_finder() -> void:
	_finder = _new_layer()
	_finder.visible = false

	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_finder.add_child(root)

	for x in [0.2, 0.8]:
		for y in [0.18, 0.82]:
			_add_bar(
				root,
				Vector2(x, y),
				Vector2(0 if x < 0.5 else -40, -1),
				Vector2(40, 3)
			)
			_add_bar(
				root,
				Vector2(x, y),
				Vector2(-1, 0 if y < 0.5 else -40),
				Vector2(3, 40)
			)

	_add_bar(root, Vector2(0.5, 0.5), Vector2(-10, -1), Vector2(20, 2))
	_add_bar(root, Vector2(0.5, 0.5), Vector2(-1, -10), Vector2(2, 20))

	_zoom_label = Label.new()

	if ResourceLoader.exists("res://Fonts/hud.ttf"):
		_zoom_label.add_theme_font_override("font", load("res://Fonts/hud.ttf"))

	_zoom_label.add_theme_font_size_override("font_size", 28)
	_zoom_label.anchor_left = 0.2
	_zoom_label.anchor_top = 0.83
	root.add_child(_zoom_label)


func _add_bar(
	root: Control,
	anchor: Vector2,
	offset: Vector2,
	size: Vector2
) -> void:
	var bar := ColorRect.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.color = Color(0.9, 0.9, 0.85, 0.8)

	bar.anchor_left = anchor.x
	bar.anchor_right = anchor.x
	bar.anchor_top = anchor.y
	bar.anchor_bottom = anchor.y

	bar.offset_left = offset.x
	bar.offset_top = offset.y
	bar.offset_right = offset.x + size.x
	bar.offset_bottom = offset.y + size.y

	root.add_child(bar)


# ---------- ФОТОГРАФИРОВАНИЕ ----------

func _take_photo() -> void:
	if charge <= 0:
		play("empty")
		_show_text("NO BATTERY")
		return

	_busy = true
	charge -= 1

	# Проверяем аномалию до скрытия интерфейса.
	var anomaly_id := _detect_anomaly_in_view()

	var quests := get_node_or_null("/root/Quests")
	var inventory_was_visible: bool = _inventory.visible
	var finder_was_visible := _finder.visible

	_inventory.visible = false
	_finder.visible = false

	if quests:
		quests.set_hud_visible(false)

	await get_tree().process_frame
	await RenderingServer.frame_post_draw

	var image := get_viewport().get_texture().get_image()

	_inventory.visible = inventory_was_visible
	_finder.visible = finder_was_visible

	if quests:
		quests.set_hud_visible(true)

	# Сохраняем фотографию.
	DirAccess.make_dir_recursive_absolute(PHOTO_DIR)

	var path := "%s/photo_%d.png" % [
		PHOTO_DIR,
		int(Time.get_unix_time_from_system() * 1000)
	]

	var save_result := image.save_png(path)

	if save_result != OK:
		push_error("PHOTO: Failed to save image")
		_show_text("PHOTO SAVE ERROR")
	else:
		photo_count += 1

	# Регистрируем аномалию.
	var anomaly_found := false

	if not anomaly_id.is_empty():
		var generator := get_parent()

		if generator != null and generator.has_method("register_anomaly_photo"):
			generator.register_anomaly_photo(anomaly_id)
			anomaly_found = true
			print("PHOTO: Registered anomaly: ", anomaly_id)
		else:
			push_warning("PHOTO: Generator or register_anomaly_photo not found")

	play("shutter")

	# Сначала показываем фотографию.
	_show_photo(image)

	# Уведомление выводим отдельно после исчезновения миниатюры.
	await get_tree().create_timer(2.5).timeout

	if anomaly_found:
		_show_text("ANOMALY FOUND")
	else:
		_show_text("PHOTO SAVED")

	await get_tree().create_timer(0.6).timeout
	_busy = false


func _detect_anomaly_in_view() -> String:
	if _aim_camera == null:
		print("PHOTO DEBUG: camera is NULL")
		return ""

	var viewport := get_viewport()
	var center := viewport.get_visible_rect().size * 0.5

	var origin := _aim_camera.project_ray_origin(center)
	var direction := _aim_camera.project_ray_normal(center)

	var query := PhysicsRayQueryParameters3D.create(
		origin,
		origin + direction * 100.0
	)

	query.collision_mask = 2
	query.collide_with_areas = true
	query.collide_with_bodies = false

	var space := _aim_camera.get_world_3d().direct_space_state
	var hit := space.intersect_ray(query)

	if hit.is_empty():
		print("PHOTO DEBUG: NOTHING HIT")
		return ""

	var collider = hit.get("collider")

	if collider is Area3D:
		print("PHOTO DEBUG: AREA HIT ", collider.name)

		if collider.is_in_group("photo_anomaly"):
			var id := str(collider.get_meta("anomaly_id", ""))
			print("PHOTO DEBUG: ANOMALY FOUND ", id)
			return id

	print("PHOTO DEBUG: HIT IS NOT AN ANOMALY")
	return ""


# ---------- ФОТОГРАФИЯ ----------

func _show_photo(image: Image) -> void:
	var layer := _new_layer()

	var frame := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color.WHITE
	style.set_content_margin_all(6)

	frame.add_theme_stylebox_override("panel", style)

	var picture := TextureRect.new()
	picture.texture = ImageTexture.create_from_image(image)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.custom_minimum_size = Vector2(
		240,
		240.0 * image.get_height() / image.get_width()
	)

	frame.add_child(picture)
	layer.add_child(frame)

	frame.position = Vector2(
		get_viewport().get_visible_rect().size.x - 270,
		20
	)

	var flash := ColorRect.new()
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash.color = Color(1, 1, 1, 0.8)
	flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(flash)

	var tween := layer.create_tween()
	tween.tween_property(flash, "modulate:a", 0.0, 0.35)
	tween.tween_interval(2.0)
	tween.tween_callback(layer.queue_free)


# ---------- УВЕДОМЛЕНИЯ ----------

func _build_notification() -> void:
	_notification_layer = _new_layer()

	_notification_label = Label.new()

	if ResourceLoader.exists("res://Fonts/hud.ttf"):
		_notification_label.add_theme_font_override(
			"font",
			load("res://Fonts/hud.ttf")
		)

	_notification_label.add_theme_font_size_override("font_size", 28)
	_notification_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_notification_layer.add_child(_notification_label)


func _show_text(message: String) -> void:
	if _notification_tween and _notification_tween.is_running():
		_notification_tween.kill()

	_notification_label.text = message

	var screen_size := get_viewport().get_visible_rect().size
	var text_size := _notification_label.get_combined_minimum_size()

	_notification_label.position = Vector2(
		(screen_size.x - text_size.x) / 2.0,
		screen_size.y - 100
	)

	_notification_label.modulate.a = 1.0

	_notification_tween = create_tween()
	_notification_tween.tween_interval(1.5)
	_notification_tween.tween_property(
		_notification_label,
		"modulate:a",
		0.0,
		0.3
	)


func _new_layer() -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.layer = 15
	add_child(layer)
	return layer
