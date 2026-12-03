# Play Landworks — detailed machinery edition

## Windows playable package

1. Extract the **whole ZIP** to an ordinary folder.
2. Double-click **PLAY_WINDOWS.bat**. The first launch imports the game assets;
   later launches go straight to the game.
3. No Python, Blender, paid asset service or separate engine installation is
   needed in the Windows playable package. Keep its `runtime` folder intact.

The package includes the unmodified official **Godot 4.6.3 Windows x64**
runtime/editor executable. Its download was checked against the release's
SHA-512 manifest. Engine copyright, MIT licence and dependency notices are in
`runtime`. The engine is the official binary; the game source is independent.

**Which build am I running?**

Top right of the screen, and in the window title: `Landworks v0.9.0 • build
<commit> • <date>`. Run from this folder it is read live out of the
repository, so it cannot go stale — if it does not match what you expect,
you are running a different copy.

**Controls — keyboard**

Press **F1** in game for the same list; that overlay is the authority and
this table is copied from it.

| Action | Key |
| --- | --- |
| Change machine | Tab |
| Orbit camera / zoom | Z, C / mouse wheel |
| Cab or follow view | V (arrows or right-drag to look, Home to centre) |
| Tractor: travel / steer | W, S / A, D |
| Excavator arm (dipper) | W, X |
| Excavator boom | keypad 8, 2 |
| Excavator bucket | keypad 4, 6 |
| Slew | A, D |
| Boom offset | keypad 7, 9 |
| Left / right track | arrow keys (hold Shift to reverse) |
| Blade | up / down arrows |
| Stop tracks | S |
| Boom and arm, either pattern | I/K and O/L |
| Release the lifting strap | G |
| Put out another site block | J |
| Clear the block bay | U |
| Dump soil / tip the trailer | R / N, B |
| Tailgate | drops itself as the bin goes up |
| Drop or re-couple the hitch | H |
| Reset all machines | F8 |
| Swap ISO to SAE pattern | F6 |
| Inspection view / old yard | F2 / F12 |

The excavator ships on the **ISO** pattern.

**Controls — gamepad (PowerA Wired Controller for Nintendo Switch 2)**

| Action | Control |
| --- | --- |
| Arm out and in, slew | Left stick |
| Boom (pull back raises), bucket (push left curls) | Right stick |
| Each track forward | ZL / ZR |
| That same track in reverse | L / R |
| Blade, or tip the trailer on the tractor | D-pad up / down |
| Boom offset | D-pad left / right |
| Strap on the digger, hitch on the tractor | A |
| Reset the machines | Plus |
| Change machine | Minus |
| Re-bind any of it | F7 |

The tracks are on those four lower front controls and nowhere else. The
sticks are the two work levers: left is arm and slew, right is boom and
bucket. Neither stick drives the machine.

Soil tips out when you turn the bucket over — there is no dump button on
the pad.

Drive the excavator forward onto the earth pad and scrape its bucket lip
through a bank. The bucket must physically enter and move through soil.
Watch the HUD's bucket volume and dump with R. The crate, log and blocks are
free physics objects. The tractor tows a physically hitched loaded trailer.

This local integration has been exercised with Godot 4.6.3 on Windows:
real Compatibility-renderer screenshots and Jolt integration checks.
See `docs/WINDOWS_INTEGRATION_RESULTS.md` for measured results and limits.
A long interactive playthrough and 60 FPS performance qualification are
separate from these scripted checks.

## Detailed models and editable source

This package contains the integrated detailed tractor and excavator, split into
working parts, plus the editable Godot project and conversion script. Read
`docs/DETAILED_MODEL_INTEGRATION.md` for geometry adjustments, physics scope
and validation. Original Blender scenes are in the earlier detailed model pack.

## The dig site

A 54 m square of ground in front of the yard that can be excavated 10 metres
down — nine times the area of the old pad and over three times the depth.
There are two stockpiles to load from, a bench along the far side to cut into,
and a basin already open below grade.

What is under it changes with depth: topsoil for the first 350 mm, then clay,
then gravel, then rock from about 6.4 m. Dig down and the face changes colour,
what comes up in the bucket changes with it, and rock is where you stop — it
is far harder than this machine can cut, so the bucket rides on it.

Details and the figures are in `docs/DIG_SITE.md`.

## Building with the site blocks

A bay of interlocking concrete blocks sits on the yard side of the dig: a
part-built wall and one of each size loose beside it. The bay holds up to
**120** blocks. Pick one up with
the strap, swing it over and set it down — it does not have to be exact. Put
down roughly square and nearly still, within about 190 mm and 22°, it snaps
onto the block below and takes hold of it.

An interlocked wall behaves as one body and shrugs off a push that would walk
a loose stack apart. Lean on it hard enough and it goes over anyway, shedding
its top courses on the way down. Lifting a block out of a wall breaks its
interlock, so you can take one down as well as build it.

An interlock is rated at 3,800 newtons of shear, and it fails on the load
actually measured on it rather than on how far the block has moved.

**J** puts out another block, **U** clears the bay. Full details, including
the forces involved, are in `docs/INTERLOCKING_BLOCKS.md`.

## Scope of this build

Detailed machinery, the existing painted test meadow, a single editable 18m
soil pad and hybrid mobile soil parcels. Full granular particle collisions,
calibrated OEM hydraulics, track-chain contact and an expanded world remain
future work. This update integrates the detailed models, opens the soil pad
for below-grade excavation and consolidates the November 11 decisions.
See `docs/NOV11_INTEGRATION.md` for landscape recovery and Physics v2 status.
