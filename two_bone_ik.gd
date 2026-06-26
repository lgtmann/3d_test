class_name TwoBoneIK
## Analytic 2-bone IK helpers for rigid mechanical legs.
## No Skeleton3D / skinning — we just position and rotate rigid Node3D segments.

## Returns the knee (mid-joint) GLOBAL position for a 2-segment chain.
## hip/target/pole are global positions; l1/l2 are the segment lengths.
static func solve_knee(hip: Vector3, target: Vector3, pole: Vector3,
		l1: float, l2: float) -> Vector3:
	var to_target := target - hip
	var d := to_target.length()
	# Clamp the reach so the leg can neither over-extend nor fold through itself.
	d = clampf(d, absf(l1 - l2) + 0.001, l1 + l2 - 0.001)
	var dir := to_target.normalized()
	# Angle between the upper segment and the hip->target line (law of cosines).
	var cos_a := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var a := acos(cos_a)
	# Bend direction = the pole hint, made perpendicular to dir.
	var bend := pole - hip
	bend = bend - dir * bend.dot(dir)
	if bend.length() < 0.001:
		bend = dir.cross(Vector3.UP)
	bend = bend.normalized()
	# Knee sits l1 from the hip, rotated by angle a toward the bend axis.
	return hip + (dir * cos(a) + bend * sin(a)) * l1

## Position a rigid segment at `from` and rotate it so its local -Z faces `to`.
## Builds the basis manually to stay robust when the segment is near-vertical
## (plain look_at() throws when the direction is parallel to the up vector).
static func aim(seg: Node3D, from: Vector3, to: Vector3) -> void:
	seg.global_position = from
	var z := from - to            # local +Z points away from target, so -Z faces it
	if z.length() < 0.0001:
		return
	z = z.normalized()
	var up := Vector3.UP
	if absf(z.dot(up)) > 0.99:
		up = Vector3.FORWARD       # fallback when the segment is vertical
	var x := up.cross(z).normalized()
	var y := z.cross(x).normalized()
	seg.global_transform.basis = Basis(x, y, z)
