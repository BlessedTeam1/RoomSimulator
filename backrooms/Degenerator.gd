extends Node3D

@export var room_scene: PackedScene

func _ready() -> void:
	for x in 5:
		for z in 5:
			for y in 5:
				var room = room_scene.instantiate()
				room.position = Vector3(x * 10, y * 0, z * 10) * (-1)
				add_child(room)
