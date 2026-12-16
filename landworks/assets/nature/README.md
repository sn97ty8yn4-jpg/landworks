# Supplied countryside models

Drop `.glb` or `.gltf` files here, named for the slot they fill. They are
read at start-up; no editor import is needed. Each is sized from its own
bounds, so whatever units it was made in are fine.

| File | Replaces | Sized to |
|---|---|---|
| `angus.glb` (`angus_1.glb`, `angus_2.glb` ... for variety) | all cattle, unless a breed has its own | 2.3 m nose to tail |
| `hereford.glb`, `murray.glb` | that herd only | 2.3 m |
| `kangaroo.glb` | eastern greys | 1.4 m tall |
| `gum.glb` / `gum_1.glb` ... | eucalypts | the height of the tree it replaces |
| `jacaranda.glb`, `shrub.glb`, `reeds.glb` | those plantings | the same |
| `fence_post.glb` | timber posts | each post's height |
| `fence_picket.glb` | steel star pickets on the wire fences | each picket's height |
| `fence_rail.glb` | one bay of post-and-rail, modelled along +Z | stretched to each gap |
| `gate.glb` | the galvanised gates, hinge line at the origin, swinging along +X | as modelled |
| `angus_animated.glb` | the Running Angus pack's rigged heifer (Idle, Walk, Run, Graze, Alert); used alone when present, clips paced to ground speed by `walk_mps` / `run_mps` | 2.35 m |
| `cow.glb` | the MIT livestock pack's rigged cow (no clips); draws every herd when present, ahead of the Angus; its 3ds Max biped bones are posed by `livestock_rig.gd` (walk into trot, graze, drink, watch, tail and ears) | its own size, metres |
| `hen_brown.glb`, `hen_white.glb`, `rooster.glb` | the farm's two chicken flocks (`poultry.gd`), round the homestead and the hay barn; posed by `livestock_rig.gd` | their own size |
| `angus_standing.glb` + `angus_grazing.glb` | fixed poses with no rig: an animal shows the grazing one head-down, the other otherwise, and walks with a whole-body bob | 2.35 m |
| `gum_mature.glb`, `gum_young.glb` + `lod_<same>.glb` | every gum; the `lod_` mesh is drawn past 55 m, in 40 m patches | the tallest as tall as the drawn tree |
| `fence_wire_span.glb` | one bay of barbed wire with its post, origin at the post, wire along +X | stretched to each 3 m bay |
| `fence_strainer.glb` | the strainer at each end of a wire run, brace along -X | as modelled |
| `fence_end_post.glb` | the timber posts of the post-and-rail and the gate posts | each post's height |
| `shed.glb`, `rain_tank.glb`, `firewood.glb`, `trough.glb`, `grass_tuft.glb` | every iron shed (the shed precinct pack's layout); solid walls, bay posts, tank, wood and trough | as modelled |
| `river_reeds.glb`, `river_rush.glb`, `river_pebbles.glb`, `river_cobbles.glb`, `driftwood.glb`, `roots_gum.glb`, `leaf_litter.glb` | the reeds along the river and creek, with stones, rushes and driftwood about them; root fans and litter under the bank gums. Visual only | as modelled |

Animals face +Z (the glTF convention). A model facing elsewhere, other sizes,
and clip names go in `models.json`:

```json
{
  "angus": {"yaw_deg": 180, "length_m": 2.4,
            "animations": {"walk": "Armature|Walk", "graze": "Armature|Eat", "idle": "Armature|Idle"}},
  "gum": {"near_m": 200}
}
```

Without an animation map, clips are matched by name (walk/run/trot,
graze/eat, idle/stand). Collision is unchanged: fences, gates and trees in
the yard keep the solid boxes they have now.

The models here now come from the Durham Park Farm Assets V2, Shed Precinct
and Riverbank packs (Blender-made, metres, Y-up). A file whose name starts
with a slot is taken as a variant of it, so keep other files off those
prefixes (the gum roots are `roots_gum.glb`, not `gum_roots.glb`).

A slot may carry a colour grade, `"grade": {"leaf": "#6f8a52"}`: every
material whose name contains the key has its colour multiplied by that
colour, to bring a supplied model to the painted backdrop's palette.

`cow.glb`, `hen_*.glb` and `rooster.glb` are from Microsoft's MIT-licensed
3D livestock models (`Durham_Park_MIT_Livestock.zip`); keep
`LICENSE-MIT-livestock.txt` alongside them.
