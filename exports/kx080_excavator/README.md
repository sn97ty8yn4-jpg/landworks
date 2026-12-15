# KX080-3 excavator: model and parameter export

This folder holds everything another tool or model needs to change the
Landworks excavator accurately. It covers the visual model, every physics
body and joint, and every constant that tunes them. The data is read out of
the running game rather than copied by hand, so it matches what is played.

Regenerate it after any change (about 30 s, headless):

```
runtime/Godot_v4.6.3-stable_win64.exe --headless --path . --script res://tools/export_excavator.gd -- "<absolute path to this folder>"
```

`exports/.gdignore` keeps Godot from importing these copies. The game itself
loads its models from `landworks/assets/`, never from here.

## Files

| File | What it is |
|---|---|
| `parameters.json` | The full dump. See the next section. |
| `kx080_3_machine.glb` | The source visual model, as authored. It is a copy of `landworks/assets/engineered/kx080_3_machine.glb`. Edit the original. |
| `buckets_alloyzy.glb` | The source digging-bucket model, a copy of `landworks/assets/engineered/buckets_alloyzy.glb`. |
| `auger_drive.glb`, `auger_rotor.glb` | The post-hole auger attachment (M key), copies of `landworks/assets/auger/`. |
| `kx080_as_built.glb` | The assembled machine at its settled rest pose: every visual part on its physics body, plus the procedural pins, rams and track shoes. Use it to check fit, not as a source to edit. Collision boxes are not visible meshes, so they are not in it; `parameters.json` has them. |

## parameters.json

| Key | Contents |
|---|---|
| `about`, `physics_ticks_per_second`, `gravity` | Units and the solver set-up: Jolt at 120 Hz, g = 9.8. |
| `machine_root_transform` | Where the machine root sits in the world at rest. |
| `bodies[]` | One entry per RigidBody3D: mass, centre of mass, inertia, damping, friction material, collision layer and mask, rest transform (world and in the machine frame), collision exceptions, and every collision shape with its type, size and local transform. `inertia_diag` of 0 means Godot derives the inertia from the shapes; `inverse_inertia_diag` is the derived value. |
| `joints[]` | One entry per joint: bodies A and B, the frame (world and machine), the hinge axis, limits, motor target velocity, motor max impulse with its torque equivalent (impulse × 120), and flags. |
| `controller` | The controller's hinge table. Each row has its band (`limit_lower`/`limit_upper`, which the lever targets are clamped to), `build_angle`, `max_speed`, the measured angle, and the current `target_angles`. It also has notes on how levers become motion. |
| `scripts` | For every script in the chain, every constant and every script variable's value at rest. The chain is `physical_excavator_lab` → `excavator_work_lab` → `sandbox_excavator`, plus `rigged_machine_art`, `auger_tool`, `hydraulic_model` and `machine_input`. |
| `rig` | How the visual model is bound. `parts_on_bodies[]` gives every visual node, the body it rides and its transform on that body. `cylinders` gives each ram's barrel and rod pins. Also `MODEL_YAW`, which every bound part is turned by. |
| `source_glb_nodes[]` | The source GLB's node tree as authored: name, parent, local transform, model-space transform and mesh bounds. |

## Frames and units

- Units are metres, kilograms, seconds, radians, newtons and newton-metres.
- Godot axes: +Y is up, the machine faces **−Z**, and +X is the operator's right.
- The machine frame is the excavator root node; `rest_transform_in_machine` and `frame_in_machine` are given in it.
- The source GLB is authored facing +X. `rigged_machine_art._bind` turns every part by `MODEL_YAW` = +90° about Y to face −Z. A replacement model must either face +X like this one or change `MODEL_YAW`.
- A hinge turns about its joint frame's **+Z**; `axis_world` gives that axis. The controller's angle sign is in `hinges[id].axis`.

## The machine at a glance (from the export)

| Body | Mass | Origin in machine frame | Collision |
|---|---|---|---|
| `KX080_Lower_2200kg_Unfrozen` | 2200 kg | (0, 0, 0) | two track boxes 0.45 × 0.71 × 2.85 at x = ±0.875; friction 0.015 (traction is applied as forces, see below) |
| `KX080_UpperCounterweight_4710kg` | 4710 kg | (0, 0, 0) | box 2.0 × 0.94 × 2.45 at (0, 1.27, 0.2) |
| `KingPost_180kg` (boom swing bracket) | 180 kg | (0.10, 1.10, −1.0) | box 0.52 × 0.76 × 0.34 |
| `DozerBlade_320kg` | 320 kg | (0, 0.30, −0.62) | box 2.2 × 0.46 × 0.9 |
| `Boom_650kg` | 650 kg | (0.10, 1.36, −1.30) | box 0.46 × 0.46 × 3.6 along −Z |
| `Stick_400kg` | 400 kg | stick pin | box 0.34 × 0.34 × 1.75 along −Z |
| `Bucket_300kg` | 300 kg | bucket pin | shell box 1.05 × 0.55 × 0.8 plus lip box; friction 0.82 rough |

Total operating mass is 8170 kg (`TRACK_MACHINE_MASS_KG`). `Suspended_Test_Load` is **not** part
of the machine. It is the free 1500 kg crate prop that the lab script builds,
and `machine_part: false` marks it.

| Joint | A → B | Pin (machine frame) | Axis | Band (rad) | Torque cap |
|---|---|---|---|---|---|
| slew | lower → upper | (0, 0.80, 0) | Y | continuous (wrapped) | 25 kN·m fixed |
| offset | upper → king post | (0.10, 1.10, −1.0) | Y | −1.047 … 1.222 | 30 kN·m fixed |
| blade | lower → blade | (0, 0.30, −0.62) | X | −0.314 … 0.314 | 42 kN·m fixed |
| boom | king post → boom | (0.10, 1.36, −1.30) | X | `BOOM_BAND` −1.047 … 1.10 | hydraulic, ≤ 75 kN·m nominal |
| stick | boom → stick | boom tip, 3.6 m along | X | `ARM_BAND` −2.36 … −0.52 | hydraulic, ≤ 45 kN·m nominal |
| bucket | stick → bucket | stick tip, 1.75 m along | X | `BUCKET_BAND` −1.60 … 0.72 | hydraulic, ≤ 35 kN·m nominal |

Each joint's own Jolt limit is a symmetric backstop beyond its band. The band
is enforced by clamping the target, in `_advance_target`.

## How control becomes motion

1. **Levers.** Keys and the pad set commands from −1 to 1 (`machine_input.gd`; PLAY_README lists the keys). `sandbox_excavator._physics_process` moves the targets each tick by command × rate: boom 1.20, stick 1.40, bucket 1.00 (negated: curl is negative), blade 0.30 and offset 0.35 rad/s. The slew target moves at 0.50 rad/s and stays within `SLEW_MAX_LEAD` of the house.
2. **Hydraulics.** `excavator_work_lab._drive_hydraulics` turns target error into joint speed requests, using `LEAD_RAD`, `CUSHION_RAD`, `HOLD_SPEED_RADS` and `STOP_BRAKE_RAD`. `hydraulic_model.allocate` then shares pump flow between them (`MAIN_PUMP_FLOW_LPM` 144, `CIRCUIT_FLOW_LPM`, `NOMINAL_RADS`), and sets torque caps from pressure × `CYLINDER_MOMENT_M3` up to `MAIN_RELIEF_MPA` 29.4. A stalled circuit eases to `RELIEF_TORQUE_FRACTION`. So the boom, stick and bucket motor values in `joints[]` are **one tick's snapshot**; the constants are what set them.
3. **Tracks.** Tracks are not wheels. `_drive_tracks(left, right)` ray-casts four contact patches at (±0.86, 0.23, ±1.08) and applies forces:
   - drive: `TRACK_SPEED_FEEDBACK_N_PER_MPS` 36 kN per m/s of slip, limited by ground grip (`APPROX_DRY_GRASS_TRACK_MU` 0.56);
   - side: `TRACK_LATERAL_SKID_N_PER_MPS` and `LATERAL_GRIP_FRACTION`;
   - parking: `TRACK_BRAKE_N`.

   Lever × `TRAM_MPS` 1.25, clamped to `TRAM_MAX_MPS` 1.39 m/s, gives the commanded speed. The track boxes' friction is deliberately near zero, so these forces are the only traction.
4. **Visual rig.** `rigged_machine_art.attach_excavator` finds the GLB parts by name and re-parents each onto its body. Each frame it aims every ram between its `Pin_*_Base` and `Pin_*_Rod` nodes and steps the 39 shoes per side round the track loop (`TRACK_*` constants).

## Changing it accurately

- **Swapping the visual model.** Keep the GLB's part and pin names (`source_glb_nodes` lists them; the rig needs `Undercarriage`, `Upper_Swing`, `Boom_Swing_Bracket`, the boom, arm and bucket parts, and the ten `Pin_*` empties). Each part's pivot must be on the same pin as the physics joint in the joint table above. `rig.missing_parts` must come out empty.
- **Changing geometry** (boom or stick length, pin positions). These live in `physical_excavator_lab` (`BOOM_LENGTH`, `STICK_LENGTH`, `BUCKET_TIP`) and `excavator_work_lab` (`KING_POST_PIN`, `BLADE_PIN`, `SWING_BEARING_HEIGHT`). The bands and the visual pins must move with them.
- **Changing masses or torques.** Change the body masses and the `*_TORQUE_LIMIT_NM` and hydraulic constants. Stability over the front and side is tested, so check the tests below.

Do not relax the limits in the tests to make a change pass; they are the
acceptance gates for the machine. Run them with `RUN_INTEGRATION_TESTS.ps1`.

| Parameter area | Tests that gate it |
|---|---|
| Rig and part names, pins, rams | `rigged_model_smoke`, `machine_visual_smoke`, `detailed_skin_smoke`, `detailed_cab_smoke` |
| Bands, lever rates, controls | `machine_controls_smoke`, `machine_feel_smoke`, `pad_mapping_smoke` |
| Hydraulics, torque caps, relief | `hydraulic_smoke`, `boom_plant_smoke`, `full_bucket_smoke`, `chain_limit_smoke` |
| Tracks, tram speed, traction | `track_runaway_smoke`, `block_traction_smoke`, `sunken_recovery_smoke`, `work_pad_access_smoke` |
| Bucket geometry and digging | `earthwork_machine_smoke`, `earthworks_smoke`, `below_grade_smoke`, `material_mechanics_smoke`, `overhang_smoke` |
| Auger | `auger_smoke` |
| Stability and reset | `reset_smoke`, `slope_stability_smoke`, `sandbox_hook_smoke` |

## Known open issue

With the bucket planted and the boom pushed down hard to lift the front, the
machine slides about 1.1 m across the ground. The same test with slew held
also turns it about 33°. On a real machine the track grip would hold it
there. The cause is in the track contact model (point 3 above), not the
geometry.
