# IK Crawler Test

A standalone **Godot 4.6** prototype for a brain-in-a-jar walker. Everything is
built from primitive meshes in code — the point is to dial in **locomotion
feel** before importing real models. When the feel is right, only the mesh-
building functions need to change; all the movement logic stays put.

<!-- Add a screenshot/gif here once you have one. -->

## Running

Open the folder as a project in Godot 4.6+, or launch it directly:

```
Godot_v4.6.x.exe --path .
```

The main scene (`main.tscn`) builds the world, the crawler, and a chase camera.

## Controls

| Key | Action |
|-----|--------|
| Arrow keys | Drive — Up = forward, Down = back, Left/Right = turn |
| `1` / `2` / `3` | Feel preset: Heavy / Balanced / Skittish |
| `T` | Toggle locomotion: Legs ⇄ Tank treads |
| `[` / `]` | Fewer / more legs (3–10; applies in Legs mode) |
| `P` | Toggle pulsed locomotion (held key behaves like rapid tapping) |
| `Space` | Spider-bite strike (in place) |

Current mode, leg count, and pulse state are shown in the top-left HUD.

## What it does

- **Analytic 2-bone IK** for rigid mechanical legs — no `Skeleton3D`, no
  skinning. Leg segments are separate rigid meshes that hinge, so joints stay
  crisp (ideal for hard-surface / mechanical creatures).
- **Procedural gait** using two alternating phase groups. Works for any leg
  count 3–10; at 6 legs it resolves to the classic insect tripod gait.
- **Feel presets** (Heavy / Balanced / Skittish) that retune speed, accel,
  step cadence, body spring, terrain response, and pulse timing together.
- **Pulsed locomotion** — holding a direction emits an on/off thrust train that
  the inertia filter turns into repeated lunges (livelier than smooth motion).
- **In-place bite** — a timed rear-up → nose-down strike with a cosmetic jar
  jab; the body doesn't translate.
- **Sloshing water** — the jar's water surface is kept gravity-level and tipped
  by a damped 2D spring driven by the body's acceleration and turn rate.
- **Tank-tread mode** — two differential tracks with looping lugs; terrain is
  read from raycasts under the track footprint instead of feet.

## Architecture

| File | Role |
|------|------|
| `main.gd` / `main.tscn` | World, obstacles, lighting, chase camera; spawns the crawler |
| `hexapod_body.gd` | The body: input, presets, gait, treads, bite, terrain ride/tilt, HUD |
| `leg_ik.gd` | One procedural leg: stepping logic + IK solve |
| `two_bone_ik.gd` | Stateless analytic 2-bone IK helpers |
| `water_jar.gd` | The sloshing water column + brain |

Terrain handling is unified around a generic list of **ground-contact points**:
legs supply their feet, treads supply raycast hits, and the same ride-height +
slope-tilt code consumes either. Switching locomotion frees one subtree and
builds the other; the chassis (jar, water, bob, tilt, bite) is shared.

## Tuning

Feel presets live in the `PRESETS` dictionary in `hexapod_body.gd`. Some
high-leverage knobs:

- **Gait cadence** — `step_distance` (↓ = more frequent steps), `step_speed`
  (↑ = faster swing), `step_height`.
- **Weight** — `accel` (↓ = heavier), `spring_stiff` / `spring_damp` (the body
  sag), `plant_impulse` (thud depth).
- **Pulse** — `pulse_interval` (↓ = faster tapping), `pulse_on` (fraction of the
  cycle thrusting).
- **Water** (`water_jar.gd`) — `damping` (↓ = sloshes longer), `drive_gain`,
  `max_tilt`.
- **Treads** (`hexapod_body.gd`) — `TREAD_*` constants; lug count/size and
  scroll direction are in `_build_treads` / `_animate_treads`.

## Swapping in real models

Replace the primitive-building code with loaded meshes — the rest is untouched:

- **Legs**: `leg_ik.gd → _make_segment()` — load your separated, correctly-
  pivoted femur/tibia `.glb` parts (model them aiming down −Z) instead of boxes.
- **Body/jar**: `hexapod_body.gd → _build_body_mesh()`.
- **Treads**: `hexapod_body.gd → _build_treads()`.

## License

Personal prototype — no license set.
