# The dig site

A 54 m square of ground that can be excavated 10 m down, with layers under it.

| | Was | Is |
| --- | --- | --- |
| Grid | 81 × 81 | **181 × 181** |
| Cell | 0.225 m | **0.30 m** |
| Area | 18 m square | **54 m square** — nine times the ground |
| Bedrock | −3.0 m | **−10.0 m** |
| Ground volume | 1,010 m³ | **30,392 m³** |
| Centre | (0, −12) | **(0, −20)**, so it runs x −27..27, z −47..7 |

The cell is coarser on purpose. 54 m at the old cell is 58,000 cells against
this 32,761, and the saving went into what the soil looks like in the bucket
and coming out of it rather than into a finer grid you only notice with your
face against a trench wall.

## None of it was affordable at first

The handover carried *"55 fps with a p95 of 31.9 ms, cause not identified"*
for weeks. The honest reason it stayed unidentified is that nothing had ever
measured it. `frame_probe.gd` and `frame_profile.gd` do, in the real renderer
with the machine actually digging — an idle yard dirties no terrain and
rebuilds no mesh, so an idle frame tells you nothing.

Measured on the old 18 m pad, two passes accounted for nearly all of it:

| Section | mean | p95 | max | ticks active |
| --- | --- | --- | --- | --- |
| slump sweep | 1.71 ms | **23.2** | **36.6** | 160 of 2400 |
| terrain rebuild | 0.23 ms | 0.00 | **50.6** | 14 of 2400 |

Both were whole-grid sweeps: the slump walked all 6,561 cells every 0.12 s to
find the handful that might be unstable, and the terrain rebuilt every vertex,
normal, colour and index because one bucketful at one corner had changed. A
spike in a single tick is exactly the shape a p95 at twice the mean describes.
At 181 × 181 they would have cost roughly **125 ms and 250 ms**.

Then two more appeared once the grid was five times bigger, both worse:

| Section | max | what |
| --- | --- | --- |
| `mass_error_kg()` | **143.7 ms** | walked every column's constituent dictionary, twice a second |
| `ground_volume_m3()` | every tick | 32,761 additions, four million a second |

### What changed

* **The slump walks a marked set, not the grid.** Only a cell whose own height
  or a neighbour's has changed can have become unstable, so every height
  change marks a neighbourhood. A slow background sweep visits the rest a
  slice at a time as insurance: a mutation added later that forgets to mark
  settles late rather than leaving a cliff standing for the session.
* **The surface is a grid of chunk meshes** and only dirty chunks rebuild,
  budgeted so a wide cave-in cannot stall a tick. Chunk edges are rebuilt on
  both sides, because a vertex on a seam takes its normal from across it.
* **The collision heightmap is kept and patched** at the one cell that moved,
  instead of being re-divided across the grid.
* **Ground volume is a running total**, kept current by `_set_height` — which
  is now the single place a cell's height is written, so the collision map,
  the slump's marked set and the surface chunks cannot fall out of step with
  it. A gate sums the grid from scratch and compares: **4 × 10⁻⁷ m³** drift.
* **`mass_error_kg()` is out of the frame.** It was a compatibility diagnostic
  that overwrote the volume balance with the same answer by a slower route,
  and the tests that want it call it directly.

### Where it landed

| | 18 m pad, before | 54 m pad, after |
| --- | --- | --- |
| frame mean | 65.8 ms | **46.8 ms** |
| physics mean | 38.6 ms | **20.8 ms** |
| slump sweep p95 / max | 23.2 / 36.6 ms | **1.4 / 25 ms** |
| earthworks p95 | 23.9 ms | **4.4 ms** |
| cut and discharge max | 16.1 ms | **2.6 ms** |

So nine times the ground and over three times the depth costs **less** than
the small pad did before.

What remains is a ~25 ms tail when a chunk mesh or the collision heightfield
is uploaded. Halving both work budgets did not move it — the means barely
changed — which places it in the engine call (`add_surface_from_arrays`, and
Jolt rebuilding the height field shape) rather than in the loops. That is
where it stands; it is not tuned further on single-run maxima.

## Layers

Depths below grade, not zones across the pad:

| Layer | Down to | Cut hardness | Reads as |
| --- | --- | --- | --- |
| topsoil | −0.35 m | 0.55× | dark brown |
| clay | −3.20 m | 1.0× | red-brown |
| gravel | −6.40 m | 1.0× | pale buff |
| rock | −10.0 m | **16×** | grey |

Rock is the floor of the dig in practice: sixteen times the resistance is past
what an eight-tonne machine develops at the tooth, so the bucket rides on it,
which is what bedrock does on a real site.

A heap standing **above** original grade keeps whatever it is made of — a
stockpile is not a stratum — and so does ground with disturbed cover on it.
Only ground at or below grade reports the layer it has been cut down to.

> **Mass is still accounted as the nearer of the two measured profiles** the
> mixture model carries (`moist_silty_clay`, `loose_gravel`). Inventing
> figures for two more would put unverified numbers inside the one part of the
> soil model that is conservation-critical. So the layers govern **cutting,
> standing, colour and what the bucket shows**; they do not govern mass. A
> column that has been dug out and refilled is spoil, not strata, and reports
> as such.

## The site itself

Not a flat square — nine times the ground of a flat pad is just more flat:

* the **two original banks**, at their exact positions and heights from the
  18 m pad;
* two **stockpiles** down the yard end to load from;
* a **bench** along the far side to cut into, brought back down before the
  boundary so the pad never meets the yard in a cliff;
* a **basin** already open below grade, so the layers underneath are showing
  from the first frame and there is somewhere to tip;
* a flat **apron** right round the boundary.

The two banks are not decoration. `earthworks_smoke` and
`material_mechanics_smoke` cut into them at fixed coordinates and check
measured volumes, forces, half-slices and a two-constituent scoop. Moving them
would mean re-grounding those gates to suit a terrain change, which is the one
thing this project does not do.

## What had to move

The yard floor has a 54 m hole in it now, and:

* **the block bay** moved to (7, 13) — the old spot is inside the hole, and a
  wall built on ground that can be dug from under it is a different feature
  from the one that was asked for;
* **the painted grass** had an 18 m cutout and was covering most of the new
  pad — it reads as grass growing over open trench;
* **grass, flowers and pebbles** are scattered clear of the footprint, since
  anything left on it hangs in mid air once the ground under it is dug;
* **lane markers** inside the footprint are skipped;
* **props are seated on whatever is under them** — the timber log was landing
  a metre inside a bank;
* `below_grade_smoke`'s seam rays moved to the new boundary, which is what the
  flat apron is for: a ray either side of each edge, with no step between them
  for a track to catch on.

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
