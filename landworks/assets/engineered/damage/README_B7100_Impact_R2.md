# B7100 V2L — impact damage R2 / severe running-gear damage

Replaces the cosmetic R1 damage set with a significantly more severe left-front impact sequence. Negative Z is forward, +Y up. Based on the actual V2L tractor GLB, not a new reconstruction. The entire intact tractor topology, UVs, rear assemblies, mower interface and operator controls are retained. No ROPS.

| State | Peak local deformation | Left front wheel toe / camber | Proposed drive power / speed ceiling | Extra rolling resistance |
|---|---:|---:|---:|---:|
| 1 Major | 203 mm | 5° / 4° | 82% / 78% | 65 N |
| 2 Steering compromised | 371 mm | 15° / 11° | 48% / 42% | 180 N |
| 3 Near immobilised | 560 mm | 29° / 19° | 18% / 16% | 380 N |

State 3 includes a folded bonnet, deep asymmetrical crush, twisted bumper, displaced left portal housing, bent steering tie rod, left wheel shifted approximately 240 mm rearwards and 83 mm upwards, tyre radius reduced nominally 21%, rim distortion, and damaged headlight artwork. The left front wheel may unload or lift off the ground. This is deliberate. Geometry is compressed and internal components may intersect; no structural failure solver is implied.

## Files / integration

- `b7100_r2_damage_N_tractor.glb`: complete static damage variant for inspection. Each is 54,998 triangles, the same as intact V2L.
- `b7100_r2_impact_N.glb`: front-only replacement assembly including damaged wheel and portal carrier rest transforms. 24,672 triangles; replace corresponding original meshes, do not overlay. It includes the chassis and engine branches because their forward portions also deform.
- `b7100_r2_body_patch_N.glb`: body-only patch for the split V2L vehicle. No wheel geometry. `damage_mesh_swap.gd` provides a name-based mesh and portal-rest-pose swap example. It assumes the imported V2L nodes preserve source names and do not have conflicting material overrides.
- `b7100_r2_wheel_L_N.glb` and `...wheel_R_N.glb`: individual wheel variants about neutral local axle origins for replacing the wheel art under each spinner. The split V2L shared front wheel is named `wheel_front_R`; for left replacement use the corresponding new PackedScene rather than relying on a name match. Keep original wheel mounting nodes, steering and spin channels. Do not add a second wheel mesh.
- `tractor_damage_profile.gd`: proposed Godot 4 damage modifiers and carrier offset/basis helper. Use `carrier_delta()` on the steering carrier BEFORE spin; compose with intact rest and live steering transforms, not as a replacement for spin. Contact model must be updated consistently with altered wheel orientation, radius, hub position and any suspension/axle articulation. `front_radius_scale` is nominal, not an exact effective contact radius of a distorted tyre.
- `validation.json`: measured geometry changes, carrier offsets/bases, and gameplay tuning for all states.
- `build_severe.py`, `glb_utils.py`, `render_preview.py`, `make_handover.py`: editable source and preview generation. Rebuild from intact V2L GLB using Python + numpy + Pillow. Preview requires trimesh and numba.

### Suggested gameplay binding

Use one damage state on the vehicle, 0 healthy, 1–3 damaged. Bind power multiplier to available HST power, speed ceiling to the existing drive governor (never clamp rigid-body velocity), traction multiplier to front tyres, and steering response/bias to requested steering. Add rolling drag in the longitudinal direction once per physics tick. Disable PTO at states 2/3. All are tunable gameplay values, not measured impact-test data. In state 3, if healthy speed is 12 km/h, the proposed drive ceiling is 1.92 km/h. Actual speed depends on terrain, load and physics.

For a live split rig, ensure physical wheel contact and visual carrier transforms agree, with no duplicated steering bias. Do not use the whole damaged scene as a collider. Revert to intact meshes, carrier transforms and healthy modifiers on repair. State selection from actual collision severity is deliberately left to the existing game damage system. No real collision thresholds are asserted. The optional mower is still a separate asset; a severely set-back wheel may foul the mower deck, so check this in the game before enabling any damaged-state mowing. 

## Validation and limitations

All full exports keep the exact original triangle count, node order, and all original transforms except the four intentionally bent front portal/wheel carriers. Geometry indices are unchanged, positions/normals finite, and indices in range. No additional render geometry when replacing parts. Preview render is a CPU approximation; it does not show all PBR or damage tint effects. Godot import, runtime integration, collision/contact changes and drivability have not been tested. Visual mesh damage is not a calibrated engineering crash simulation. Game controller scripts are integration examples, not installed modifications to the Landworks repository.
