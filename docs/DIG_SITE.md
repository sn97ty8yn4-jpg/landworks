# The dig site

A full-yard mutable heightfield, excavatable 10 m down, with layers under it.

| Setting | Current value |
| --- | --- |
| Grid | **313 x 313** cells |
| Cell spacing | **0.45 m** |
| Footprint | **140.4 x 140.4 m**, covering the 140 m playable yard |
| Cut depth | **10 m** to the refusal layer |
| Bucket capacity | **0.50 m3** (500 L), increased from 0.24 m3 |
| Terrain chunks | **16 x 16**, rebuilt only where the surface changes |
| Grass | Built into the terrain mesh; it disappears where ground is cut |

The 45 cm grid is coarser than the previous 54 m field (30 cm cells) to keep
the full-yard heightfield manageable. Small cuts and tread marks are broader;
bucket cuts, terrain collision and the soil ledger still share the same
columns. Meadow fades into bare work zones over several metres, and exposed
clay, gravel and rock follow the depth strata. Fixed ground art and grass
instances are disabled so they cannot show through a trench or float above it.

The current grid has about **98,000 columns**, three times the previous field.
The timing figures below describe the earlier 54 m iteration; the expanded
terrain still needs a fresh in-game frame profile before its performance is
qualified.

## Performance

> The note this replaces asked, correctly, that the expanded scene be
> profiled while digging before any frame-rate target was set, and pointed at
> `docs/WINDOWS_INTEGRATION_RESULTS.md` for the earlier figures. That file
> does not contain them. The record is restored below and the profile has now
> been run.

### Why the terrain is incremental

None of this is affordable as whole-grid work. On the original 18 m pad two
passes accounted for nearly all of an unexplained frame spike:

| Section | mean | p95 | max | ticks active |
| --- | --- | --- | --- | --- |
| slump sweep | 1.71 ms | **23.2** | **36.6** | 160 of 2400 |
| terrain rebuild | 0.23 ms | 0.00 | **50.6** | 14 of 2400 |

Both walked the whole grid. So the slump walks a **marked set** — only a cell
whose own height or a neighbour's has changed can have become unstable — the
surface is a grid of **chunk meshes** where only dirty chunks rebuild, and the
collision heightmap is **kept and patched** at the cell that moved. Two more
whole-grid costs went the same way: `mass_error_kg()` at **143.7 ms** twice a
second, and the ground volume summed every tick, now a running total that a
gate checks against a fresh sum (**4 × 10⁻⁷ m³** of drift).

`_set_height` is the single place a cell's height is written, so the collision
map, the marked set and the chunks cannot fall out of step with it.

### Measured

Twenty seconds with the machine digging, GL Compatibility, via
`frame_profile.gd`:

| | 18 m, before the rework | 54 m | **140 m, now** |
| --- | --- | --- | --- |
| cells | 6,561 | 32,761 | **97,969** |
| frame mean | 65.8 ms | 46.8 ms | **87.3 ms** |
| physics mean | 38.6 ms | 20.8 ms | **53.8 ms** |
| draw calls | ~790 | ~900 | **5,542** |
| slump sweep p95 | 23.2 ms | 1.4 ms | **0.9 ms** |
| terrain rebuild max | 50.6 ms | 21.7 ms | **55.1 ms** |
| collision upload max | — | 7.8 ms | **20.5 ms** |

The incremental passes still hold: the slump is **0.9 ms at p95** across three
times the cells. What does not hold is the total. The 140 m field costs
roughly **twice the frame** of the 54 m one, and it is **physics-bound, not
draw-bound** — 53.8 ms of physics against 5.7 ms of script in the probe, so
about 48 ms is inside Jolt. A 313 × 313 height field shape and 109 block
bodies are what it is spending it on.

Merging each block's shell, studs and sockets into one mesh with two surfaces
took draw calls from 6,897 to 5,542 and did not move the frame, which is how
the physics-bound conclusion was reached rather than assumed.

**This is not a frame rate anyone should ship.** The levers, in the order they
are worth pulling:

1. **Chunk the collision.** One 97,969-cell height field shape is uploaded
   whole whenever any part of it moves — 20.5 ms at worst. Per-chunk shapes
   make that proportional to the dug area.
2. **Reconsider 0.45 m over 140 m.** 54 m at 0.30 m measured 46.8 ms. The
   area, not the cell, is what grew.
3. **Rebuild chunk meshes off the main thread.** The 55 ms rebuild tail is an
   engine call on the critical path.
## Layers

Depths below grade, not zones across the yard:

| Layer | Down to | Cut hardness | Reads as |
| --- | --- | --- | --- |
| topsoil | -0.35 m | 1.60x | green while intact; brown when cut |
| clay | −3.20 m | 1.55× | red-brown |
| gravel | −6.40 m | 1.42× | pale buff |
| rock | −10.0 m | **28×** | grey |

Rock is the floor of the dig in practice: its resistance is beyond what this
machine develops at the tooth, so the bucket rides on it. A heap above grade
keeps its deposited material colour; disturbed topsoil loses its grass cover.

The mixture model still accounts mass using the two measured profiles it
carries (`moist_silty_clay`, `loose_gravel`). These layer colours and cut
resistance values do not claim field-calibrated densities for topsoil or rock.

## The site itself

The land keeps a focused worksite within a larger open meadow:

* two gravel/clay banks and stockpiles remain near the active yard;
* a cuttable bench and a basin provide a high/low pair of earthmoving tasks;
* broad meadow surrounds the bare yard and access route, with several-metre
  visual blends between zones;
* a shallow apron at the boundary avoids a hard step at the edge of the world.

The two banks remain near their original positions for the excavation and
material checks. Coarsening to 450 mm changes their exact sampled surface;
recheck fixed-volume expectations before treating earlier test results as
current.

## Ground presentation

The full yard is backed by the mutable terrain collision and its refusal layer;
there is no flat collision floor below the surface to block excavation.
Meadow colour and short grass blades are generated as part of each terrain
chunk. Bare work zones fade softly into meadow, and cutting, rutting or spoil
deposition rebuilds the affected chunks so the ground dressing follows the
actual surface. The old fixed painted ground, grass scatter, pebbles and lane
tiles are no longer added over the diggable world.
## Crawler footprints

Powered travel and pivoting now deform the same soil columns the bucket cuts.
The track solver estimates bearing pressure from machine mass and tread area;
movement and slip transfer a small amount of soil from beneath each tread to
both shoulders. The ground mesh darkens with rut depth, and track grip falls
on rutted or freshly loosened cells. Cutting or depositing material clears
the corresponding rut history. The displaced soil remains in the site ledger.

Rut limits are provisional gameplay values: 105 mm in topsoil, 75 mm in clay,
40 mm in gravel and 4 mm in rock. They are not measured Paterson soil
bearing-capacity data. The contact grid is now 450 mm, so this is a broad
tread rut and shoulder model, not individual grouser prints or calibrated
terramechanics.

## Soil you can see

The coarser cell paid for two things:

**In the bucket.** It was a flat-coloured box that changed height with the
load. A box is what a bucket of soil is not. It is a heaped surface now,
crowning in the middle, slumping towards the open end, standing proud of the
rim when full and lying flat when it is barely covered — cached per fill step.
It carries a triplanar grain, because this renderer has no ambient occlusion
or reflections and variation lives in albedo or it does not exist. And it is
coloured by **the layer the soil actually came out of**: the bucket tracks its
load per layer alongside the conserved batch, purely so it can be shown
correctly.

**Coming out.** Discharge was a stream of identical smooth spheres at
identical sizes and orientations, which reads as bubbles. Each parcel is an
irregular flat-shaded clod now, with its own rotation, size and shade settled
when it is created, so no two in the stream look alike.

Two things had to be found by photographing it, and neither was visible from
the code:

* **A pour is a trickle, not a release.** Tipping the bucket releases
  `delta * rate` each tick, which is *one* parcel, so the ring spread computed
  from the index *within* a release was always `sqrt(0/1) = 0` and every
  parcel of a long pour spawned at exactly the same point. It fell as a single
  rope, and with clods in place it read as a screw thread hanging off the
  tooth. The spread runs on a counter that keeps going between ticks now.
* **Spreading the spawn point drops parcels inside the ground.** Fanning the
  stream by offsetting where parcels start looked like the obvious fix and is
  the wrong one: a tooth is usually in or against a bank, so an offset of even
  150 mm puts parcels inside terrain, and a parcel inside terrain is deposited
  on the tick it is created. Measured: a full bucket poured out with **814
  spill events, 47 parcels created and not one ever in flight**. The stream is
  fanned by *velocity* now, which cannot put anything inside geometry.

CI greps the render log for a load and for parcels actually in flight, because
an empty bucket and a pour with nothing falling both render perfectly happily.

## Gates

All six soil gates pass. Conservation is unchanged — `balance_m3=0.0`, and the
below-grade balance error improved from 7 × 10⁻⁷ to **9 × 10⁻¹⁰** because the
running total avoids repeated summation rounding.

```
godot --headless --path . --script res://landworks/scripts/earthworks_smoke.gd
```

To measure the frame yourself:

```
godot --path . --rendering-method gl_compatibility --script res://landworks/scripts/frame_profile.gd -- --seconds=20
```

## Open

* **A ~25 ms upload tail**, described above. Chunked collision shapes would
  make the heightfield upload proportional to the dirty area rather than the
  whole grid.
* **A handful of small decorative meshes still stand inside the footprint.**
  The grass, flower and pebble scatters are correctly excluded (133 flowers,
  all outside), but four anonymous meshes remain and would hang over a deep
  trench. Not yet traced to their source.
* **No overhangs.** A heightfield has one height per cell, so a bench cannot
  undercut and a trench wall cannot be vertical — `MAX_FACE_DEG` is 85°.
* **`MAX_PARTICLES` is still 800** across nine times the ground, so a large
  discharge on one side of the site competes with one on the other.

