extends CharacterBody3D
## Multi-legged brain-in-a-jar crawler with switchable feel presets, pulsed
## locomotion, and an adjustable leg count (3-10).
##
## Legs are placed as left/right pairs spread along the body, plus one rear
## center leg when the count is odd. The gait uses two alternating phase groups
## (neighbors out of phase); at 6 legs this is exactly the classic tripod gait.
##
## In-game controls:
##   Arrow keys   drive (Up = fwd, Down = back, Left/Right = turn)
##   1 / 2 / 3    Heavy / Balanced / Skittish presets
##   [ / ]        fewer / more legs (3-10)
##   P            toggle pulsed locomotion

const LegIK := preload("res://leg_ik.gd")
const WaterJar := preload("res://water_jar.gd")

# --- tunables (all driven by the active preset) ---
var move_speed: float = 3.0
var turn_speed: float = 3.2
var accel: float = 16.0
var ride_speed: float = 13.0
var tilt_speed: float = 13.0
var pitch_gain: float = 0.7
var roll_gain: float = 0.7
var max_tilt: float = 0.17
var lean_gain: float = 0.03
var spring_stiff: float = 150.0
var spring_damp: float = 12.0
var plant_impulse: float = 0.28
var pulse_enabled: bool = true
var pulse_interval: float = 0.16
var pulse_on: float = 0.5

# --- geometry (fixed) ---
const BODY_HEIGHT: float = 0.9
const HIP_X: float = 0.45
const FOOT_X: float = 1.25
const L1: float = 0.6
const L2: float = 0.85
const LUNGE_DURATION: float = 0.5

# --- tread geometry ---
const TREAD_X: float = 0.55          # half-track width (left/right tread offset)
const TREAD_HALF_LEN: float = 0.75   # half the straight run length (z)
const TREAD_RADIUS: float = 0.22     # end-wheel radius
const TREAD_CLEARANCE: float = 0.6   # body origin height above ground on treads

const PRESETS := {
	"Heavy": {
		"move_speed": 1.2, "turn_speed": 1.1, "accel": 2.8,
		"ride_speed": 6.0, "tilt_speed": 5.0, "pitch_gain": 0.9, "roll_gain": 0.9,
		"max_tilt_deg": 13.0, "lean_gain": 0.06,
		"spring_stiff": 55.0, "spring_damp": 8.5, "plant_impulse": 0.9,
		"pulse_interval": 0.5, "pulse_on": 0.55,
		"step_distance": 0.55, "step_height": 0.2, "step_speed": 6.0,
	},
	"Balanced": {
		"move_speed": 2.0, "turn_speed": 2.0, "accel": 7.0,
		"ride_speed": 9.0, "tilt_speed": 8.0, "pitch_gain": 0.8, "roll_gain": 0.8,
		"max_tilt_deg": 12.0, "lean_gain": 0.05,
		"spring_stiff": 95.0, "spring_damp": 10.0, "plant_impulse": 0.5,
		"pulse_interval": 0.3, "pulse_on": 0.5,
		"step_distance": 0.4, "step_height": 0.24, "step_speed": 9.0,
	},
	"Skittish": {
		"move_speed": 3.0, "turn_speed": 3.2, "accel": 16.0,
		"ride_speed": 13.0, "tilt_speed": 13.0, "pitch_gain": 0.7, "roll_gain": 0.7,
		"max_tilt_deg": 10.0, "lean_gain": 0.03,
		"spring_stiff": 150.0, "spring_damp": 12.0, "plant_impulse": 0.28,
		"pulse_interval": 0.16, "pulse_on": 0.5,
		"step_distance": 0.3, "step_height": 0.28, "step_speed": 14.0,
	},
}

var _leg_count: int = 6
var _chassis: Node3D
var _legs: Array = []
var _group_a: Array = []
var _group_b: Array = []
var _prev_stepping: Array = []

var _planar_vel: Vector3 = Vector3.ZERO
var _bob_off: float = 0.0
var _bob_vel: float = 0.0
var _pulse_t: float = 0.0
var _was_moving: bool = false
var _lunge_t: float = 0.0
var _tilt_pitch: float = 0.0
var _tilt_roll: float = 0.0
var _mode: String = "Skittish"
var _hud: Label
var _water: Node3D
var _loco: String = "Legs"           # "Legs" or "Treads"
var _tread_nodes: Array = []         # top-level nodes to free on switch
var _tread_data: Array = []          # per-side {node, lugs, base, scroll, side}

func _ready() -> void:
	_chassis = Node3D.new()
	add_child(_chassis)
	_build_body_mesh()
	_water = WaterJar.new()
	_chassis.add_child(_water)
	_water.position = Vector3(0, 0.55, 0)   # jar center, in chassis space
	_water.build(0.28, 0.62)
	if _loco == "Treads":
		_build_treads()
	else:
		_build_legs(_leg_count)
	_build_hud()
	_apply_preset(_mode)

func _build_body_mesh() -> void:
	var base := MeshInstance3D.new()
	var bc := CylinderMesh.new()
	bc.top_radius = 0.55
	bc.bottom_radius = 0.55
	bc.height = 0.25
	base.mesh = bc
	base.material_override = _mat(Color(0.5, 0.35, 0.2))
	_chassis.add_child(base)

	var jar := MeshInstance3D.new()
	var jc := CylinderMesh.new()
	jc.top_radius = 0.34
	jc.bottom_radius = 0.34
	jc.height = 0.9
	jar.mesh = jc
	jar.position = Vector3(0, 0.6, 0)
	var jmat := _mat(Color(0.3, 0.8, 0.8, 0.4))
	jmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	jar.material_override = jmat
	_chassis.add_child(jar)

	# The brain now lives inside the water column (see WaterJar), built in _ready.

# Lay out `count` legs: left/right pairs spread front-to-back, + rear center if odd.
func _build_legs(count: int) -> void:
	var pairs := count / 2
	var has_center := (count % 2) == 1
	var half := 0.0
	if pairs > 1:
		half = minf(1.0, 0.3 * float(pairs - 1))   # how far legs spread along the body

	for p in pairs:
		var t := 0.5 if pairs == 1 else float(p) / float(pairs - 1)
		var z := lerpf(half, -half, t)              # hip position along the body
		var foot_z := z * 1.3                        # splay: front legs reach fwd, rear back
		# Right + left of this pair, assigned to opposite phase groups.
		_spawn_leg(Vector3(HIP_X, 0, z), Vector3(FOOT_X, -BODY_HEIGHT, foot_z),
				Vector3(1, 0, 0), p % 2)
		_spawn_leg(Vector3(-HIP_X, 0, z), Vector3(-FOOT_X, -BODY_HEIGHT, foot_z),
				Vector3(-1, 0, 0), (p + 1) % 2)

	if has_center:
		_spawn_leg(Vector3(0, 0, -half - 0.05), Vector3(0, -BODY_HEIGHT, -1.0),
				Vector3(0, 0, -1), pairs % 2)

	_prev_stepping.resize(_legs.size())
	_prev_stepping.fill(false)

func _spawn_leg(hip: Vector3, foot: Vector3, outward: Vector3, group: int) -> void:
	var leg: Node3D = LegIK.new()
	add_child(leg)
	leg.position = hip
	leg.l1 = L1
	leg.l2 = L2
	leg.outward = outward
	# Rest target is a child of the (un-rotated) leg node, so it tracks the body
	# and is freed automatically when the leg is rebuilt.
	var rest := Marker3D.new()
	leg.add_child(rest)
	rest.position = foot - hip
	leg.rest_target = rest
	leg.build_primitives()

	_legs.append(leg)
	if group == 0:
		_group_a.append(leg)
	else:
		_group_b.append(leg)

func _rebuild_legs() -> void:
	for leg in _legs:
		leg.queue_free()
	_legs.clear()
	_group_a.clear()
	_group_b.clear()
	_build_legs(_leg_count)
	_apply_preset(_mode)   # re-push step params onto the new legs + refresh HUD

func _set_leg_count(n: int) -> void:
	n = clampi(n, 3, 10)
	if n == _leg_count:
		return
	_leg_count = n
	if _loco == "Legs":
		_rebuild_legs()       # applied immediately
	else:
		_update_hud()         # treads active: takes effect when you switch back

func _mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	return m

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud = Label.new()
	_hud.position = Vector2(16, 40)
	layer.add_child(_hud)

func _update_hud() -> void:
	var p := "ON" if pulse_enabled else "OFF"
	_hud.text = "Feel: %s    [1] Heavy   [2] Balanced   [3] Skittish\nLoco: %s    [T] toggle       Legs: %d   [ and ] (3-10)\nPulse: %s    [P] toggle       [Space] lunge / bite" % [_mode, _loco, _leg_count, p]

func _apply_preset(name: String) -> void:
	if not PRESETS.has(name):
		return
	_mode = name
	var p: Dictionary = PRESETS[name]
	move_speed = p.move_speed
	turn_speed = p.turn_speed
	accel = p.accel
	ride_speed = p.ride_speed
	tilt_speed = p.tilt_speed
	pitch_gain = p.pitch_gain
	roll_gain = p.roll_gain
	max_tilt = deg_to_rad(p.max_tilt_deg)
	lean_gain = p.lean_gain
	spring_stiff = p.spring_stiff
	spring_damp = p.spring_damp
	plant_impulse = p.plant_impulse
	pulse_interval = p.pulse_interval
	pulse_on = p.pulse_on
	for leg in _legs:
		leg.step_distance = p.step_distance
		leg.step_height = p.step_height
		leg.step_speed = p.step_speed
	_update_hud()

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1: _apply_preset("Heavy")
			KEY_2: _apply_preset("Balanced")
			KEY_3: _apply_preset("Skittish")
			KEY_BRACKETLEFT: _set_leg_count(_leg_count - 1)
			KEY_BRACKETRIGHT: _set_leg_count(_leg_count + 1)
			KEY_T: _set_loco("Treads" if _loco == "Legs" else "Legs")
			KEY_SPACE:
				if _lunge_t <= 0.0:
					_lunge_t = LUNGE_DURATION
					if _water:
						_water.kick(Vector2(0, 1.2), 1.0)   # the jolt sloshes the water
			KEY_P:
				pulse_enabled = not pulse_enabled
				_update_hud()

func _physics_process(delta: float) -> void:
	# --- 1. pulsed input: while held, chop the input into on/off taps ---------
	var raw := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	var moving := raw.length() > 0.01
	if moving and not _was_moving:
		_pulse_t = 0.0
	_was_moving = moving
	var gate := 1.0
	if pulse_enabled and moving:
		_pulse_t += delta
		var phase := fmod(_pulse_t, pulse_interval)
		gate = 1.0 if phase < pulse_interval * pulse_on else 0.0
	var input := raw * gate
	var yaw_rate := -input.x * turn_speed

	# --- 2. inertial drive ----------------------------------------------------
	rotate_y(yaw_rate * delta)
	var fwd := -global_transform.basis.z
	var target_vel := fwd * (-input.y) * move_speed
	var prev_vel := _planar_vel
	_planar_vel = _planar_vel.move_toward(target_vel, accel * delta)

	# Spider-bite strike, IN PLACE: anticipation rear-up, snap nose-down, recover.
	# The body does not translate; only the chassis pitches and jabs.
	var lunge_pitch := 0.0
	var lunge_lurch := 0.0
	if _lunge_t > 0.0:
		_lunge_t -= delta
		var ph := clampf(1.0 - _lunge_t / LUNGE_DURATION, 0.0, 1.0)
		lunge_pitch = _lunge_strike_pitch(ph)
		lunge_lurch = _lunge_strike_lurch(ph)

	velocity = _planar_vel
	velocity.y = 0.0
	move_and_slide()

	# --- 3. locomotion-specific update + gather ground contacts ---------------
	var contacts: Array = []
	var clearance := BODY_HEIGHT
	if _loco == "Legs":
		_step_group(_group_a, _group_b)
		_step_group(_group_b, _group_a)
		for idx in _legs.size():
			var leg = _legs[idx]
			contacts.append(leg.current_foot())
			var stepping: bool = leg.is_stepping()
			if _prev_stepping[idx] and not stepping:
				_bob_vel -= plant_impulse     # plant impacts kick the sag spring
			_prev_stepping[idx] = stepping
	else:
		_animate_treads(delta, fwd.dot(_planar_vel), yaw_rate)
		contacts = _tread_contacts()
		clearance = TREAD_CLEARANCE

	# --- 4. ride height + slope tilt, from the contact points -----------------
	var sum_y := 0.0
	var front := 0.0; var back := 0.0; var left := 0.0; var right := 0.0
	var fn := 0; var bn := 0; var ln := 0; var rn := 0
	for c in contacts:
		sum_y += c.y
		var lp := to_local(c)
		if lp.z < 0.0:
			front += c.y; fn += 1
		else:
			back += c.y; bn += 1
		if lp.x > 0.0:
			right += c.y; rn += 1
		else:
			left += c.y; ln += 1

	var n := maxf(1.0, float(contacts.size()))
	var target_h := (sum_y / n) + clearance
	position.y = lerpf(position.y, target_h, clampf(ride_speed * delta, 0.0, 1.0))

	# --- 5. chassis sag spring ------------------------------------------------
	_bob_vel += (-_bob_off * spring_stiff - _bob_vel * spring_damp) * delta
	_bob_off += _bob_vel * delta
	_chassis.position.y = _bob_off
	_chassis.position.z = lunge_lurch       # cosmetic forward jab during a bite

	# --- 6. chassis tilt: slope alignment + accel/brake weight shift ----------
	var pitch_slope := 0.0
	var roll := 0.0
	if fn > 0 and bn > 0:
		pitch_slope = ((back / bn) - (front / fn)) * pitch_gain
	if ln > 0 and rn > 0:
		roll = ((right / rn) - (left / ln)) * roll_gain
	var fwd_accel := fwd.dot(_planar_vel - prev_vel) / maxf(delta, 0.0001)
	var pitch := pitch_slope - fwd_accel * lean_gain
	pitch = clampf(pitch, -max_tilt, max_tilt)
	roll = clampf(roll, -max_tilt, max_tilt)
	var k := clampf(tilt_speed * delta, 0.0, 1.0)
	_tilt_pitch = lerpf(_tilt_pitch, pitch, k)
	_tilt_roll = lerpf(_tilt_roll, roll, k)
	_chassis.rotation.x = _tilt_pitch + lunge_pitch   # lunge strikes on top of terrain tilt
	_chassis.rotation.z = _tilt_roll

	# --- 7. water slosh: driven by this frame's acceleration + turn rate -------
	_water.update(_planar_vel - prev_vel, yaw_rate, delta)

# Pitch overlay for the bite: rear up (anticipation) -> snap nose-down -> recover.
func _lunge_strike_pitch(ph: float) -> float:
	if ph < 0.2:
		return -deg_to_rad(18.0) * (ph / 0.2)                    # rear up
	elif ph < 0.5:
		return lerpf(-deg_to_rad(18.0), deg_to_rad(28.0), (ph - 0.2) / 0.3)  # strike down
	else:
		return lerpf(deg_to_rad(28.0), 0.0, (ph - 0.5) / 0.5)    # recover

# Cosmetic forward jab of the jar during the bite (local +Z = back, -Z = forward).
func _lunge_strike_lurch(ph: float) -> float:
	if ph < 0.2:
		return 0.05 * (ph / 0.2)                                 # tiny pull-back
	elif ph < 0.5:
		return lerpf(0.05, -0.18, (ph - 0.2) / 0.3)             # jab forward
	else:
		return lerpf(-0.18, 0.0, (ph - 0.5) / 0.5)             # settle back

# ---------------------------------------------------------------------------
# Locomotion switching
# ---------------------------------------------------------------------------

func _set_loco(mode: String) -> void:
	if mode == _loco:
		return
	_loco = mode
	if mode == "Treads":
		_free_legs()
		_build_treads()
	else:
		_free_treads()
		_build_legs(_leg_count)
	_apply_preset(_mode)   # refreshes HUD; re-pushes step params if legs exist

func _free_legs() -> void:
	for leg in _legs:
		leg.queue_free()
	_legs.clear()
	_group_a.clear()
	_group_b.clear()
	_prev_stepping.clear()

func _free_treads() -> void:
	for nd in _tread_nodes:
		nd.queue_free()
	_tread_nodes.clear()
	_tread_data.clear()

# ---------------------------------------------------------------------------
# Treads: two differential tracks with lugs that loop around an oval path
# ---------------------------------------------------------------------------

func _build_treads() -> void:
	# Hull connecting the tracks.
	var hull := MeshInstance3D.new()
	var hb := BoxMesh.new()
	hb.size = Vector3(2.0 * TREAD_X, 0.3, 1.7)
	hull.mesh = hb
	hull.position = Vector3(0, -0.2, 0)
	hull.material_override = _mat(Color(0.35, 0.37, 0.4))
	add_child(hull)
	_tread_nodes.append(hull)

	var node_y := -TREAD_CLEARANCE + TREAD_RADIUS
	for side in [-1, 1]:
		var node := Node3D.new()
		add_child(node)
		node.position = Vector3(side * TREAD_X, node_y, 0)
		_tread_nodes.append(node)

		var plate := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.1, 2.0 * TREAD_RADIUS, 2.0 * TREAD_HALF_LEN)
		plate.mesh = pm
		plate.material_override = _mat(Color(0.2, 0.2, 0.22))
		node.add_child(plate)

		var lugs: Array = []
		var base: Array = []
		var per := _tread_perimeter()
		var count := 16
		for i in count:
			var lug := MeshInstance3D.new()
			var lm := BoxMesh.new()
			lm.size = Vector3(0.18, 0.09, 0.13)
			lug.mesh = lm
			lug.material_override = _mat(Color(0.12, 0.12, 0.13))
			node.add_child(lug)
			lugs.append(lug)
			base.append(per * float(i) / float(count))
		_tread_data.append({"node": node, "lugs": lugs, "base": base, "scroll": 0.0, "side": side})

# fspeed = body forward speed; yaw = turn rate (for differential track scroll).
func _animate_treads(delta: float, fspeed: float, yaw: float) -> void:
	var per := _tread_perimeter()
	for d in _tread_data:
		var side := float(d["side"])
		var tspeed := fspeed + yaw * side * TREAD_X        # differential drive
		d["scroll"] = d["scroll"] - tspeed * delta          # bottom track moves rearward
		var lugs: Array = d["lugs"]
		var base: Array = d["base"]
		for i in lugs.size():
			var s := fposmod(base[i] + d["scroll"], per)
			var pt := _tread_point(s)
			lugs[i].position = Vector3(side * 0.06, pt.y, pt.x)

# Four raycasts under the track footprint -> contact points for ride/tilt.
func _tread_contacts() -> Array:
	var pts: Array = []
	var space := get_world_3d().direct_space_state
	for cx in [-TREAD_X, TREAD_X]:
		for cz in [-TREAD_HALF_LEN, TREAD_HALF_LEN]:
			var o := to_global(Vector3(cx, 0.0, cz))
			var q := PhysicsRayQueryParameters3D.create(o + Vector3.UP * 1.5, o + Vector3.DOWN * 3.0)
			var hit := space.intersect_ray(q)
			if hit:
				pts.append(hit.position)
			else:
				pts.append(o - Vector3(0, TREAD_CLEARANCE, 0))
	return pts

func _tread_perimeter() -> float:
	return 2.0 * (2.0 * TREAD_HALF_LEN) + 2.0 * PI * TREAD_RADIUS

# Position along the oval track for arc-length s in [0, perimeter). Returns (z, y).
func _tread_point(s: float) -> Vector2:
	var l := TREAD_HALF_LEN
	var r := TREAD_RADIUS
	var straight := 2.0 * l
	var arc := PI * r
	if s < straight:                                    # bottom run, back -> front
		return Vector2(-l + s, -r)
	s -= straight
	if s < arc:                                         # front semicircle, bottom -> top
		var a := -PI / 2.0 + (s / arc) * PI
		return Vector2(l + r * cos(a), r * sin(a))
	s -= arc
	if s < straight:                                    # top run, front -> back
		return Vector2(l - s, r)
	s -= straight
	var a2 := PI / 2.0 + (s / arc) * PI                 # back semicircle, top -> bottom
	return Vector2(-l + r * cos(a2), r * sin(a2))

func _step_group(group: Array, other: Array) -> void:
	for l in other:
		if l.is_stepping():
			return
	for l in group:
		if not l.is_stepping() and l.drift() > l.step_distance:
			l.begin_step()
