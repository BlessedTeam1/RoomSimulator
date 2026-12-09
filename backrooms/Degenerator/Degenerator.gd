extends Node3D

# Виды комнат (поправь пути, если файлы лежат в другой папке)
var room_scenes: Array[PackedScene] = [
	preload("res://Rooms/Room.tscn"),
	preload("res://Rooms/Room2.tscn"),
	preload("res://Rooms/Room3.tscn"),
]

@export var seed_value := 0               # 0 = каждый раз новый мир
@export var room_count := 40              # сколько комнат хотим
@export var area_radius := 120.0          # радиус, где раскидываем комнаты
@export var min_distance := 18.0          # минимум между центрами комнат
@export var water_level := -50.0          # высота моря (Ocean у тебя на y = -50)
@export var height_range := 14.0          # разброс высоты комнат
@export var noise_frequency := 0.012      # масштаб "холмов": меньше = плавнее
@export_range(0.0, 1.0) var pillar_chance := 0.6
@export var pillar_width := 3.0

var rng := RandomNumberGenerator.new()
var noise := FastNoiseLite.new()
var placed: Array[Vector3] = []


func _ready() -> void:
	var s := seed_value if seed_value != 0 else randi() % 1000000
	rng.seed = s
	noise.noise_type = FastNoiseLite.TYPE_PERLIN
	noise.seed = s
	noise.frequency = noise_frequency

	# Стартовая комната в (0, 0, 0): там стоит игрок
	_place_room(room_scenes[0], Vector3.ZERO, 0.0)
	_scatter_rooms()
	print("Комнат: ", placed.size(), "  seed: ", s)


func _scatter_rooms() -> void:
	var attempts := room_count * 30
	while placed.size() < room_count and attempts > 0:
		attempts -= 1

		# случайная точка в круге (sqrt даёт равномерное распределение)
		var angle := rng.randf() * TAU
		var radius := sqrt(rng.randf()) * area_radius
		var x := cos(angle) * radius
		var z := sin(angle) * radius

		if not _is_free(x, z):
			continue

		# высота берётся из шума: соседи примерно на одном уровне
		var y := noise.get_noise_2d(x, z) * height_range
		var scene: PackedScene = room_scenes[rng.randi() % room_scenes.size()]
		var yaw := (rng.randi() % 4) * (PI / 2.0)  # 0 / 90 / 180 / 270 градусов
		_place_room(scene, Vector3(x, y, z), yaw)


# Свободна ли точка: проверяем расстояние до уже стоящих комнат (по XZ)
func _is_free(x: float, z: float) -> bool:
	for p in placed:
		if Vector2(p.x, p.z).distance_to(Vector2(x, z)) < min_distance:
			return false
	return true


func _place_room(scene: PackedScene, pos: Vector3, yaw: float) -> void:
	var room: Node3D = scene.instantiate()
	room.position = pos
	room.rotation.y = yaw
	add_child(room)
	placed.append(pos)

	if rng.randf() < pillar_chance:
		_add_pillar(pos, room)


# Столб от пола комнаты вниз, до воды (и чуть под неё)
func _add_pillar(pos: Vector3, room: Node3D) -> void:
	var bottom := water_level - 5.0
	var top := pos.y - 0.2               # нижняя грань пола комнаты
	var height := top - bottom
	if height <= 0.0:
		return

	var box := BoxMesh.new()
	box.size = Vector3(pillar_width, height, pillar_width)

	# материал берём у пола комнаты, чтобы столб выглядел так же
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
	add_child(body)




func _on_play_pressed() -> void:
	pass # Replace with function body.


func _on_settings_pressed() -> void:
	pass # Replace with function body.


func _on_exit_pressed() -> void:
	pass # Replace with function body.
