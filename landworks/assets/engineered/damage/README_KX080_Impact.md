# Durham Park Sandbox — Kubota KX080-3 impact damage pack

Source: `kx080_3_machine.glb` (V17M mechanical audit checkpoint). All four models are self-contained glTF 2.0 binary files, using the original +X forward, +Y up, +Z operator-right coordinates, metres, and neutral assembly pose. Original node indices and names are retained (including empty placeholders), but mesh/material/accessor indices are compacted and are not stable.

## Files
- `kx080_3_machine_fixed.glb`: repaired baseline. All 78 track shoes are now children of `Undercarriage` instead of separate scene roots; `Excavator_Root` is the sole scene root. Rest/world geometry is unchanged. Removed unreachable mesh data and unused extension declarations, deduplicated embedded texture payloads and identical buffer views. The already-unattached captive-fastener node is retained as an inactive named placeholder, not reinstated.
- `kx080_3_damage_01.glb`: visible impact. Localised dents, scraped paint, fractured glass and slightly bent dozer, bucket and track shoes.
- `kx080_3_damage_02.glb`: heavy collision. More pronounced deformation on the cab, engine panels, valve cover, boom, dipper and blade; missing glass sections, removed mirror/wiper meshes, displaced track shoes.
- `kx080_3_damage_03.glb`: extreme impact. Collapsed cab/roof and mostly missing glass, partly forced-open cab door, gouged and crushed rear/side housing, torn valve cover, strongly bent blade/bucket/boom/dipper and displaced tracks. Missing accessory meshes remain named nodes.

## Integration
Use node names, not mesh indices. All variants have the same 216 named nodes. The hierarchy change to track shoes means code that searches direct scene children should instead search recursively or under `Excavator_Root/Undercarriage`. Use the neutral node transforms as a rest pose. In damage variants, track shoe offsets and the D3 door rotation are authored in the GLB; if the host resets these transforms, it must compose damage offsets with its animation or suspend those animations. The source contained no embedded validated rig or animation; this package does not add one. Damage is static, not a dynamic mesh fracture simulation.

Suggested game semantics (not implemented): D1 drive/dig largely functional; D2 reduced travel speed, slew and hydraulic output; D3 no normal travel or digging, recovery/reset required. Preserve the game collision and linkage rig on baseline; create/test variant-specific collision shapes and check clearances before using damage variants for physical interaction. The deformation is artistic, not a mechanically certified crash analysis. Some severe geometry deliberately extends outside the baseline track envelope and below the reference ground plane.

## Validation
`validation.json` reports active triangle counts, vertices, primitive counts, embedded image counts, bounds and file sizes. All models were parsed, active position/index arrays checked for finite coordinates and valid triangle indices, and rendered in two orthographic views using a software preview renderer. No Godot import or runtime articulation test was performed. Texture preview approximates lighting and transparency; final PBR appearance depends on the game renderer. The source already uses many primitives and textures, so draw-call/memory performance needs checking; do not keep all four scenes live unnecessarily.
