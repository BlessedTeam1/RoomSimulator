extends Node
## Drives the demo: spins the 3D ring and steps the pixelate settings through a
## 4 second loop, so you can see pixel_size, palette_steps and dither change
## without touching anything. The shader needs no script. Leave this file out of
## your own project.

const LOOP_SECONDS := 4.0
# [start of the step in seconds, pixel_size, palette_steps, dither]
const STEPS := [
	[0.0, 4, 0, false],
	[0.5, 6, 5, true],
	[1.5, 6, 5, false],
	[2.25, 8, 0, false],
	[3.0, 1, 0, false],
	[3.5, 4, 0, false],
]

@onready var ring: MeshInstance3D = $World/Ring
@onready var effect: ColorRect = $PixelateLayer/Pixelate
@onready var caption: Label = $UILayer/Caption

var _time := 0.0


func _process(delta: float) -> void:
	_time = fmod(_time + delta, LOOP_SECONDS)
	var phase := _time / LOOP_SECONDS

	# One full turn per loop, so the last frame meets the first.
	ring.rotation = Vector3(deg_to_rad(65.0), phase * TAU, 0.0)

	var step: Array = STEPS[0]
	for candidate: Array in STEPS:
		if _time >= candidate[0]:
			step = candidate
	var material := effect.material as ShaderMaterial
	material.set_shader_parameter("pixel_size", step[1])
	material.set_shader_parameter("palette_steps", step[2])
	material.set_shader_parameter("dither", step[3])
	caption.text = _describe(step[1], step[2], step[3])


func _describe(pixel_size: int, palette_steps: int, dither: bool) -> String:
	if pixel_size == 1 and palette_steps == 0:
		return "pixel_size 1 · effect off"
	var text := "pixel_size %d" % pixel_size
	if palette_steps == 0:
		return text + " · palette off"
	return text + " · palette_steps %d · dither %s" % [palette_steps, "on" if dither else "off"]
