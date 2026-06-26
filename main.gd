extends Node3D
## Test harness: builds the world (ground, light, a few obstacles), spawns the
## crawler, and runs a chase camera. Everything is primitives so you can feel
## the gait before importing real models.

const Hexapod := preload("res://hexapod_body.gd")

var _cam: Camera3D
var _target: Node3D

func _ready() -> void:
	_build_environment()
	_target = Hexapod.new()
	add_child(_target)
	_target.position = Vector3(0, 0.9, 0)   # = BODY_HEIGHT
	_build_camera()
	_build_hud()

func _build_environment() -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, -40, 0)
	light.shadow_enabled = true
	add_child(light)

	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.13, 0.15, 0.18)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.4, 0.42, 0.5)
	env.ambient_light_energy = 0.7
	we.environment = env
	add_child(we)

	_add_box(Vector3(0, -0.1, 0), Vector3(40, 0.2, 40), Color(0.3, 0.32, 0.34))  # ground

	# Obstacles so terrain adaptation is visible as it crawls over them.
	_add_box(Vector3(2.6, 0.15, 0.0), Vector3(2.0, 0.3, 4.0), Color(0.45, 0.4, 0.35))
	_add_box(Vector3(-2.2, 0.3, 1.6), Vector3(1.4, 0.6, 1.4), Color(0.5, 0.43, 0.35))
	var ramp := _add_box(Vector3(0, 0.1, -3.6), Vector3(4.0, 0.2, 3.0), Color(0.4, 0.45, 0.4))
	ramp.rotation_degrees = Vector3(-15, 0, 0)

func _add_box(pos: Vector3, size: Vector3, col: Color) -> StaticBody3D:
	var b := StaticBody3D.new()
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mi.material_override = mat
	b.add_child(mi)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	b.add_child(cs)
	b.position = pos
	add_child(b)
	return b

func _build_camera() -> void:
	_cam = Camera3D.new()
	add_child(_cam)
	_cam.current = true

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	var label := Label.new()
	label.text = "Arrow keys:  Up = forward, Down = back, Left/Right = turn"
	label.position = Vector2(16, 12)
	layer.add_child(label)
	add_child(layer)

func _process(_delta: float) -> void:
	if _target:
		var t := _target.global_position
		var back := _target.global_transform.basis.z   # behind the crawler
		_cam.global_position = t + back * 6.0 + Vector3(0, 4.0, 0)
		_cam.look_at(t + Vector3(0, 0.4, 0), Vector3.UP)
