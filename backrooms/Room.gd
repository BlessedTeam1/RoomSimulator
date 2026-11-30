@tool
class_name Room
extends Node3D

# Стороны комнаты. Порядок важен: противоположная сторона = (dir + 2) % 4
enum Dir { NORTH, EAST, SOUTH, WEST }

# Какая заглушка закрывает какую сторону
@onready var plugs := {
	Dir.NORTH: $Plugs/PlugNorth,
	Dir.EAST: $Plugs/PlugEast,
	Dir.SOUTH: $Plugs/PlugSouth,
	Dir.WEST: $Plugs/PlugWest,
}


# Открывает проход: удаляем заглушку этой стороны
func open_door(dir: Dir) -> void:
	if plugs.has(dir):
		plugs[dir].queue_free()
		plugs.erase(dir)  # повторный вызов ничего не ломает
