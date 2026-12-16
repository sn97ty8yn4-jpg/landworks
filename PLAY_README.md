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
| Excavator boom | 8, 2 (number row or keypad), or I, K |
| Excavator bucket | 4, 6 (number row or keypad), or P, ; |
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
| Swap the bucket for the post-hole auger (bucket keys spin it) | M |
| Tip whichever trailer is hitched (farm tipper or rollover bin) | N, B |
| Tailgate | drops itself as the bin goes up |
| Drop or re-couple the hitch | H |
| Reset all machines | F8 |
| Swap ISO to SAE pattern | F6 |
| Inspection view | F2 |

The sandbox opens on the excavator, using the **ISO** pattern. Press **Tab** to take control of the tractor. Press **G** near a block to arm the lifting chain; the HUD shows whether it is armed or holding a load. Press **G** again to release it.

**Controls — gamepad (PowerA Wired Controller for Nintendo Switch 2)**

| Action | Control |
| --- | --- |
| Arm out and in, slew | Left stick |
| Boom (pull back raises), bucket (push left curls) | Right stick |
| Each track forward (excavator) | ZL / ZR |
| That same track in reverse (excavator) | L / R |
| Tractor forward / reverse | ZR / ZL |
| Tractor steering | Left stick |
| Blade, or tip the trailer on the tractor | D-pad up / down |
| Boom offset | D-pad left / right |
| Strap on the digger, hitch on the tractor | A |
| Reset the machines | Small + button |
| Change machine | Small - button |
| Re-bind any of it | F7 |

Godot does not recognise this pad by itself, so the game supplies its
layout (`pad_bindings.gd`, recorded off the pad with `tools/pad_probe.gd`).
Without it, ZL/ZR changed machine and reset, and Minus/Plus did nothing. To
check every control on the pad as the game reads it, run
`tools/pad_check.gd` (see the command at the top of that file). It names
any control that does the wrong thing. If you re-bound the pad with F7
before this fix, that profile is discarded once; the shipped layout is
correct.

The tracks are on those four lower front controls and nowhere else. The
sticks are the two work levers: left is arm and slew, right is boom and
bucket. Neither stick drives the machine.

The excavator bucket now carries up to 500 L. Its load display scales to the
larger capacity. Distributed contact under the shell resists burial while the
tooth edge cuts.

Soil tips out when you turn the bucket over — there is no dump button on
the pad.

Drive the excavator forward onto the earth pad and scrape its bucket lip
through a bank. The bucket must physically enter and move through soil.
Repeated powered track passes now press shallow ruts into the pad and push
small shoulders aside; disturbed soil gives the tracks less grip. Watch the
HUD's bucket volume and dump with R. The crate, log and blocks are free physics
objects. The tractor tows a physically hitched loaded trailer.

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

The whole 140 m playable yard is diggable, up to 10 metres deep. Within
about 12 m of a machine working the ground, the ground is drawn, cut and
driven on at 15 cm. That covers the excavator always, and the tractor while
its blade is cutting or a trailer is tipping. Trench walls, the lip of a
cut, track ruts and blade lines keep their edges there. Further out the
ground is the 45 cm grid. About ten seconds after a machine leaves, its
ground goes back to the 45 cm grid; the worked shape is kept and comes back
when a machine returns, and it is saved with the site. Older site saves are
not loaded: the site starts fresh once. Grass grows from
intact topsoil and is removed when the ground is cut; the bare yard and access
route blend naturally into the surrounding meadow.

Gravel and clay banks, stockpiles, a cuttable bench and a basin give you
several starting earthmoving tasks. Strata change from topsoil through clay
and gravel to rock. The terrain, collision and soil inventory all share the
same editable ground.

Details, assumptions and known performance limits are in `docs/DIG_SITE.md`.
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

Detailed machinery, a full-yard editable heightfield with dynamic grass, and hybrid mobile soil parcels. Full granular particle collisions, calibrated OEM hydraulics and genuine track-chain contact remain future work.
See `docs/NOV11_INTEGRATION.md` for landscape recovery and Physics v2 status.
