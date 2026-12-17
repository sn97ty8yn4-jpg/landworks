# Durham Park Sandbox — Derelict timber machinery shed V1

## Deliverables
A 12 × 8 m four-bay, timber-framed, corrugated-iron machinery shed, with open central bays, rust, missing sheets, a partially exposed roof and loose timber on the ground. The framing is intentionally recoverable; there is no permanent floor or slab, only individual concrete footings. Ground shown in the preview is not part of the GLB.

- `derelict_shed.glb`: assembled model, metre scale, +Y up, 209 individually named mesh nodes, 52,362 triangles, 11 embedded procedural textures. Approx. 2.4 MB. Each piece has a local origin at its centre for physical handling.
- `shed_manifest.json`: IDs, local collision dimensions, masses, support dependencies, impulse thresholds, salvage type and suggested local grapple/lifting points. These are game values, not certified structural calculations.
- `destructible_shed.gd` / `derelict_shed.tscn`: Godot 4 adapter, with initially frozen rigid bodies, per-piece damage and gravity release on support loss. Footings remain fixed. No external add-on needed.
- `salvage/`: standalone, centre-pivot GLBs for post, 8 m cross tie, eave beam, wall rail, brace, rafter and purlin. Intended for building a timber salvage/fencing workflow later; do not spawn these as duplicates of salvaged shed parts.
- `preview_front.png` / `preview_rear.png`: depth-buffer render of actual geometry and textures, not concept art.
- `build_shed.py`, `render_preview.py`: deterministic source for mesh/texture regeneration. Dependencies: numpy, scipy, Pillow; optional matplotlib for the builder's alternate preview.

## Install
1. Copy this folder's contents to `res://assets/durham_shed_v1/` in the Godot game. This exact path is used by the provided TSCN; if you use a different folder, edit its ext_resource path. Alternatively attach `destructible_shed.gd` to a Node3D and keep the script, GLB and JSON beside one another.
2. Allow Godot to import the GLB. Instance `derelict_shed.tscn` in the world. Position on reasonably flat terrain, at scale 1. Do not add a second copy of the assembled GLB (the script instances it).
3. Set `piece_layer` and `piece_mask` to the existing world, vehicle, grab, and loose-object collision masks. Make sure the game's physics and any custom excavator solver query the layer. Keep the root stationary after physics starts.
4. Route existing bucket/blade/vehicle impact events into the scene. Prefer the actual collider:

```gdscript
if is_instance_valid(collider) and collider.has_meta("shed_owner"):
    var shed = collider.get_meta("shed_owner")
    shed.hit_piece(collider, contact_impulse_world, contact_point_world)
```

Impulse must be N*s, not force in N. If the solver computes force, integrate force over the contact timestep; use measured or bounded estimates and avoid repeatedly counting one collision event. If only point/impulse are available, call `shed.apply_demolition_hit(point, impulse, 0.45)`. The script does not assume a specific existing excavator controller or automatically estimate impacts from overlapping meshes. `damage_multiplier` is exposed for gameplay calibration. A released body is physically movable; don't forward the same engine impulse twice to an already released body.

5. Existing chain/grab integration: the rigid body has `shed_piece_id`, `salvage_type`, `grip_points_local_m` and `mass_kg` metadata. Pass chain tension/contact impulses to the same damage hook. `release_piece(id)` is a manual debug/test or scripted disassembly hook, not a replacement for the load threshold in normal gameplay. `get_salvage_body(id)` returns the existing released timber body. Keep each salvaged body and its identity; no duplicate object or inventory item until the game explicitly converts it. The later fencing system can consume these bodies or their IDs and place them upright/in rails. This pack does not implement fence construction or modify the existing concrete Lego blocks.
6. For exported builds, include `*.json` in the Godot non-resource export filters. The builder and render scripts are offline tools only and need not ship with the game.

## Mechanics and scale
12 concrete footings; 12 posts (main posts 230 × 230 mm, approximately 135 kg each); 13 major beams (8 m cross ties and 3 m eave beams); 10 rafters; 9 knee braces; 32 purlins; 30 wall rails; 3 loose rails. Total 109 recoverable timber elements. The 8 m × 270 × 300 mm cross ties are about 505 kg each. Main frame eaves 3.45 m, ridge 5.05 m before cladding and weathered edges. 88 iron cladding/capping pieces; each remains a separate rigid body when released.

The support graph is a deliberately simplified, directed connection model: remove a structural post, and its associated cross tie, roof members and affected sheets can become unsupported and drop. Releasing only a sheet does not remove the frame. The system does not simulate bending timber, connection moments, partial hinge rotation or stress redistribution; the damage state comes from real independently moving components, not swapping a single whole-building mesh. Flat box collision proxies are used, including for bent and sloped-cut sheets. A small clearance is applied to reduce initial overlap but a first in-engine collapse test should check adjacent part contact, debris stacking, physics solver performance and the game's chain interactions. Footings cannot be knocked loose in V1.

## Acceptance checks
- Verify 209 mapped body nodes (including 12 fixed footings), with only 3 loose rails at initial load.
- Remove `wall_0_F_0` using `release_piece`; only that sheet should be newly dynamic.
- Remove `post_1_F` in a fresh instance; expected graph closure: 47 total released pieces including the 3 initially loose rails.
- Remove `post_2_R` in a fresh instance; expected 54 including the 3 loose rails.
- Apply a small impulse to a major post: it should stay in place below threshold. Apply multiple meaningful impacts or pull sufficiently hard: it should release. Check threshold tuning against actual machine solver.
- Retrieve a released post using `get_salvage_body`, attach to existing chain/grab system, and lift/transport it without spawning a duplicate. Confirm settled debris can sleep.

## Validation status
GLB parsed with trimesh; 209 independent geometries confirmed. All manifest IDs are unique; all referenced supports exist; collision dimensions are positive; minimum support counts are valid. Python graph cascade checked against acceptance cases. The GLB and both renders were generated and inspected. Godot is not installed in the authoring environment and the latest game files were not available here, so GDScript import, collision performance, controller hooks and actual in-game break thresholds are NOT runtime-tested. This is an integration-ready asset package, not a tested game build. No changes to the game's Lego block system or current scene files have been made.
