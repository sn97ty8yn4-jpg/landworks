# Volvo XC90 SPA Inscription — Crash Damage R3

Visual-only extension of R2, using the existing FAR mesh, Denim Blue body and Amber leather interior. No runtime glass simulation, particles, or extra physics bodies. Broken glass uses real open apertures with jagged retained edge fragments; the laminated windscreen remains in place with increasingly extensive branching fractures. Airbags are static deployed cloth meshes with partially deflated profiles. D3 includes bilateral curtains and loss of all six side panes, tailgate and panoramic roof glass; it represents a particularly severe/compound impact, not a measured Volvo crash outcome. D1/D2 represent progressively more serious frontal offset impacts. Airbag deployments and glazing loss are artistic/gameplay assumptions rather than an OEM prediction.

## Integration
Use one visual state at a time. D0 is XC90_V3C_FAR.glb. D1-D3 are XC90_CRASH_D{1,2,3}_R3.glb. Existing wheel/brake transforms, steering pivot and R2 drive parameters are preserved. Game axes +X right, +Y up, -Z forward, metres. The `GlassDamage__` and `Airbag__` nodes are separately addressable; the JSON provides per-state flags. Do not add collisions to glass or airbags. No dynamic deployment animation is supplied. Godot runtime integration is not tested.

## Rebuild
`build_r3.py` requires NumPy, trimesh and Shapely, and the three original R2 GLBs in sibling directory `xc90_crash/` (from the previous R2 handover). `preview_r3.py` additionally requires Pillow and numba; `render_preview.py` is included. Reimport checks verify finite vertices, valid face indices and unchanged R2 wheel/brake/steering transforms. `validation.json` reports actual triangle and byte counts. No engineering crash simulation or regulatory validation was performed.
