extends CharacterBody3D

# Настройки игрока
@export var speed = 5.0
@export var fly_speed = 15.0
@export var jump_velocity = 20.0
@export var mouse_sensitivity = 0.002
var can_control: bool = true
# God Mode / Noclip
var is_god_mode: bool = false
var collision_shape: CollisionShape3D

# Получаем камеру и голову
@onready var head = $Head

# Гравитация из настроек проекта
var gravity = ProjectSettings.get_setting("physics/3d/default_gravity")

# UI элементы меню
var menu_canvas: CanvasLayer
var unstuck_button: Button

func _ready():
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	
	# Ищем коллизию игрока для отключения в God Mode
	for child in get_children():
		if child is CollisionShape3D:
			collision_shape = child
			break
			

func reload_level():
	get_tree().reload_current_scene()

func _input(event):
	if event.is_action_pressed("Reload"):
		reload_level()

func _unhandled_input(event):
	if not can_control:
		return
	# Переключение God Mode по F12
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F12:
			toggle_god_mode()

	# Управление камерой мышью
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * mouse_sensitivity)
		head.rotate_x(-event.relative.y * mouse_sensitivity)
		head.rotation.x = clamp(head.rotation.x, deg_to_rad(-89), deg_to_rad(89))

	# Открытие / закрытие меню по Escape
	

	# Захват мыши при клике по экрану (если меню закрыто)
	if event is InputEventMouseButton and event.pressed:
		if Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and not menu_canvas.visible:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _physics_process(delta):
	if not can_control:
		velocity = Vector3.ZERO
		return
  
	if is_god_mode:
		_process_god_mode(delta)
	else:
		_process_normal_movement(delta)

func _process_normal_movement(delta):
	# Гравитация
	if not is_on_floor():
		velocity.y -= gravity * delta

	# Прыжок
	if Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = jump_velocity

	# Вектор движения
	var input_dir = Input.get_vector("move_left", "move_right", "move_forward", "move_backward")
	var direction = (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()

	if direction:
		velocity.x = direction.x * speed
		velocity.z = direction.z * speed
	else:
		velocity.x = move_toward(velocity.x, 0, speed)
		velocity.z = move_toward(velocity.z, 0, speed)

	move_and_slide()

func _process_god_mode(delta):
	# Направление от камеры (полный 3D полёт с полным наклоном)
	var input_dir = Input.get_vector("move_left", "move_right", "move_forward", "move_backward")
	var fly_dir = (head.global_transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	
	# Подъем / спуск на Пробел и Ctrl / Shift (по усмотрению)
	var vertical = 0.0
	if Input.is_action_pressed("jump"):
		vertical += 1.0
	if Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_SHIFT):
		vertical -= 1.0
		
	fly_dir.y += vertical

	velocity = fly_dir.normalized() * fly_speed
	global_position += velocity * delta

func toggle_god_mode():
	is_god_mode = !is_god_mode
	velocity = Vector3.ZERO
	if collision_shape:
		collision_shape.disabled = is_god_mode
	print("God Mode: ", "ВКЛ" if is_god_mode else "ВЫКЛ")

# --- Вайб-код UI (быстрое меню без создания отдельной сцены) ---


func _on_unstuck_pressed():
	# Подбрасываем игрока вверх и сбрасываем скорость
	global_position.y += 3.0
	velocity = Vector3.ZERO
