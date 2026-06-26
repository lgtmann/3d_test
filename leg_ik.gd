extends Node3D
## One procedurally-animated leg.
## The leg node's own origin IS the hip. It owns two rigid segments (femur,
## tibia) built from primitives, and it keeps its foot planted on the ground
## until the body drags the rest target too far away, then takes a step.

# --- configured by the body before build_primitives() ---
var rest_target: Marker3D            # foot "home" spot (child of the body)
var l1: float = 0.6                  # femur length
var l2: float = 0.85                 # tibia length
var outward: Vector3 = Vector3.FORWARD  # which way this leg points (for the knee pole)

# --- step tuning (skittish: short, quick, high-cadence plucks) ---
var step_distance: float = 0.3       # drift before the foot lifts (small = frequent)
var step_height: float = 0.28        # quick high pluck
var step_speed: float = 14.0         # very fast swing

var femur: Node3D
var tibia: Node3D

var _foot: Vector3                   # current planted foot position (global)
var _stepping: bool = false
var _from: Vector3
var _to: Vector3
var _t: float = 0.0
var _ready_done: bool = false

func build_primitives() -> void:
	femur = _make_segment(l1, Color(0.55, 0.4, 0.25))
	add_child(femur)
	tibia = _make_segment(l2, Color(0.42, 0.30, 0.18))
	add_child(tibia)

func _make_segment(length: float, col: Color) -> Node3D:
	var n := Node3D.new()
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.1, 0.1, length)
	mi.mesh = bm
	mi.position = Vector3(0, 0, -length * 0.5)   # extend from the joint along -Z
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mi.material_override = mat
	n.add_child(mi)
	return n

func _ready() -> void:
	# Place the foot once transforms are valid (avoid raycasting this early).
	call_deferred("_init_foot")

func _init_foot() -> void:
	if rest_target:
		_foot = rest_target.global_position
	_ready_done = true

func is_stepping() -> bool:
	return _stepping

# Current planted/swinging foot position (global), for body bob & terrain tilt.
func current_foot() -> Vector3:
	return _foot

func drift() -> float:
	return _foot.distance_to(_desired_plant())

# Where the foot wants to be right now: rest target, raycast down to the ground.
func _desired_plant() -> Vector3:
	var p := rest_target.global_position
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 1.5, p + Vector3.DOWN * 3.0)
	var hit := space.intersect_ray(q)
	return hit.position if hit else p

func begin_step() -> void:
	_stepping = true
	_t = 0.0
	_from = _foot
	_to = _desired_plant()

func _physics_process(delta: float) -> void:
	if not _ready_done:
		return
	if _stepping:
		_t += delta * step_speed
		var t := clampf(_t, 0.0, 1.0)
		_foot = _from.lerp(_to, t)
		_foot.y += sin(t * PI) * step_height     # lift in an arc
		if t >= 1.0:
			_stepping = false
			_foot = _to
	_solve()

func _solve() -> void:
	if femur == null:
		return
	var hip := global_position
	var pole := hip + Vector3.UP * 2.0 + outward * 2.0
	var knee := TwoBoneIK.solve_knee(hip, _foot, pole, l1, l2)
	TwoBoneIK.aim(femur, hip, knee)
	TwoBoneIK.aim(tibia, knee, _foot)
