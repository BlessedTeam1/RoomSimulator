
extends Control

func _ready():
	process_mode = Node.PROCESS_MODE_ALWAYS
	hide()

func resume():
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	$AnimationPlayer.play_backwards("PauseMenu")
	hide()

func pause():
	show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	$AnimationPlayer.play("PauseMenu")
	get_tree().paused = true


func _process(_delta):
	if Input.is_action_just_pressed("Pause"):
		if get_tree().paused:
			resume()
		else:
			pause()

func _on_resume_pressed():
	resume()

func _on_settings_pressed():
	pass

func _on_exit_pressed():
	get_tree().quit()
