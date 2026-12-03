# Interlocking site blocks

A series of stud-and-socket concrete blocks the machines can lift, carry and
stack into walls. They are forgiving to place, they interlock, they resist
being pushed over — and past a point they go over anyway and come apart.

They are modelled on the big interlocking concrete blocks used for retaining
walls and bunker bays on real sites, which is the one piece of site kit that
genuinely works the way a toy brick does, and the only version of it an
eight-tonne excavator has any business lifting.

Three files:

| File | What it is |
| --- | --- |
| `landworks/scripts/block_kit.gd` | The catalogue, the geometry and the material |
| `landworks/scripts/block_yard.gd` | Placement, the lattice, the interlocks and how they fail |
| `landworks/scripts/block_kit_smoke.gd` | The gates, on a bare floor and then in the sandbox |

## The catalogue

Everything is laid out on one lattice: a **400 mm stud pitch** and a **400 mm
course**. A size that is not a whole number of studs could never land on the
lattice, so it would look placed and then refuse to interlock — the gates
check this for every entry.

| Block | Studs | Size (m) | Mass |
| --- | --- | --- | --- |
| `Block_Full` | 4 × 2, two courses | 1.60 × 0.80 × 0.80 | 973 kg |
| `Block_Half` | 2 × 2, two courses | 0.80 × 0.80 × 0.80 | 486 kg |
| `Block_Low`  | 4 × 2, one course  | 1.60 × 0.40 × 0.80 | 486 kg |
| `Block_Cube` | 2 × 2, one course  | 0.80 × 0.40 × 0.80 | 243 kg |

Density is **950 kg/m³**, a hollow-core block rather than solid concrete.
Solid would put the largest block near 2.5 tonnes, well past what this machine
lifts at any useful reach, and a block the machine cannot pick up is not a
block anything can be built with.

The figure puts the largest block just under **1,000 kg**, which is the
heaviest load the field battery gates this machine to lift (`lift_1000`, which
passes). It is **not** a measured lift limit.
`landworks/scripts/block_lift_calibration.gd` was written to find one and
could not: the strap is a rigid pin, so a hooked load pendulums on it rather
than hanging, and the reported rise comes out non-monotonic in mass
(1,600 kg rose further than 800 kg). Hooking a block resting on the ground is
worse still — `coupler.gd` records that a pin to a grounded body locks the
boom through the ground, and nothing moved at any mass. The probe stays in the
repo with those findings. Until the strap grows some slack, the gated case is
the only calibrated fact available, and the catalogue is grounded on it.

## Playing with them

* **J** puts out another block, walking the catalogue so you get a varied set.
* **U** clears the bay back to its starting wall and stock.
* **G** works the lifting strap exactly as it does on the log and the crate —
  blocks are ordinary loose loads, in the same list.

The bay starts with a two-course running-bond wall and one of each block loose
beside it.

## How placement works

A block that comes to rest roughly in the right place is **snapped onto the
lattice** of the block under it and then joined to it.

An eight-tonne excavator on a strap is not a precise instrument: the load
swings, the boom has backlash, and a block released over a wall lands tens of
millimetres out and a few degrees off square every time. Stacked loose, that
error compounds course by course until the wall is a heap. So the forgiveness
is deliberately generous:

| Tolerance | Value |
| --- | --- |
| Lateral miss | 190 mm (the pitch is 400 mm, so the worst possible miss is 200 mm) |
| Yaw | 22° off a right angle |
| Vertical gap to the block below | 260 mm |
| Must have settled to | 0.55 m/s and 1.10 rad/s |
| Own lean allowed | 14° |
| Lean allowed on what it lands on | 7° |
| Bearing needed | one whole stud, both directions |

Measured: a block released **178 mm out and 12° off square** lands **0.24 mm**
off the lattice and **0.004°** off square.

The search is every free block against every other, so it runs for a given
block **every sixth tick**, staggered by the block's instance id. At 120 Hz
with a full bay, running it on every tick is a four-figure count of lattice
tests a second for a question whose answer cannot change quickly — a block has
to have been at rest to be placed at all. Worst case is a twentieth of a
second before a block clicks into place. Breaking is **not** throttled: a
joint has to let go on the tick it is overloaded.

A block with nothing under it is squared to the **world** lattice in plan and
yaw only — its height is left exactly where it settled, because the yard gets
dug, graded and driven over and there is no known ground level to force.

## How the interlock works

It is **not** stud geometry in the collision shape. Studs are 115 mm features
on bodies up to 819 kg stepping at 120 Hz, and a wall of them hands the solver
a few hundred tiny contacts, which is how a stack starts buzzing and walking
across the yard. Collision is one box of the nominal size.

The interlock is a real `Generic6DOFJoint3D` made on placement, with all six
degrees held to a stud's clearance in its socket (**±10 mm**, **±2.5°**). A
block laid in a running bond bridges two below it and takes **two** joints, and
that cross-linking is most of why a wall behaves as one body rather than as a
row of independent columns.

The first course is **never** joined to anything. It sits on the ground held by
friction alone, so a wall can always be pushed off its own base.

## How it fails

Godot exposes no constraint force to read, so each rule measures something
real instead of guessing:

A joint is rated at **3,800 N of shear**, and it fails when the load actually
measured on it passes that.

`block_body.gd` sums Jolt's own contact impulses over the physics step, which
is what a force is, and keeps the horizontal part — a stud in a socket resists
sideways load and little else. The readings are smoothed over about 50 ms,
because a single step's impulse is extremely noisy and a joint that let go on
one noisy step would fail at random. The load is divided between the joints on
a block, so a block bridging two below it puts about half through each.

| Rule | Trigger | What it is |
| --- | --- | --- |
| **Shear** | 3,800 N measured per joint | The load the stud is actually carrying |
| Lean | 13° off world up | Backstop only — a wall going over slowly never develops much shear, and without this would land as one casting |
| Lifted | The strap takes hold of it | Cutting a block out of a wall, counted separately from a failure |

The rating was calibrated by **measuring what a joint carries** in the two
topple gates, not by picking a number:

| Case | Measured per joint | Must |
| --- | --- | --- |
| 2,000 N push | 2,750 N | hold |
| 3,100 N push | 5,057 N | break |

The first attempt set it at 11,000 N, which nothing ever reached — so the
force rule never fired and the lean backstop quietly did all the work while
every gate still passed. A gate now asserts that at least one joint in the
topple breaks on measured force, so that cannot happen again unnoticed.

Joints are not tested for 32 ticks after they are made: the snap teleports the
block and zeroes its velocity, and the solver takes a few steps to settle.

### Measured, against a loose control

The topple gates run an identical four-high column with no joints alongside
the interlocked one and hit both the same. A number saying the interlocked
column survived is worth nothing on its own, because a column that was never
going to fall survives too.

Four `Block_Cube`, 973 kg, 0.80 m wide, 1.60 m tall:

* tipping it about its base edge needs 973 × 9.81 × 0.40 / 1.60 = **2,387 N**
  at the top;
* sliding the top block off a **loose** stack needs 0.74 × 243 × 9.81 =
  **1,764 N**.

| Push at the top | Interlocked | Loose control |
| --- | --- | --- |
| 2,000 N (between the two figures) | moved **11 mm**, all 3 joints intact | scattered **1.80 m**, lost its top block |
| 3,100 N (past the tipping moment) | went over, **4 joints broken** at 5,057 N, top down from 1.40 m to 1.00 m, blocks **4.08 m** apart | — |

A collapse does not have to take the whole column. At 2,600 N the top courses
shear away, which relieves the moment on the ones below, and the stub settles
back upright — which is how a real block wall sheds its top courses first.
Blocks that then land square on something level re-interlock, by the same rule
that placed them originally.

## A full bay

The cap is **120 blocks**, and three things had to change for that to be more
than a number:

* **Placement is indexed.** The search is every free block against every
  other, which at 28 was nothing and at 120 is fourteen thousand lattice tests
  a sweep. Blocks are bucketed on a 2 m grid and a candidate only looks at the
  nine buckets around it. The index is rebuilt whole each tick — 120 inserts
  is far less work than the search it replaces, and an index that is rebuilt
  cannot go stale.
* **Settled blocks sleep.** A finished wall is most of what is in the bay and
  it is not doing anything. The yard wakes a block when it snaps or cuts an
  interlock, since a sleeping body does not necessarily notice its transform
  being written.
* **Measured:** 120 blocks, a twelve-course staggered wall, **114
  interlocks**, **all 120 asleep** once settled, none broken, none adrift.

## In the sandbox

`sandbox_world.gd` builds the yard in `_build_block_bay` and steps it in
`_physics_process` **after** the solver, so what the yard reads is where the
blocks actually ended up that tick. Blocks go into `props`, which is the list
the lifting strap searches and the list the surface friction and reset passes
walk — so a block is a loose load like the log and the crate, and there is no
special case anywhere else.

The global reset cuts **every** interlock before placing anything back. The
restore only knows about bodies that existed at startup, so a wall built since
then is part restored and part left standing, and a block teleported home while
still constrained to one that is not drags it along. The yard re-forms the
joints within a few ticks of the blocks settling.

## Looks

Same two constraints as everything else in this project: the GL Compatibility
renderer has no SSAO, no reflection probes and no screen-space reflection, so
surface variation has to be **albedo**; and these are procedural meshes with no
UVs, so the map is **triplanar**.

The shell is a **chamfered box** built as an `ArrayMesh` — 6 inset faces, 12
edge bevels and 8 corner triangles. Every precast block has a draft on it, and
without one the long face of a 1.6 m block is a single flat sheet with nothing
to catch the light. Winding is settled by the geometry rather than by hand: the
shape is convex and centred on its own origin, so a polygon whose cross product
points away from the centre is facing the wrong way.

> Godot takes a triangle as front-facing when its vertices read **clockwise**
> from the front, and the right-hand-rule normal of a clockwise triangle points
> *away* from the viewer. A front face therefore wants its cross product
> pointing **inward** while its shading normal points outward. Doing this the
> intuitive way round built every block inside out.

Sockets are drawn as darker discs inside the bottom face, not bored holes: with
no ambient occlusion, a darker albedo *is* the shadow in a recess, and nothing
can see into a socket on a block that is stacked or sitting on the ground.

Meshes and materials are shared per kind and colour. Without that, every block
built its own shell, its own stud and socket cylinders and its own 128×128
noise texture.

## Gates

```
godot --headless --path . --script res://landworks/scripts/block_kit_smoke.gd
```

Prints `BLOCK_KIT PASS`. Covers the catalogue against the lattice, forgiving
placement, refusal of an overhang and of a block arriving at 4 m/s, the
interlock under load, the running bond taking two joints, lifting cutting a
block free, the loose-control topple comparison, and break-apart. It then boots
the **sandbox** and checks the wiring: the starting wall interlocking on its
own, every block being in the loose-load list, the spawn key, and a global
reset with the wall interlocked.

`block_bay_snapshot.gd` renders the bay close up and at playing distance. The
machine previews are framed on the machines and never show the bay at all, so
without it a block could be the wrong size, floating, inside out or untextured
and every existing visual gate would still pass — which is exactly how the
inside-out chamfer was caught. CI greps the frame for the settled interlock
count, so the render cannot pass on a row of blocks lying there unjoined.

## Open

* **Blocks cannot be joined side by side.** Only vertically adjacent blocks
  interlock, which is right for real blocks, but it means a single course laid
  on the ground is just a row of loose boxes until something is laid across it.
* **The strap cannot measure a lift limit** (see the catalogue section). A
  sling with slack, rather than a rigid pin, would make the question
  answerable and the density measurable rather than inferred.
* **The clearance test uses world AABBs**, which are inflated for a block
  sitting at a yaw that is not a multiple of 90°. It can refuse a legitimate
  placement beside a block left at an angle.
* **No bond between a block and the terrain**, so a wall built on a slope is
  held only by friction at the bottom course.
