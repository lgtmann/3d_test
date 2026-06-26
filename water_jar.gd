extends Node3D
## Sloshing water column for the brain jar.
##
## The water surface is kept GRAVITY-LEVEL each frame (it ignores the body's
## bob/tilt/bite) and a damped 2D spring tips it around when the body
## accelerates, stops, or turns — so it reads as liquid with inertia, not a
## rigid block glued to the jar.

@export var stiffness: float = 70.0     # spring back to level (higher = stiffer)
@export var damping: float = 5.0        # lower = sloshes longer
@export var drive_gain: float = 2.2     # accel -> slosh tilt
@export var yaw_gain: float = 0.025     # turning -> sideways slosh
@export var max_tilt: float = deg_to_rad(13.0)

var _surface: Node3D                     # holds the water mesh + brain; gets the tilt
var _slosh: Vector2 = Vector2.ZERO       # tilt around (x = roll/Z-axis, y = pitch/X-axis)
var _slosh_vel: Vector2 = Vector2.ZERO

func build(radius: float, height: float) -> void:
	_surface = Node3D.new()
	add_child(_surface)

	var water := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = height
	water.mesh = cyl                     # centered on _surface origin -> tilts about its middle
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.2, 0.75, 0.85, 0.55)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.1
	mat.metallic = 0.0
	water.material_override = mat
	_surface.add_child(water)

	var brain := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.16
	sm.height = 0.32
	brain.mesh = sm
	brain.position = Vector3(0, height * 0.22, 0)   # floats a bit above the water's middle
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.92, 0.72, 0.72)
	brain.material_override = bmat
	_surface.add_child(brain)

# An instantaneous slosh impulse (e.g. the jolt of a bite). dir is (right, forward).
func kick(dir: Vector2, strength: float) -> void:
	_slosh_vel += dir * strength

# dv = this frame's world velocity change; yaw_rate = body turn rate (rad/s).
func update(dv: Vector3, yaw_rate: float, delta: float) -> void:
	# Water piles up opposite to horizontal acceleration; turning pushes sideways.
	_slosh_vel.y += -dv.z * drive_gain
	_slosh_vel.x += -dv.x * drive_gain
	_slosh_vel.x += yaw_rate * yaw_gain
	# Damped spring back toward level.
	_slosh_vel += (-_slosh * stiffness - _slosh_vel * damping) * delta
	_slosh += _slosh_vel * delta
	_slosh.x = clampf(_slosh.x, -max_tilt, max_tilt)
	_slosh.y = clampf(_slosh.y, -max_tilt, max_tilt)

	# Force the surface to a gravity-level basis + slosh, keeping its parent-driven
	# position (so it still follows the jar as the body bobs and moves).
	var desired := Basis().rotated(Vector3(1, 0, 0), _slosh.y).rotated(Vector3(0, 0, 1), -_slosh.x)
	var gt := _surface.global_transform
	gt.basis = desired
	_surface.global_transform = gt
