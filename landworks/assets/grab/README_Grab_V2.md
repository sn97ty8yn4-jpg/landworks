# Durham Park Sandbox — rotating grab V2: local surface artwork

V2 replaces the generic repeating materials with original, procedurally painted, component-specific raster artwork baked into a shared 2048×2048 base colour atlas and a matched metallic/roughness atlas. These textures are embedded in both GLBs. 397 distinct UV charts, including cylindrical wraps and separate broad faces, keep markings attached to the correct local surfaces throughout articulation. The material maps use glTF green=roughness, blue=metallic. External PNGs are included for further artwork editing, not required by runtime. No external artwork or OEM branding.

Visual treatments: charcoal paint with faded brush fields, intermittent edge chips, contact-area scratches on tines, polished bare steel wear tips, subtle oxidation, grease around pins, local painted weld beads, yellow cylinders, clean chrome rods, identification and pinch warning plates. Explicit radial normals on cylindrical sides improve game shading. Previews sample the actual mapped artwork using a software renderer, not a Godot PBR screenshot.

Geometry/physics: 4,652 triangles, 93 meshes, unchanged hierarchy, mount, joints, animation sample data, collision metadata and controller. The five wear-tip overlays have a tiny outline expansion (<3 mm maximum vertex displacement) to remove pre-existing coplanar depth fighting. No new collision geometry. Original V1 force/mass assumptions are unchanged and provisional. Hydraulic hoses still use the simplified original static route.

## Drop-in use
If V1 was already integrated, replace only `DP_rotating_demolition_grab.glb` in `res://assets/DP_Grab_V1/` (retain same filename). Optional open-pose GLB is an inspection variant only. V2 scene and script intentionally retain original V1 resource paths for compatibility. For fresh installation, copy main GLB, JSON, script and scene into that directory and follow `V1_integration.md`. If using another path, edit both the scene and controller metadata path. Reimport in Godot. Do not import both open and closed variants as separate runtime attachments.

## Files
- Main animated GLB, open-pose GLB, PNG atlases and textured previews.
- Original controller and scene, updated visual metadata, structural verification JSON.
- `surface_art.py`: reproduce artwork from original V1 GLBs (`python surface_art.py /path/to/V1`). Dependencies numpy, Pillow, OpenCV. `render_preview.py`: textured raster preview (also trimesh).
- `build_grab.py`: original V1 geometry generation source for reference; run only in a separate V1 directory, as it overwrites the untextured/base models in its own directory.
- `V1_integration.md`: original engineering and integration instructions; V1 filenames and geometry specifications remain applicable; original material count/texture sizes and preview notes are superseded by V2.

Verification: both GLBs loaded successfully, geometry index buffers and node transforms compared against V1, animation input/output arrays matched exactly, texture coordinates and normals validated, buffer ranges checked. Game source and Godot executable not available; no Godot import, physics, grip or in-game visual testing performed. No game files modified.
