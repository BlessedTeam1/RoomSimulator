extends Area3D
## Предмет на полу: подходишь — подбираешь. Кидай на сцену как Area3D,
## вешай этот скрипт, в инспекторе выбирай item_id и count.
## Если внутри нет своих нод, сам создаёт коллизию и светящийся кубик.

@export var item_id: String = "battery"
@export var count: int = 1
@export var spin_speed: float = 1.5


func _ready() -> void:
	collision_layer = 0
	collision_mask = 1
	if get_child_count() == 0:
		var shape := CollisionShape3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = 0.8
		shape.shape = sphere
		add_child(shape)

		var color: Color = Inventory.ITEMS.get(item_id, {}).get("color", Color.WHITE)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = 0.8
		var mesh := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3.ONE * 0.3
		mesh.mesh = box
		mesh.material_override = mat
		add_child(mesh)
	body_entered.connect(_on_body_entered)


func _process(delta: float) -> void:
	rotate_y(spin_speed * delta)


func _on_body_entered(body: Node3D) -> void:
	if not body is CharacterBody3D:
		return
	var left: int = Inventory.add(item_id, count)
	if left <= 0:
		queue_free()
	else:
		count = left   # не влезло — оставляем остаток на полу
