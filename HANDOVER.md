# Landworks — handover

Machinery sandbox: a Kubota-style KX080-3 tracked excavator and a B7100
tractor with a tipping trailer, on Jolt physics at 120 Hz, in Godot 4.6.3.
The machines are driven through real joint motors and contact forces, not
animation — every arm pose, track slip and load transfer is solved.

- **Repository:** https://github.com/sn97ty8yn4-jpg/landworks (branch `main`)
- **Version:** 0.9.0, shown on the HUD top-right with the live commit and date
- **Renderer:** GL Compatibility (deliberate — see *Constraints* below)
- **Licence:** AGPL-3.0-or-later for the original sources in `landworks/`
  (`docs/COPYING-NOTES.md`)

## Playing it

Double-click **`PLAY_WINDOWS.bat`**, or either shortcut in the project root
(`Play Landworks.lnk` / `Durham Park Sandbox.lnk` — both point at the same
batch file; copy one to the Desktop if you want it there). The first launch
runs an asset import and takes a minute.

Controls are in **`PLAY_README.md`**, and **F1** shows the same list in game.

> **A fresh clone will not run straight away.** `runtime/` is in
> `.gitignore`, so the bundled engine is *not* in the repository. On a new
> machine either drop `Godot_v4.6.3-stable_win64.exe` and the `_console`
> build into `runtime/`, or install Godot 4.6.3 so `godot.exe` is on PATH —
> the batch file looks for both, in that order, and explains itself if it
> finds neither. The art *is* committed, so nothing needs downloading.

## Layout

| Path | What is in it |
|---|---|
| `landworks/scripts/` | All gameplay and physics code — 60 GDScript files |
| `landworks/scenes/` | `sandbox_world.tscn` is the main scene |
| `landworks/assets/engineered/` | The rigged GLB machines and their textures |
| `docs/` | Design, physics and integration notes |
| `tools/` | Python test runners and model utilities |
| `tools/windows/` | Double-clickable wrappers for the above |
| `vendor/licenses/` | Third-party asset licence records |
| `.github/workflows/` | Three CI workflows |

The pieces worth knowing about first:

- `excavator_work_lab.gd` — the excavator: track forces, hydraulics,
  joint bands, the field-trial harness. The long comments in here record
  what was tried and reverted, and why; read them before changing grip or
  joint limits.
- `sandbox_world.gd` — world build, soil, camera, HUD, environment grading.
- `rigged_machine_art.gd` — binds GLB parts onto the physics bodies.
- `machine_finish.gd` — the weathering pass (mottle, mud, worn steel).
- `machine_plumbing.gd`, `machine_bodywork.gd` — geometry added on top of
  the model: hose runs, counterweight shoulder.
- `earthworks.gd` — the 54 m dig site: conserved heightfield, strata by
  depth, incremental slope failure, chunked surface. `docs/DIG_SITE.md`.
- `frame_probe.gd`, `frame_profile.gd` — where a frame actually goes, in the
  real renderer with the machine digging. Run it before and after anything
  that touches the soil or the block count.
- `block_kit.gd`, `block_yard.gd`, `block_body.gd` — the interlocking site blocks: the
  catalogue and geometry, then placement and the interlocks. Written up in
  `docs/INTERLOCKING_BLOCKS.md`, including the figures the topple gates are
  derived from.

## Tests

Two separate suites. **Both** matter: the first does not cover the second.

```powershell
.\RUN_INTEGRATION_TESTS.ps1
```

22 checks — import, visual smokes, controls, coupling, dig regression,
earthworks, hydraulics, the interlocking block kit. Minutes.

```powershell
py tools\run_work_tests.py --godot runtime\Godot_v4.6.3-stable_win64_console.exe --out "$PWD\field_test_results"
py tools\validate_physics.py --dir "$PWD\field_test_results"
```

The 13-case field battery and the gate that judges it. `run_work_tests`
only produces numbers; `validate_physics` is what passes or fails, and it
is the gate CI rejects on. Run this after **any** change to the track,
tyre, hydraulic or joint models.

The whole battery is slow. When one case fails, re-run just that one with
`--case lift_1000` (or any name the `--help` list gives) while you work on
it, then run the full set before pushing — several cases are calibrated
relative to each other, so a single green case proves less than it looks. `tools\windows\RUN_FIELD_TESTS_WINDOWS.bat`
does both, but note it must be launched from `cmd`, not from a PowerShell
wrapper, which mangles it.

### A standing rule about pad controls

**Every pad control goes through `pad_bindings.gd`.** Nothing else may read a
joypad button or axis directly.

This was broken in three places at once and the machine became undriveable:
the left stick drove the tracks through a raw axis read while the same stick
was bound to the arm and the swing; L and R slewed the house through a raw
button read while they were also bound to the tracks; and a second raw button
worked the strap. None of it was visible to the pad gate, which drives a
stand-in that replaces the bindings object — a raw read goes round the
stand-in by definition. `pad_mapping_smoke.gd` now reads the source of
`sandbox_excavator.gd` and `sandbox_world.gd` and fails on
`get_joy_axis`, `is_joy_button_pressed`, `stick_x(` or `stick_y(`.

It also checks how a raw axis is interpreted, which nothing covered: a
released trigger reports **-1** on plenty of pads, and read as if it were a
stick that is a full deflection which never goes away. ZL and ZR drive the
tracks, so that is a machine that sets off on its own and cannot be stopped —
the track brake only engages once the commanded speed is near zero.

### A standing rule about these gates

The thresholds were set from measurements, and several of them have caught
real regressions. **Do not relax a limit to let a change through.** During
this work a narrowed arm band made `lift_1000` — a reference *stall* case,
whose whole point is that 1000 kg cannot be lifted — start lifting it. The
gate was right: the change had quietly moved the pose the trials are posed
at. The fix was to decouple the pose from the limit, not to re-ground the
case.

## CI

Three workflows run on push, all currently green:

| Workflow | What it covers |
|---|---|
| `godot-ci.yml` | Import, parse, the 13-case field battery, the measured-behaviour gate |
| `earthwork-ci.yml` | Machine coupling |
| `visual-ci.yml` | Renders **real frames** under xvfb/Mesa and validates them |

`visual-ci` is the one that catches bad geometry; the physics suites will
not. `gh` is not authenticated in this working copy, so CI was read through
the public REST API — fine for reading, but re-running a workflow or
touching a PR needs `gh auth login` first.

## Constraints worth knowing before changing the look

**GL Compatibility has no reflection probes, no screen-space reflection and
no SSAO.** This is not a setting to flip; a lot follows from it.

- A **roughness map modulates almost nothing** here. A noise roughness map
  plus a faint normal map was added, measured, and found to be completely
  invisible — the difference between it on and off was indistinguishable
  from run-to-run framing noise. Surface variation has to be **albedo**.
- **Metallic reads as dark**, because a metal is dark except where it
  reflects something and there is nothing to reflect. Bright worn steel is
  a high albedo and a low roughness, with metallic kept *down*.
- There is **no contact shadow** under the machine.

Two further lessons the code carries, both learned the hard way:

- Measure geometry against the **skin**, never the bounding box. These
  meshes are rounded, so a box-derived position puts parts in mid air.
  `machine_plumbing.gd` and `machine_bodywork.gd` both sample vertices.
- Judge a visual change at **playing distance as well as close up**. Mud
  tuned on one close shot shipped as DPM camouflage on the tracks.

## Known open items

Honest list of what is unfinished or unexplained.

1. **Frame pacing — found and fixed.** The cause was two whole-grid sweeps
   in the soil: the slope-failure pass cost 23 ms at p95 and the terrain mesh
   rebuild 50 ms, each in the single tick it ran. Both are incremental now,
   and two more whole-grid costs found while scaling the pad up (a mass
   diagnostic at 143 ms, and the ground volume summed every tick) are gone.
   Physics mean went 38.6 to 20.8 ms. What remains is a ~25 ms tail on
   chunk-mesh and heightfield upload, which sits inside the engine call and
   did not move when the work budgets were halved. `docs/DIG_SITE.md` has the
   measurements and `frame_profile.gd` reproduces them.
2. **Engine vent.** An added louvre block was built and then **removed**:
   the only face on that flank flat enough to mount one is the face
   carrying the Kubota decal, which is not where a vent belongs. Placing
   it properly needs the model edited, not geometry laid over the top.
   `machine_bodywork.gd` records this.
3. **Asset licences.** Only the downloaded bucket has a record in
   `vendor/licenses/` (CC-BY-4.0, Alloyzy). The KX080-3, B7100 and trailer
   GLBs are described in `docs/RIGGED_MODEL_INTEGRATION.md` but have no
   licence file. **Do this before any public release.** Note also that
   `docs/ASSET_SOURCES.md` documents the older CC0 donor meshes, which are
   not what the game now uses.
4. **Trademarks.** The machines carry Kubota branding and model numbers.
   CC0 geometry says nothing about trademark; review before release.
5. **`lift_pivot_500` and `drag_clay_1000`** are calibrated around a flat
   quarter. Several reasonable improvements to track grip and load-share
   break them and have been reverted — see the recorded comments in
   `_drive_tracks`. Re-grounding these two cases is what unblocks that work.
6. **Collision is simplified.** Physics proxies, not the detailed meshes.
   Track shoes are visual instances, not individual links. Hoses, the
   counterweight shoulder and the fitted bucket carry **no collision**.
7. **Not OEM-validated.** Torque, flow and mass figures are engineering
   assumptions for a machine of this class, labelled as such in the code.
   The gate thresholds are provisional, not manufacturer data.
8. **Interlocking blocks.** Only vertically adjacent blocks join, so a
   single course on the ground is a row of loose boxes until something is
   laid across it; the clearance test uses world AABBs and can refuse a
   placement beside a block left at an odd angle; and nothing bonds a block
   to the terrain. See `docs/INTERLOCKING_BLOCKS.md`.
9. **The strap cannot measure a lift limit.** It is a rigid pin, so a hooked
   load pendulums rather than hanging, and a load resting on the ground locks
   the boom through the ground. `block_lift_calibration.gd` records both dead
   ends. The block catalogue's density is therefore grounded on the gated
   `lift_1000` case rather than on a measured limit. A sling with slack would
   make it answerable.
10. **A few decorative meshes still stand inside the dig footprint** and
    would hang over a deep trench. The grass, flower and pebble scatters are
    correctly excluded; four anonymous meshes are not yet traced.
11. **`MAX_PARTICLES` is still 800** across nine times the ground, so a large
    discharge on one side of the site competes with one on the other.
12. **The trailer load cycle is not driven end to end.** `trailer_load_smoke`
    checks that the tray catches a tipped load, that the tailgate hangs shut,
    opens on tip and reshuts, and that the tray rim is 2 m inside the
    machine's reach. It does not drive the excavator up to the trailer and
    load it: parking a machine beside a towed trailer in a script and keeping
    it there is its own piece of work, and an attempt measured the machine
    nine metres from where it had been put.
