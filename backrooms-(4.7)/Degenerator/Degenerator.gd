extends Node3D
## Бесконечная генерация мира чанками вокруг игрока.
## Комнаты стоят на сетке с джиттером (детерминированно от seed), на разной высоте,
## часть на столбах из моря. Чанки далеко от игрока выгружаются, ближние подгружаются.
##
## ВАЖНО: скрипт должен висеть только на ноде Main/Degenerator (дочерней).
## С корневой ноды Main скрипт убери (Script -> Clear), иначе будет двойная генерация.

signal player_fell
signal room_visited(count: int)

var room_scenes: Array[PackedScene] = [
	preload("res://Rooms/Room.tscn"),
	preload("res://Rooms/Room2.tscn"),
	preload("res://Rooms/Room3.tscn"),
]

@export var seed_value := 0                  # 0 = каждый раз новый мир
@export var cell_size := 20.0                # шаг сетки (расстояние между центрами комнат)
@export var jitter := 3.0                    # на сколько комната съезжает от центра ячейки
@export var chunk_cells := 3                 # чанк = chunk_cells x chunk_cells ячеек
@export var load_radius := 2                 # сколько чанков вокруг игрока держим (Chebyshev)
@export_range(0.0, 1.0) var extra_room_chance := 0.45   # шанс комнаты вне "дорог"
@export var lattice_step := 3                # каждая N-я линия ячеек заполнена всегда (гарантия, что можно допрыгать); 0 = выкл
@export var water_level := -50.0
@export var height_range := 14.0
@export var noise_frequency := 0.012
@export_range(0.0, 1.0) var pillar_chance := 0.6
@export var pillar_width := 3.0
@export var rooms_per_frame := 2             # сколько комнат спавнить за кадр (против лагов)
@export var player_path: NodePath = ^"../Player"
@export var ocean_path: NodePath = ^"../Ocean"
@export var fall_depth := 6.0                # на сколько ниже океана считаем, что игрок упал
@export var rooms_to_visit := 5              # после стольких посещённых комнат выполняется задание 0

var noise := FastNoiseLite.new()

var _world_seed := 0
var _player: Node3D
var _ocean: Node3D
var _spawn_point := Vector3.ZERO
var _chunks := {}                            # Vector2i -> Node3D
var _queue: Array = []                       # отложенный спавн комнат
var _last_chunk := Vector2i(1 << 30, 1 << 30)
var _visited := {}                           # Vector2i -> true
var _task_done := false
var _check_t := 0.0


func _ready() -> void:
	_player = get_node_or_null(player_path) as Node3D
	if _player == null:
		push_warning("Degenerator: не найден игрок по пути '%s' — генерация выключена" % player_path)
		set_process(false)
		return
	_ocean = get_node_or_null(ocean_path) as Node3D

	_world_seed = seed_value if seed_value != 0 else randi() % 1000000
	noise.noise_type = FastNoiseLite.TYPE_PERLIN
	noise.seed = _world_seed
	noise.frequency = noise_frequency

	_spawn_point = _player.global_position + Vector3(0, 0.5, 0)
	var center := _chunk_of_cell(_cell_of(_player.global_position))
	_last_chunk = center
	_update_chunks(center, true)
	print("Бесконечный мир, seed: ", _world_seed)


func _process(delta: float) -> void:
	var pos := _player.global_position

	# смена чанка -> подгрузить/выгрузить
	var pc := _chunk_of_cell(_cell_of(pos))
	if pc != _last_chunk:
		_last_chunk = pc
		_update_chunks(pc, false)

	# очередь спавна
	var budget := rooms_per_frame
	while budget > 0 and not _queue.is_empty():
		var item: Dictionary = _queue.pop_front()
		var chunk: Node3D = item["chunk"]
		if is_instance_valid(chunk) and not chunk.is_queued_for_deletion():
			_spawn_room(chunk, item["entry"])
			budget -= 1

	# океан едет за игроком (шейдер считает по world_pos, так что узор не плывёт)
	if _ocean:
		_ocean.global_position.x = pos.x
		_ocean.global_position.z = pos.z

	# упал в воду -> на старт
	var ocean_y := _ocean.global_position.y if _ocean else water_level
	if pos.y < ocean_y - fall_depth and _player.get("is_god_mode") != true:
		_respawn()

	_check_t += delta
	if _check_t >= 0.25:
		_check_t = 0.0
		_check_visited()


# ---------- чанки ----------

func _cell_of(p: Vector3) -> Vector2i:
	return Vector2i(roundi(p.x / cell_size), roundi(p.z / cell_size))


func _chunk_of_cell(c: Vector2i) -> Vector2i:
	return Vector2i(floori(float(c.x) / chunk_cells), floori(float(c.y) / chunk_cells))


func _update_chunks(center: Vector2i, immediate: bool) -> void:
	# выгрузка дальних
	for key in _chunks.keys():
		var k: Vector2i = key
		if maxi(absi(k.x - center.x), absi(k.y - center.y)) > load_radius + 1:
			_chunks[k].queue_free()
			_chunks.erase(k)

	# что нужно загрузить (сначала ближние)
	var wanted: Array[Vector2i] = []
	for dx in range(-load_radius, load_radius + 1):
		for dy in range(-load_radius, load_radius + 1):
			var k := center + Vector2i(dx, dy)
			if not _chunks.has(k):
				wanted.append(k)
	wanted.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (a - center).length_squared() < (b - center).length_squared())

	for k in wanted:
		var chunk := Node3D.new()
		chunk.name = "Chunk_%d_%d" % [k.x, k.y]
		add_child(chunk)
		_chunks[k] = chunk
		for e in _chunk_entries(k):
			if immediate and k == center:
				_spawn_room(chunk, e)   # стартовый чанк сразу, чтобы игрок не провалился
			else:
				_queue.append({"chunk": chunk, "entry": e})


func _chunk_entries(c: Vector2i) -> Array:
	var out := []
	for di in chunk_cells:
		for dj in chunk_cells:
			var e := _cell_entry(c.x * chunk_cells + di, c.y * chunk_cells + dj)
			if not e.is_empty():
				out.append(e)
	return out


# Описание комнаты в ячейке (i, j); пустой словарь = в ячейке пусто.
# Детерминировано: один и тот же seed и (i, j) всегда дают то же самое.
func _cell_entry(i: int, j: int) -> Dictionary:
	if i == 0 and j == 0:
		return {"scene": room_scenes[0], "pos": Vector3.ZERO, "yaw": 0.0, "pillar": true}

	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(_world_seed, i, j))
	var roll := rng.randf()
	var dx := rng.randf_range(-jitter, jitter)
	var dz := rng.randf_range(-jitter, jitter)
	var scene_idx := rng.randi() % room_scenes.size()
	var yaw := float(rng.randi() % 4) * (PI / 2.0)
	var pillar := rng.randf() < pillar_chance

	var on_lattice := lattice_step > 0 and (posmod(i, lattice_step) == 0 or posmod(j, lattice_step) == 0)
	if not on_lattice and roll > extra_room_chance:
		return {}

	var x := i * cell_size + dx
	var z := j * cell_size + dz
	var y := noise.get_noise_2d(x, z) * height_range
	return {"scene": room_scenes[scene_idx], "pos": Vector3(x, y, z), "yaw": yaw, "pillar": pillar}


func _spawn_room(chunk: Node3D, e: Dictionary) -> void:
	var scene: PackedScene = e["scene"]
	var room: Node3D = scene.instantiate()
	room.position = e["pos"]
	room.rotation.y = e["yaw"]
	chunk.add_child(room)
	if e["pillar"]:
		_add_pillar(chunk, e["pos"], room)


# Столб от пола комнаты вниз, до воды (и чуть под неё)
func _add_pillar(chunk: Node3D, pos: Vector3, room: Node3D) -> void:
	var bottom := water_level - 5.0
	var top := pos.y - 0.2
	var height := top - bottom
	if height <= 0.0:
		return

	var box := BoxMesh.new()
	box.size = Vector3(pillar_width, height, pillar_width)
	var floor_mesh := room.get_node_or_null("Floor/MeshInstance3D") as MeshInstance3D
	if floor_mesh:
		box.material = floor_mesh.get_active_material(0)

	var mesh_instance := MeshInstance3D.new()
	mesh_instance.mesh = box

	var shape := BoxShape3D.new()
	shape.size = box.size
	var collision := CollisionShape3D.new()
	collision.shape = shape

	var body := StaticBody3D.new()
	body.add_child(mesh_instance)
	body.add_child(collision)
	body.position = Vector3(pos.x, bottom + height / 2.0, pos.z)
	chunk.add_child(body)


# ---------- игрок ----------

func _respawn() -> void:
	_player.global_position = _spawn_point
	if _player is CharacterBody3D:
		(_player as CharacterBody3D).velocity = Vector3.ZERO
	# стартовый чанк мог быть выгружен — вернуть его сразу
	var center := _chunk_of_cell(_cell_of(_spawn_point))
	_last_chunk = center
	_update_chunks(center, true)
	player_fell.emit()


# Считаем, на скольких разных комнатах игрок побывал (для задания "Jump between rooms")
func _check_visited() -> void:
	if _task_done:
		return
	var pos := _player.global_position
	var cell := _cell_of(pos)
	if cell == Vector2i.ZERO:
		return
	var e := _cell_entry(cell.x, cell.y)
	if e.is_empty():
		return
	var rp: Vector3 = e["pos"]
	var dy := pos.y - rp.y
	if Vector2(pos.x - rp.x, pos.z - rp.z).length() < 4.2 and dy > -0.5 and dy < 3.2:
		if not _visited.has(cell):
			_visited[cell] = true
			room_visited.emit(_visited.size())
			if _visited.size() >= rooms_to_visit:
				_task_done = true
				var q := get_node_or_null("/root/Quests")
				if q and q.has_method("complete"):
					q.complete(0)
