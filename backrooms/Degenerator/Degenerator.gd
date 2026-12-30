
extends Node3D
## Бесконечная генерация мира чанками вокруг игрока.
## Комнаты строятся кодом: проём всегда там, где подходит дорожка.
## Если игрока в сцене нет (главное меню), строится неподвижный фон.
##
## ВАЖНО: скрипт должен висеть только на дочерней ноде Degenerator.

signal player_fell
signal room_visited(count: int)

@export var seed_value := 0
@export var cell_size := 24.0
@export var jitter := 3.0
@export var chunk_cells := 3
@export var load_radius := 1
@export_range(0.0, 1.0) var extra_room_chance := 0.45
@export var lattice_step := 3
@export var water_level := -50.0
@export var height_range := 8.0
@export var noise_frequency := 0.012
@export_range(0.0, 1.0) var pillar_chance := 0.6
@export var pillar_width := 3.0
@export var rooms_per_frame := 2
@export var player_path: NodePath = ^"../Player"
@export var ocean_path: NodePath = ^"../Ocean"
@export var death_margin := 0.5
@export var death_time := 1.5

@export_group("Комнаты")
@export var room_size := 12.0
@export var room_height := 5.0
@export var wall_thickness := 0.6
@export var door_width := 5.0
@export var door_height := 3.6

@export_group("Дорожки")
@export_range(0.0, 1.0) var broken_chance := 0.4
@export var path_width := 1.8
@export var min_gap := 1.8
@export var max_gap := 3.0

@export_group("Выход")
@export var exit_cell := Vector2i(3, 6)

@export_group("Фотоаномалии")
@export_range(0.0, 1.0) var anomaly_chance := 0.45
@export var required_anomalies := 3

const DIRS: Array[Vector2i] = [
	Vector2i(1, 0),
	Vector2i(-1, 0),
	Vector2i(0, 1),
	Vector2i(0, -1)
]

var noise := FastNoiseLite.new()

var _world_seed := 0
var _player: Node3D
var _ocean: Node3D
var _spawn_point := Vector3.ZERO
var _chunks := {}
var _queue: Array = []
var _last_chunk := Vector2i(1 << 30, 1 << 30)
var _wall_mat: StandardMaterial3D
var _lamp_mat: StandardMaterial3D
var _exit_pos := Vector3.ZERO
var _fx: Node
var _check_t := 0.0
var _dead := false

# Фотоаномалии
var _photographed_anomalies: Dictionary = {}
var _exit_unlocked := false


func _ready() -> void:
	_player = get_node_or_null(player_path) as Node3D
	_ocean = get_node_or_null(ocean_path) as Node3D

	_world_seed = seed_value if seed_value != 0 else randi() % 1000000
	noise.noise_type = FastNoiseLite.TYPE_PERLIN
	noise.seed = _world_seed
	noise.frequency = noise_frequency

	_make_materials()

	# photo_camera.gd лежит в той же папке, что и этот скрипт
	_fx = load(get_script().resource_path.get_base_dir() + "/photo_camera.gd").new()
	add_child(_fx)

	if _player == null:
		set_process(false)
		_build_menu_background()
		return

	# Выход в случайной из четырёх сторон
	var rng := RandomNumberGenerator.new()
	rng.seed = _world_seed

	exit_cell.x *= 1 if rng.randf() < 0.5 else -1
	exit_cell.y *= 1 if rng.randf() < 0.5 else -1

	_exit_pos = _cell_entry(exit_cell.x, exit_cell.y)["pos"]
	_add_exit()

	_spawn_point = _player.global_position + Vector3(0, 0.5, 0)

	var center := _chunk_of_cell(_cell_of(_player.global_position))
	_last_chunk = center
	_update_chunks(center, true)

	_fx.give_camera()

	var q := get_node_or_null("/root/Quests")
	if q:
		q.set_level("Blood Sea", [
			"Photograph 3 anomalies (0/3)",
			"Find the exit"
		])

	print("Бесконечный мир, seed: ", _world_seed)


# Неподвижный фон для меню
func _build_menu_background() -> void:
	for i in range(-3, 4):
		for j in range(-5, 1):
			if i == 0 and j == 0:
				continue

			var e := _cell_entry(i, j)
			if not e.is_empty():
				_spawn_room(self, e)


func _process(delta: float) -> void:
	if _dead:
		return

	var pos := _player.global_position

	# Смена чанка -> подгрузить/выгрузить
	var pc := _chunk_of_cell(_cell_of(pos))
	if pc != _last_chunk:
		_last_chunk = pc
		_update_chunks(pc, false)

	# Очередь спавна
	var budget := rooms_per_frame
	while budget > 0 and not _queue.is_empty():
		var item: Dictionary = _queue.pop_front()
		var chunk: Node3D = item["chunk"]

		if is_instance_valid(chunk) and not chunk.is_queued_for_deletion():
			_spawn_room(chunk, item["entry"])
			budget -= 1

	# Океан следует за игроком
	if _ocean:
		_ocean.global_position.x = pos.x
		_ocean.global_position.z = pos.z

	# Коснулся воды -> смерть
	var ocean_y := _ocean.global_position.y if _ocean else water_level

	if pos.y < ocean_y + death_margin and _player.get("is_god_mode") != true:
		_die()
		return

	_check_t += delta
	if _check_t >= 0.25:
		_check_t = 0.0
		_check_exit()


# ---------- ЧАНКИ ----------

func _cell_of(p: Vector3) -> Vector2i:
	return Vector2i(roundi(p.x / cell_size), roundi(p.z / cell_size))


func _chunk_of_cell(c: Vector2i) -> Vector2i:
	return Vector2i(
		floori(float(c.x) / chunk_cells),
		floori(float(c.y) / chunk_cells)
	)


func _update_chunks(center: Vector2i, immediate: bool) -> void:
	# Выгрузка дальних чанков
	for key in _chunks.keys():
		var k: Vector2i = key

		if maxi(absi(k.x - center.x), absi(k.y - center.y)) > load_radius + 1:
			_chunks[k].queue_free()
			_chunks.erase(k)

	# Что нужно загрузить
	var wanted: Array[Vector2i] = []

	for dx in range(-load_radius, load_radius + 1):
		for dy in range(-load_radius, load_radius + 1):
			var k := center + Vector2i(dx, dy)

			if not _chunks.has(k):
				wanted.append(k)

	wanted.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (a - center).length_squared() < (b - center).length_squared()
	)

	for k in wanted:
		var chunk := Node3D.new()
		chunk.name = "Chunk_%d_%d" % [k.x, k.y]
		add_child(chunk)
		_chunks[k] = chunk

		for e in _chunk_entries(k):
			if immediate and k == center:
				_spawn_room(chunk, e)
			else:
				_queue.append({
					"chunk": chunk,
					"entry": e
				})


func _chunk_entries(c: Vector2i) -> Array:
	var out := []

	for di in chunk_cells:
		for dj in chunk_cells:
			var e := _cell_entry(
				c.x * chunk_cells + di,
				c.y * chunk_cells + dj
			)

			if not e.is_empty():
				out.append(e)

	return out


# Описание комнаты в ячейке
func _cell_entry(i: int, j: int) -> Dictionary:
	if i == 0 and j == 0:
		return {
			"cell": Vector2i.ZERO,
			"pos": Vector3.ZERO,
			"pillar": true
		}

	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(_world_seed, i, j))

	var roll := rng.randf()
	var dx := rng.randf_range(-jitter, jitter)
	var dz := rng.randf_range(-jitter, jitter)
	var pillar := rng.randf() < pillar_chance

	var on_lattice := lattice_step > 0 and (
		posmod(i, lattice_step) == 0
		or posmod(j, lattice_step) == 0
	)

	if not on_lattice and roll > extra_room_chance:
		return {}

	var x := i * cell_size + dx
	var z := j * cell_size + dz
	var y := noise.get_noise_2d(x, z) * height_range

	return {
		"cell": Vector2i(i, j),
		"pos": Vector3(x, y, z),
		"pillar": pillar
	}


# ---------- МАТЕРИАЛЫ ----------

func _make_materials() -> void:
	var tex := NoiseTexture2D.new()
	tex.width = 128
	tex.height = 128
	tex.seamless = true

	var n := FastNoiseLite.new()
	n.frequency = 0.08
	tex.noise = n

	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.55, 0.5, 0.45))
	ramp.set_color(1, Color(1, 0.95, 0.9))
	tex.color_ramp = ramp

	_wall_mat = StandardMaterial3D.new()
	_wall_mat.albedo_color = Color(0.36, 0.25, 0.18)
	_wall_mat.albedo_texture = tex
	_wall_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	_wall_mat.uv1_triplanar = true
	_wall_mat.uv1_world_triplanar = true
	_wall_mat.uv1_scale = Vector3(0.25, 0.25, 0.25)
	_wall_mat.roughness = 1.0

	_lamp_mat = StandardMaterial3D.new()
	_lamp_mat.albedo_color = Color(1, 0.2, 0.15)
	_lamp_mat.emission_enabled = true
	_lamp_mat.emission = Color(1, 0.15, 0.1)
	_lamp_mat.emission_energy_multiplier = 3.0


# ---------- СОЗДАНИЕ КОРОБОК ----------

func _box(
	body: Node3D,
	pos: Vector3,
	size: Vector3,
	mat: Material,
	solid := true
) -> void:
	var box := BoxMesh.new()
	box.size = size
	box.material = mat

	var mesh_instance := MeshInstance3D.new()
	mesh_instance.mesh = box
	mesh_instance.position = pos
	body.add_child(mesh_instance)

	if solid:
		var shape := BoxShape3D.new()
		shape.size = size

		var collision := CollisionShape3D.new()
		collision.shape = shape
		collision.position = pos
		body.add_child(collision)


# ---------- КОМНАТЫ ----------

func _spawn_room(chunk: Node3D, e: Dictionary) -> void:
	var cell: Vector2i = e["cell"]

	var room := StaticBody3D.new()
	room.position = e["pos"]
	chunk.add_child(room)

	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_world_seed, cell, "room"])

	var half := room_size / 2.0
	var t := wall_thickness

	_box(
		room,
		Vector3(0, -t / 2.0, 0),
		Vector3(room_size, t, room_size),
		_wall_mat
	)

	_box(
		room,
		Vector3(0, room_height + t / 2.0, 0),
		Vector3(room_size, t, room_size),
		_wall_mat
	)

	for d in DIRS:
		var has_path := not _cell_entry(
			cell.x + d.x,
			cell.y + d.y
		).is_empty()

		_add_wall(room, d, has_path, rng.randf())

		if has_path and (d.x > 0 or d.y > 0):
			_add_path(chunk, e, d)

	# Красная лампа на потолке
	_box(
		room,
		Vector3(0, room_height - 0.05, 0),
		Vector3(1.6, 0.1, 1.0),
		_lamp_mat,
		false
	)

	var light := OmniLight3D.new()
	light.position = Vector3(0, room_height - 0.7, 0)
	light.light_color = Color(1, 0.2, 0.15)
	light.omni_range = room_size * 0.8
	light.distance_fade_enabled = true
	light.distance_fade_begin = 50.0
	light.distance_fade_length = 20.0
	room.add_child(light)

	# Лестница в углу
	if rng.randf() < 0.3:
		var corner := Vector3(
			half - t - 0.1,
			0,
			half - t - 1.6
		)

		for side in [-0.4, 0.4]:
			_box(
				room,
				corner + Vector3(0, room_height / 2.0, side),
				Vector3(0.1, room_height, 0.1),
				_wall_mat,
				false
			)

		for k in int(room_height / 0.5):
			_box(
				room,
				corner + Vector3(0, 0.4 + k * 0.5, 0),
				Vector3(0.08, 0.08, 0.8),
				_wall_mat,
				false
			)

	if e["pillar"]:
		_add_pillar(chunk, e["pos"])

	# Генерация фотоаномалии
	if _player != null and rng.randf() < anomaly_chance:
		var anomaly_roll := rng.randi_range(0, 2)
		_spawn_anomaly(chunk, e, anomaly_roll)


# ---------- ФОТОАНОМАЛИИ ----------

func _spawn_anomaly(chunk: Node3D, e: Dictionary, kind: int) -> void:
	var cell: Vector2i = e["cell"]
	var room_pos: Vector3 = e["pos"]

	var anomaly := Area3D.new()
	anomaly.name = "PhotoAnomaly"
	anomaly.add_to_group("photo_anomaly")
	anomaly.collision_layer = 2
	anomaly.collision_mask = 0
	anomaly.monitoring = false
	anomaly.monitorable = true

	# Область попадания луча камеры
	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = Vector3(3.0, 3.0, 3.0)
	shape.shape = box_shape
	anomaly.add_child(shape)

	anomaly.position = room_pos

	var anomaly_id := "%d_%d_%d" % [
		cell.x,
		cell.y,
		kind
	]

	anomaly.set_meta("anomaly_id", anomaly_id)

	# Чёрный материал силуэта
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.005, 0.003, 0.008)
	dark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	# Материал двери и стула
	var pale := StandardMaterial3D.new()
	pale.albedo_color = Color(0.65, 0.65, 0.58)
	pale.roughness = 1.0

	match kind:
		0:
			# Силуэт за окном
			var window_z := -room_size / 2.0 + wall_thickness + 0.25

			_box(
				anomaly,
				Vector3(0, 2.2, window_z),
				Vector3(0.65, 0.65, 0.2),
				dark,
				false
			)

			_box(
				anomaly,
				Vector3(0, 1.25, window_z),
				Vector3(0.85, 1.4, 0.25),
				dark,
				false
			)

			_box(
				anomaly,
				Vector3(-0.65, 1.35, window_z),
				Vector3(0.3, 1.3, 0.25),
				dark,
				false
			)

			_box(
				anomaly,
				Vector3(0.65, 1.35, window_z),
				Vector3(0.3, 1.3, 0.25),
				dark,
				false
			)

			_box(
				anomaly,
				Vector3(-0.25, 0.35, window_z),
				Vector3(0.3, 0.9, 0.25),
				dark,
				false
			)

			_box(
				anomaly,
				Vector3(0.25, 0.35, window_z),
				Vector3(0.3, 0.9, 0.25),
				dark,
				false
			)

		1:
			# Дверь на потолке
			_box(
				anomaly,
				Vector3(0, room_height - 0.15, 0),
				Vector3(2.5, 0.12, 4.0),
				pale,
				false
			)

			_box(
				anomaly,
				Vector3(0.8, room_height - 0.05, 0),
				Vector3(0.15, 0.08, 0.3),
				dark,
				false
			)

		2:
			# Парящий стул
			var chair_pos := Vector3(2.0, 1.8, 1.0)

			_box(
				anomaly,
				chair_pos,
				Vector3(1.2, 0.18, 1.2),
				pale,
				false
			)

			_box(
				anomaly,
				chair_pos + Vector3(0, 0.75, -0.5),
				Vector3(1.2, 1.3, 0.18),
				pale,
				false
			)

			for x in [-0.45, 0.45]:
				for z in [-0.45, 0.45]:
					_box(
						anomaly,
						chair_pos + Vector3(x, -0.35, z),
						Vector3(0.12, 0.8, 0.12),
						pale,
						false
					)

	chunk.add_child(anomaly)


# Вызывается камерой после успешного снимка
func register_anomaly_photo(anomaly_id: String) -> void:
	if anomaly_id.is_empty():
		return

	# Не засчитываем повторное фото той же аномалии
	if _photographed_anomalies.has(anomaly_id):
		return

	_photographed_anomalies[anomaly_id] = true

	var count := _photographed_anomalies.size()
	var q := get_node_or_null("/root/Quests")

	print("Сфотографирована аномалия: ", anomaly_id)
	print("Всего найдено: ", count, "/", required_anomalies)

	if q:
		q.set_objective_text(
			0,
			"Photograph 3 anomalies (%d/3)" % count
		)

	# Все аномалии сфотографированы
	if count >= required_anomalies:
		_exit_unlocked = true

		if q:
			q.complete(0)
			q.set_objective_text(1, "Find the exit")

		print("ВЫХОД ОТКРЫТ!")


# ---------- СТЕНЫ ----------

func _add_wall(
	room: Node3D,
	d: Vector2i,
	has_path: bool,
	roll: float
) -> void:
	var t := wall_thickness
	var out := Vector3(d.x, 0, d.y)
	var along := Vector3(absi(d.y), 0, absi(d.x))
	var mid := out * (room_size / 2.0 - t / 2.0)

	var open_w := 0.0
	var open_h := 0.0
	var sill := 0.0

	if has_path:
		open_w = door_width
		open_h = door_height

		if roll < 0.35:
			open_w = room_size - 2.0 * t
			open_h = room_height - 0.4

	elif roll < 0.6:
		open_w = door_width
		open_h = 2.2
		sill = 1.2

	# Куски вокруг проёма
	var side_w := (room_size - open_w) / 2.0

	for s in [-1.0, 1.0]:
		var p: Vector3 = (
			mid
			+ along * s * (open_w + side_w) / 2.0
			+ Vector3.UP * room_height / 2.0
		)

		_box(
			room,
			p,
			along * side_w + out.abs() * t + Vector3.UP * room_height,
			_wall_mat
		)

	if open_w <= 0.0:
		return

	var top_h := room_height - sill - open_h

	_box(
		room,
		mid + Vector3.UP * (room_height - top_h / 2.0),
		along * open_w + out.abs() * t + Vector3.UP * top_h,
		_wall_mat
	)

	if sill > 0.0:
		_box(
			room,
			mid + Vector3.UP * sill / 2.0,
			along * open_w + out.abs() * t + Vector3.UP * sill,
			_wall_mat
		)


# ---------- СТОЛБЫ ----------

func _add_pillar(chunk: Node3D, pos: Vector3) -> void:
	var bottom := water_level - 5.0
	var height := pos.y - wall_thickness - bottom

	if height <= 0.0:
		return

	var body := StaticBody3D.new()
	body.position = Vector3(
		pos.x,
		bottom + height / 2.0,
		pos.z
	)

	chunk.add_child(body)

	_box(
		body,
		Vector3.ZERO,
		Vector3(pillar_width, height, pillar_width),
		_wall_mat
	)


# ---------- ДОРОЖКИ ----------

func _add_path(
	chunk: Node3D,
	e: Dictionary,
	step: Vector2i
) -> void:
	var cell: Vector2i = e["cell"]
	var other := _cell_entry(cell.x + step.x, cell.y + step.y)

	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_world_seed, cell, step])

	var side := Vector3(step.x, 0, step.y) * (room_size / 2.0)
	var from: Vector3 = e["pos"] + side
	var to: Vector3 = other["pos"] - side

	var length := from.distance_to(to)

	if length < 0.1:
		return

	var dir := (to - from) / length

	var gaps := 0
	var gap := rng.randf_range(min_gap, max_gap)

	if rng.randf() < broken_chance:
		gaps = maxi(1, int(length / (gap + 3.0)))

	var plank := (length - gaps * gap) / (gaps + 1)

	if plank < 1.0:
		gaps = 0
		plank = length

	for n in gaps + 1:
		var start := n * (plank + gap)

		var body := StaticBody3D.new()
		body.basis = Basis.looking_at(dir, Vector3.UP)

		body.position = (
			from
			+ dir * (start + plank / 2.0)
			- body.basis.y * 0.15
		)

		chunk.add_child(body)

		_box(
			body,
			Vector3.ZERO,
			Vector3(path_width, 0.3, plank),
			_wall_mat
		)


# ---------- ВЫХОД ----------

func _add_exit() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.9, 1.0, 0.9)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var exit := Node3D.new()
	exit.position = _exit_pos
	add_child(exit)

	_box(
		exit,
		Vector3(0, 1.3, 0),
		Vector3(1.4, 2.6, 0.2),
		mat,
		false
	)


func _check_exit() -> void:
	var q := get_node_or_null("/root/Quests")
	var diff := _player.global_position - _exit_pos
	var flat := Vector2(diff.x, diff.z).length()

	if flat < 1.5 and diff.y > -0.5 and diff.y < 3.0:
		if not _exit_unlocked:
			if q:
				q.set_objective_text(
					0,
					"Photograph 3 anomalies (%d/3)" %
					_photographed_anomalies.size()
				)

			return

		if q:
			q.complete(1)

		_finish()

	elif q and _exit_unlocked:
		q.set_objective_text(
			1,
			"Find the exit (%d m)" % int(flat)
		)


func _finish() -> void:
	_dead = true
	_player.process_mode = Node.PROCESS_MODE_DISABLED

	_fx.play("exit")
	_show_screen("YOU ESCAPED", Color(0.85, 0.95, 0.85))

	await get_tree().create_timer(3.0).timeout
	get_tree().reload_current_scene()


# ---------- СМЕРТЬ И РЕСПАВН ----------

func _die() -> void:
	_dead = true
	_player.process_mode = Node.PROCESS_MODE_DISABLED

	_fx.play("splash")

	var layer := _show_screen("YOU DIED", Color(0.7, 0.05, 0.05))

	await get_tree().create_timer(death_time).timeout

	_respawn()
	_player.process_mode = Node.PROCESS_MODE_INHERIT

	layer.queue_free()
	_dead = false


func _show_screen(text: String, color: Color) -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.layer = 20

	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var label := Label.new()
	label.text = text

	if ResourceLoader.exists("res://Fonts/hud.ttf"):
		label.add_theme_font_override(
			"font",
			load("res://Fonts/hud.ttf")
		)

	label.add_theme_font_size_override("font_size", 96)
	label.add_theme_color_override("font_color", color)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	bg.add_child(label)
	layer.add_child(bg)
	add_child(layer)

	return layer


func _respawn() -> void:
	_player.global_position = _spawn_point

	if _player is CharacterBody3D:
		(_player as CharacterBody3D).velocity = Vector3.ZERO

	# Стартовый чанк мог быть выгружен
	var center := _chunk_of_cell(_cell_of(_spawn_point))
	_last_chunk = center
	_update_chunks(center, true)

	player_fell.emit()
