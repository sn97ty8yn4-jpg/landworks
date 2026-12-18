# Landworks / Durham Park Sandbox — handover

Repository: `https://github.com/sn97ty8yn4-jpg/landworks.git`, branch `main`.
Phase start `8137e7a` → phase end `32229d2`, both pushed. 31 files,
+1868/−91.

Godot 4.6.3, Jolt at 120 Hz, GL Compatibility renderer. The bundled engine
is `runtime/Godot_v4.6.3-stable_win64_console.exe` and is not in this zip
or the repository.

## Update 2026-12-18 (18) — the paddock gum: dig it out, push it over, cut it up

- **Where.** One 4.1 t gum (`assets/gum/`, the Durham Destructible Gum V1 pack's model and manifest; the pack's own scripts are not used) stands in the dug yard at (30, -2), `GUM_AT` in `sandbox_world.gd`. It is one frozen body until it goes over, out of the tick's loose-load loops. An orange job diamond on the minimap until it is done.
- **Stages** (`gum_tree.gd`). *Dig*: each root and the plate has buried probe points from the manifest; one counts as exposed once the soil is 5 cm below it. The hold is the uncovered share of each root's and the plate's resistance (16000 + 3200 N·m, ×8). *Push*: the excavator's effort on the trunk (`_excavator_effort_n`: the hydraulic pressure's share of a full press past 14 MPa up to the 29 MPa relief, worth 20 kN, plus the tracks' drive) times the height it touches builds a leaky push (1.2 s); over the hold, it goes. Buried, a full press 3 m up holds at half the hold; half dug it still holds; dug about 1 m round it goes. *Over*: it falls in one piece, hinged on the trunk's base, the soil still over the roots heaved aside; the roots and plate pass through the soil while it goes (else Jolt wedges the far roots in the pit floor) and turn solid again once out of the ground. *Break up*: bucket or grab work at a joint wears it; the trunk's three joints parted (butt / middle / top / plate in four pieces) is the job done. Limbs and roots part the same way. Every loose piece is a prop.
- **Save.** The site save keeps the pieces, their places, wear and cut roots (`gum` in the structures record).
- **Test.** `gum_smoke` (in the long cases).

## Update 2026-12-18 (17) — destructible sheds, the Rural Reuse pack, a bridge road, a short HUD and a minimap

- **Sheds.** All four iron sheds (yard, machinery, river, far) are now the destructible timber shed (`demolition_shed.gd`, generalised: model/manifest paths, title, `job`, `with_bay`, `omit`, `deck_prefixes`...). Each still services vehicles while at least half its roof stands (`SERVICE_ROOF_SHARE`, `_bay_works`). Hay barns and houses are unchanged. The old demolition-job shed is separate as before.
- **Reuse pack** (`landworks/assets/reuse/`): lean-to (-30,30), windbreak (5,62.5) and stockyard (-55,61) are small salvage jobs; the loading ramp (by the stockyard) and the timber bridge (across the creek at z -60) are destructible fixtures, not jobs. Built on gravel pads levelled to the soil (`_ground_at`). Standing pieces are NOT in `props` (the per-tick loops); they join on coming down. Fallen pieces of every structure go in the site save (`_shed_record()["structures"]`).
- **Bridge road.** Gravel from the yard through a new gate in the x=48 fence to the west approach, and from the east approach through the edge gate to a new lane east. None on the boards. Trees and reeds are kept off the line. The gravel shader is now `cull_disabled` (the +x lanes were invisible before).
- **Grab.** A clamped load could rock both jaws one way together, undamped, and the clamp reading flickered to zero. Now that swing is damped while clamping, and "pressing" is judged by the gap between the jaws (measured jaw angle rates).
- **HUD.** Short by default: the machine and its one number, then only damage, a fire, deep water or a nearby salvage job. F12 shows the full readout. The job panel is one line. A round heading-up minimap with a compass ring, top right (`minimap.gd`): a top-down photograph of the site retaken every 60 s, with live markers for machines, working sheds, jobs and the bridge. The bucket, trailer and tipper fill gauges now float by their carrier while it holds soil and hide when it is empty.
- Tests: new `structures_smoke`, `hud_smoke`; `countryside_smoke` counts timber sheds with the shed models. Suite 53/53.

## Update 2026-12-18 (16) — half damage, the V20 excavator, a 20-block yard

- **Damage halved on every vehicle** (`sandbox_world.DAMAGE_RATE = 0.5`):
  knocks (`percent_per_mps`), roll-overs, flooding and the grab's crush all
  scale by it. Thresholds are unchanged. `machine_damage.min_knock_percent`
  (the scuff floor, 0.5 %) scales with it too, so a knock that counted
  still counts. damage_smoke: 14 m run-up to the wall (11 m gave 33 km/h,
  14.6 %, short of smoke; 20 m bounced into two knocks), the shed checks
  start from 30 % worn, the roll check reads `roll_percent`, the flood
  check waits 4 s. No limit was lowered.
- **KX080-3 V20 "Fabricated"**: the four `kx080_3_*.glb` files replaced in
  place (node names identical to V19; 11-16 MB each instead of 44-53 MB).
  Its built-in `Quick_Hitch_Adapter` hangs off the model's Bucket node,
  which the fitted bucket already hides, so only `quick_hitch.gd` shows.
  Its `Bucket_Tip` is moved out by the adapter's socket (0.145, -0.039);
  `rigged_machine_art.bucket_tip_local()` takes that back off, or the soil
  would be cut 0.15 m past the teeth. Full suite 51/51.
- **Starting block yard 20 blocks** (was 109): the 5-block wall, one loose
  of each kind, and 11 extras in the first group (`EXTRA_BLOCK_COUNTS`).
  block_kit_smoke now forgets the site save just before opening its world:
  a game left open autosaved its 109-block yard into the test.

## Update 2026-12-17 (15) — a rotating demolition grab for the excavator

From the Durham_Rotating_Grab_V2 pack: only its GLB and metadata are used
(`landworks/assets/grab/`); the pack's scripts and scene were not run or
copied. `grab_tool.gd` builds it; `grab_smoke` ("GRAB PASS") checks it.

- **M** cycles the arm's tools: bucket → auger → grab → bucket.
- **Quick hitch (`quick_hitch.gd`).** The dipper now carries a pin-grabber
  coupler: black shaped cheeks pinned at the top to the dipper and the
  knuckle link, a front hook and a green sliding latch underneath. Every tool
  hangs from it by its own two pins (the bucket model's ear bosses), so the
  bucket body is built a hitch's depth (0.22 m) further out and hinged at
  `bucket_hinge_local` (excavator_work_lab builds it there; zero for the lab
  rigs). Use `bucket_pin_world()`, not `bucket.global_position`, for the
  pin. The ram rod and guide links aim at the hitch's link pin; the auger
  hangs from the hitch's lower pins; the latch runs back and out on M. The
  hitch is art only (no collision, no mass). With the tool further out the
  bucket was built 0.24 m into the ground, so the excavator's boom rest went
  0.30 → 0.40. chain_limit_smoke now hangs its block from the eye by its
  coupler instead of making it inside the bucket heel (that ejection, not
  the swing, was the 94 mm); its 80 mm gate is unchanged (71 mm now). Full
  suite: 51/51.
- **Pinned into the hitch.** The bucket lever tilts the grab through the
  same arc a bucket has. It goes on folded (full curl) and collides with
  nothing until it is clear of the ground, so it can't be made inside the
  soil collider when fitted on a low arm.
- **Built at 1/1.3 of the pack's size** (`SIZE`): the pack's grab was 30%
  too big for the KX080. Art, collision, pivots, throat and the clamp's lever
  arm all scale; the mass stays 430 kg.
- **Jaws on the aux circuit:** hold Shift with 4/6, or the pad's auger button
  (X) with the bucket stick. Curl closes, dump opens; they stop where they
  are let go, or keep their pressure if they are clamping something.
- **Rotator:** D-pad left/right, [ ] or keypad 7/9, continuous. The boom
  offset is idle while the grab is on.
- **Grip is friction only**, the jaws capped at 30 kN: no welding the load
  on. It carries a 135 kg post in the closed tines and holds an 800 kg block
  by squeeze (the test checks the clamp is still on) with ~50 mm slip.
- **Shed:** pulling on a standing piece the jaws hold strains it
  (`demolition.hit`) until it comes away.
- **Vehicles:** it lifts loose bodies, car and tractor included (not
  animals). Squeezing a vehicle damages it; the grab and the excavator are
  never hurt.
- **430 kg** in all, replacing the 300 kg bucket (150 carrier + 120 head + 2×80
  jaws). Bucket soil handling and the strap search are off while it is on.
- **Sound and feel:** aux loop while rotating, relief when the jaws are held
  hard, a hit on the bite, the hitch clunk on and off; pad rumble on the bite.
  No HUD line beyond the tool name, and the shed job's hint.

## Update 2026-12-17 (11) — mowing job: V2L B7100, 60-inch belly deck, long grass

**New tractor model.** The supplied B7100 V2L lightweight pack replaces the
old B7100 art in `assets/engineered/` (body plus the four L/R wheels and the
two generic wheels; the old files and their external PNGs are gone). Physics
is unchanged: same 1.40 m wheelbase and tyre sizes; the model's front hub
sits 8 mm under the physics mount, which nobody will see. The V2L has no
roll bar. Two import traps:
- The body's `steering_wheel` node ends in `_wheel`, which Godot's
  importer takes as a VehicleWheel3D hint, renaming it `steering`.
  `.import` files are git-ignored, so the fix is in code: `repivot()`
  falls back to the parent of the part's `<name>_surface*` mesh. That's
  tested with the default import settings.
- The pack's moving parts (blades, pulleys, chute, gauge wheels, lift
  links, steering wheel, HST rocker, PTO and lift levers) need turning
  about their manifest pivots. `mower_deck.gd`'s `repivot()` hangs each
  one under a node at its pivot, under its original name, so the effects
  pack's rotor code and `b7100_controls.gd` turn them correctly.
  - Corrected in update (14): the deck's parts are placed at their pivots
    by their node matrices; they are not at the model origin. `repivot()`
    detects a part already at its pivot and leaves it there.

**The deck** (`mower_deck.gd`, model `assets/mowing/b7100_mower_60in.glb`).
- It's not a rigid body, and it adds no mass or drag to the tractor.
- Lowered, it rides on its four gauge wheels on the ground. The physics
  body rides about 0.2 m higher than the model's nominal 0.508 m, so the
  links reach up to 0.40 m down.
- The three-point lift raises it 0.14 m over 0.16 m of lift. Lift is
  Q/E or D-pad up/down while it's on; with no blade coupled, the
  sandbox integrates `rear_blade.lift` itself.
- Two cut heights, 50 and 100 mm: `[`/`]` keys or the pad's boom offset
  buttons.
- PTO: Space or the pad's "auger_run" button, tractor only. The auger
  toggle is now `active_machine == 1` only, for the keyboard too.
- H (pad "couple") drops the rearmost thing: blade, then trailer, then
  deck. Driving over a dropped deck picks it up on its own (centre within
  1.0 m, heading within 52°, under 2.2 m/s); pressing H near it reaches
  1.6 m / 72°. It re-arms once the tractor is 2.8 m away.
- Blades stop if a cow or hen is under the footprint.
- A blade tip under 12 mm off the ground scalps the cell.

**Long grass** (`long_grass.gd`).
- The south paddock between the homestead and the hay shed, x −18..16,
  z 55..68.5: 1,836 cells of 0.5 m.
- Drawn as one 10-blade clump per cell in 16×16 MultiMesh chunks, with no
  shadows and a draw range of 90 m. Only changed cells are rewritten.
- Cells are long, mown (two stripe tones by travel direction), scalped or
  buried. Digging or tipping on a cell (>8 cm change, resampled 160 cells
  every 0.5 s) buries it.
- The windrow lands 1.35 m off the right of the deck.
- Grazing cattle take the tops down slowly, to no lower than 0.18 m.

**The job** (`mowing_job.gd`).
- Site menu → "Jobs: pick one" lists the three grading jobs and "Mow the
  south paddock". F3 cycles all four.
- Picking mowing stands the grading job down (`grading_jobs.stand_down()`),
  regrows the grass, drops the trailer and blade, and puts the tractor
  at the paddock's west end facing east with the deck in front. The gate
  approach in the yard has the spare-block stack at (0, 44).
- Done at 90% mown. ★★★ needs ≥98% mown and ≤1% scalped; ★★ needs ≥95%
  and ≤3%.

**Discharge.** The supplied mowing effects pack is in `assets/mowing/`
(`mowing_fx.gd` plus two textures). Its one change: a local renamed from
`load`. The particle caps are lowered to 256/64/120, and its ground query
is `long_grass.ground_at` (bilinear, cheap).

**Seat view.** V (pad "view") on the tractor. The eye is 1.50 m up over
the seat, not the manifest's 1.12 m, which is under the wheel rim.

**Tests.**
- `mowing_smoke.gd` (MOWING_PASS, added to `RUN_INTEGRATION_TESTS.ps1`):
  picks up after 3.2 s, 109 cells cut to a median 49 mm, 39 windrow
  cells, lifts 0.14 m, drops.
- `mowing_snapshot.gd` (windowed) saves views and times frames over the
  paddock with the grass shown and hidden. Three runs gave +3.9, −2.1
  and −4.8 ms: within the run-to-run noise at ~20 fps.

## Update 2026-12-17 — floods: the river comes up, the creek goes over its banks

**Creek flow.** Base 1.0 m3/s (was 0.6), storm 3.5 m3/s (was 2.2), in
`water.gd`. The storm brings the creek bank-full. 4.0 m3/s was tried: the
creek alone then spilled into the yard inside three minutes, because the
bank lip west of the creek stands only ~5 cm above the yard's grade. That
fails water_smoke's "flat yard holds standing water" gate, so 3.5 it is.

**East edge drains.** The world's east edge used to be a wall, so every drop
over the banks ran west into the yard. It is now a broad weir like the south
edge, counted in `total_out_edge`.

**The river floods, slowly.** `weather.river_flood` follows rain over 240 s
up and 900 s down (the creek's `wet_spell` takes 90 s / 600 s).
`countryside.river_level()` is −1.0 m plus up to 0.75 m. The river sheet is
drawn 45 m half-width (was 16), so it spreads over its flats as far as the
ground allows. The downstream creek ribbon is backed up to the river's level.

**The creek meets the river.** Once `river_flood` > 0.3, weather sets
`water.river_stage` to the river's level. At the east and south edges
(`_over_edge`), outflow is then only the head above the river: the edge is
drowned. Where the river stands above the water inside, it comes in over the
edge (`total_in_river`, part of the budget). So a few minutes into a storm
the creek can't get away. It backs up and spreads over the low strip either
side, up to the yard fences. At its peak the river is −0.25 m, still below
the yard's grade (~−0.03), so the yard itself stays dry.

**Dammed, it spreads sooner and wider.** Probe at 4 m3/s for 4 minutes:

| Case | Over the banks |
|---|---|
| Open creek | ~120 m2 |
| Dammed | ~1800 m2, reaching 50 m |
| Dammed, river up | ~2100 m2, reaching 64 m |

**Cost.** A water step costs 2–3 ms with the creek in its banks. With the
wide floods above it was 10–16 ms. That is the price of a big flood; it is
still one step at 15 Hz.

**Test.** water_smoke passes: creek 1.00 in / 0.88 out, dam rise 0.31 m,
storm pond 0.35 m, yard dry, ford crosses. Its storm runs the weather by
`step()` only, never `apply()`, so `river_stage` stays −INF there. The gate
tests the creek's own storm, not the river's backwater.

## Update 2026-12-17 (14) — every shed services, limp home at 60%, deck blades, the old shed to pull down

**Every shed services.** Any shed's bay (`countryside.service_bays`) now
repairs, not only the machinery shed's, at the same 20%/s with the same bar,
sparks and sound. While damaged, the HUD names the nearest shed, with its
distance and compass bearing (`sandbox_world.nearest_shed`).

**Limp home at 60%** (`LIMP_SHARE` 0.6 in `car.gd`, `tractor_damage_art.gd`
and `sandbox_world.gd`). However wrecked, a vehicle can still make 60% of its
top speed:
- Car: the cap is never under 108 km/h (60% of the 180 governor). Power is
  never under 45% (`LIMP_POWER`), which is enough to hold that on topsoil.
  The rolling drag is held to twice normal (`LIMP_ROLLING`). The XC90 pack's
  D3 asked for 9 times, which no limp power gets past. D3 keeps a third of
  its steering.
- Tractor: the damage profile's speed and power never go under 0.6.
- Excavator: travel by state is [1, 1, 0.8, 0.6], and `digger.power_factor`
  never goes under 0.6.

**Mower deck blades and spindles.** They sat outside the deck because
`repivot()` added the pivot twice. The GLB already places each part at its
pivot by its node matrix, so the old code spun each part about twice its
pivot. `repivot()` now leaves a part that is already at its pivot where it
is. The tractor's own levers, which are at the origin, are still moved.

**The old shed: a demolition job** (`demolition_shed.gd`, assets in
`assets/demolition/`, from Durham_Destructible_Shed_V1).
- A derelict 12 x 8 m four-bay timber machinery shed at (34, 82), set at the
  lowest ground in its footprint.
- It is 209 pieces from the pack's manifest: posts, rafters, purlins, girts,
  rails and iron sheets, each its own body with the manifest's mass. The 12
  footings are fixed.
- The pack's own `destructible_shed.gd`, scene and Python were not used or
  run. Only the GLB and `shed_manifest.json` are read. Its textures are
  embedded at import (`embedded_image_handling=3`, `.import` force-added).
- How it comes down:
  - Each piece rests on the pieces the manifest lists as its supports.
  - A piece comes down when its accumulated blows pass its
    `break_impulse_ns`, when the excavator's chain takes it, or when it has
    nothing left to stand on. The last of these cascades: pull a post and
    what it held comes too.
  - Vehicles hit it through `_shed_blow`. The excavator's tools count as a
    2.5 t blow and are never hurt.
- At rest it costs nothing:
  - A standing piece is frozen in place.
  - A piece that has come down is frozen where it lies once it has stayed
    within 8 cm and 7° for 1.5 s, or within 0.3 m for 6 s. The second rule
    is for thin sheets that buzz on the spot in a pile.
  - A moving machine within reach wakes pieces, as do the chain and a
    moving piece nearby. Whatever lies on a woken piece wakes with it, so
    a stack never hangs in the air.
  - The physics' own sleep was not enough: in a tangled pile it never
    came.
  - With 91 pieces down and resting, the whole sandbox ran at about 11 ms
    a tick, in line with the shed standing.
- Reuse: a salvage bay (a gravel pad and three bearers) lies 15 m west of
  the shed. Timbers stacked crosswise on it count as salvaged. The job is
  done when nothing stands and at least 30 timbers are in the bay. The HUD
  shows progress within 60 m.
- Saved with the site: `site_memory.save_site(..., shed)` stores which
  pieces are down and where they lie; `load_shed()` reads them back.
- Test: `demolition_smoke` (expects `DEMOLITION PASS`) checks the support
  cascade, a sheet coming off alone, settling and freezing, a car knocking a
  post out, the resting cost, a machine waking the pile, a 36-timber
  crosswise stack completing the job, and the save round trip.

## Update 2026-12-17 (13) — the repair game: one workshop, softer knocks, hazards, saved damage

Built to the player's 15 answers (kept in the damage-repair design notes).

**Service.** Only the machinery shed's bays service now (`SERVICE_SHED`).
Changed in update (14): every shed services.
- Repair costs time only: 20%/s, back to new.
- The HUD gives the shed's distance and compass bearing while damaged.
- While a vehicle is serviced:
  - a progress bar shows for the vehicle being driven;
  - sparks come off its flank, with a flickering weld arc and a work light;
  - a workshop loop plays (`assets/audio/workshop/workshop_loop.wav`, made by
    `make_workshop_sounds.py`, standard library only);
  - the smoke thins as the damage falls.

**Softer.** `per_mps` is halved (car 4.5, tractor 7, excavator 9). A 33 km/h
wall hit is now 29%, not 58%. The excavator still takes nothing through its
own tools.

**The engine going** (`machine_damage.gd`):
- an oil trail of dark spots on the ground from 40%;
- fire, with a flickering light, from 90%;
- a rough engine from 30%: `machine_sound_pack.rough` drops firing strokes
  and makes the pitch hunt.

**Hazards:**
- Rollover: once per roll, when the vehicle tips past ~70°. Car 15%,
  tractor 18%, excavator 22%.
- Water over the air intake floods the engine at 5%/s (intake heights: car
  0.55 m, tractor 0.7 m, excavator 1.1 m).
  - `sandbox_world.water_depth_at` reads the dug-earth grid's water, or the
    river's surface over `outer_height` out in the country.
- Landings count for more (`landing_weight`), so drops into pits bite.

**Obstacles:**
- Fences and gates give way to a vehicle above 1.6 m/s. The collider goes,
  and the posts and wire bays (or rails, or the gate leaf) are tipped flat.
  - The bay that ran up to a fallen post has its wire dragged down to the
    ground.
  - The vehicle keeps 3/4 of its speed and takes a third of it as a blow.
  - `countryside.break_fence(body, near, travel)`; the colliders are tagged
    with meta "fence".
- Livestock: `animals.beast_hit` gives a dead-blow share by the beast's
  weight. The signal is connected in `_build_animals`, which runs after
  `_build_damage`.
- Loose props and blocks: a dead blow by their mass.

**Saved.** `site_memory.save_site(earth, yard, damage)` keeps each vehicle's
record (damage, knocks, worst, taken, services); `load_damage()` reads it
back. Restored on start when not in smoke mode. Reset (F8) keeps damage.

**Test.** `damage_smoke` now checks all of the above. It first resets every
record, because a game open alongside can autosave between `forget()` and
the world's load.

## Update 2026-12-17 (12) — XC90 and KX080 crash models, vehicle-on-vehicle damage, car paint

**Car paint.** The XC90 handover's colours were picked as screen colours
but written into glTF's linear slot, so the importer brightened them twice.
- `car._finish` restores each material once, as it loads.
- The paint was also re-set to a deeper Denim Blue with little metal; in
  full sun it had read pale grey.

**XC90 Crash R3** (`assets/vehicles/xc90/crash/`, with its README).
- D1–D3 follow the car's damage stage (25/55/85%). The crash model's body
  is merged as the healthy one is, with shared materials. The car keeps its
  own wheels; a `Carrier` node between steer and spin poses the bent right
  front.
- `crash_gameplay.json` drives the handling: drive torque, speed cap (as a
  governor), steering authority and rolling resistance.
- The pack's D3 is fully immobilised. That would strand a player who can
  only repair by driving into a shed, so D3 keeps a limp-home crawl: 12%
  drive, 10 km/h, a third of the steering.

**KX080-3 Impact Damage** (`assets/engineered/damage/kx080_3_damage_0N.glb`).
- `excavator_damage_art.gd` swaps same-named meshes on every part the rig
  still draws from the model. Parts the rig rebuilt (engine cover,
  counterweight crease, valve cover, exhaust) and its own track belts and
  rams are left alone.
- The variants' `.import` files are committed with
  `embedded_image_handling=0`. Otherwise each variant extracts the model's
  442 textures again. Surfaces keep the part's own material, matched by
  name ("<paint> | impact N baked" maps to "<paint>"), so the pack's baked
  scrape images are not used; the dents are.
- Each variant loads when first needed (~30 ms headless). Background loading
  is not used: off-thread mesh creation broke the headless renderer.
- Travel is capped by state: D2 60%, D3 25%.

**Driven into, not just crashing.** `sandbox_world._vehicle_contacts`
watches contacts between the vehicles' bodies (contact monitoring is on for
car, tractor and every excavator body).
- On a new touch, each side is scored by the change in speed a dead blow at
  the closing speed would give it: the closing speed × the other's share of
  the two masses, from 0.6 m/s (`machine_damage.struck`).
- The excavator is the hammer: its boom, arm, bucket and blade never take
  damage from hitting a vehicle. Its house and tracks only do when the other
  vehicle was moving faster than they were.

**Smoke** is lighter and translucent at its worst.

**Test.** `damage_smoke` now also checks:
- a parked tractor rammed by the car at 3 m/s: tractor 24.6%, car 3.6%;
- the car dropped on the bucket: car 41%, excavator 0%;
- the car going through D1–D3 and back;
- the KX080 at D3 (89 parts dented) and back.

## Update 2026-12-17 (11) — car sound, impact damage, shed service

**Car sound.** `assets/audio/car/make_car_sounds.py` (stdlib only) writes
the XC90's clips as 32 kHz WAVs: four engine bands (850/1800/3000/4600 rpm),
a load loop with a turbo whistle, tyre roll, tyre squeal and two impacts.
`machine_sound_pack.gd` searches the pack folder, then this one, for .ogg
or .wav. The car's bands bend pitch 0.70–1.45 (the diesels 0.90–1.12). The
car takes the tractor's gravel and grass tyre loops on dirt.
`sandbox_world._update_car_voice` mixes them. The car is silent parked and
not driven.

**Damage.** `machine_damage.gd` sits on all three vehicles. It reads the
change in velocity over 3 ticks (vertical weighted 0.5). Above a threshold
each m/s scores a %:

| Vehicle | Threshold | Score per m/s over |
|---|---|---|
| Car | 2.6 m/s | 9% |
| Tractor | 1.6 m/s | 14% |
| Excavator undercarriage | 1.0 m/s | 18% |

- One knock is one event. Teleports and resets are not knocks, and a reset
  does not repair.
- Power fades above 10% damage, down to 35% at 100%.
- Engine smoke starts at 15% and darkens and grows with damage. The
  excavator's smoke follows the slewing house.
- The HUD shows the active vehicle's damage and the site score (knocks,
  damage taken, services).

**Service.** Every in-drive shed (`countryside.service_bays`: yard shed,
machinery shed, hay sheds, river and far sheds) services a vehicle that
stands in a bay under 0.5 m/s, at 20%/s.

**Shed slabs are solid now.** The supplied shed has no floor, and the old
plinth was a visual box you drove through. It is replaced by a battered
slab, which has a convex collider inside the drive area. Its sloped edges
are the ramps.

**B7100 impact models (Kubota_B7100_V2L_Impact_Damage_R2).**
- The body patches and front wheels for states 1–3 are in
  `assets/engineered/damage/`, with the pack's README and validation.json.
- `tractor_damage_art.gd` maps damage stages (25/55/85%) to states. It swaps
  same-named meshes on the loaded V2L body, poses the portal knuckles and
  bends the front wheel carriers (between steer and spin).
- It also applies the pack's profile through `tractor.apply_damage_profile`:
  power, governor speed ceiling, front grip (left full, right 45%),
  steering response and bias, rolling drag, and PTO off at states 2–3.
- The figures are copied from the pack as data. None of the pack's scripts
  are run.
- State 0 restores everything.

**Test.** `damage_smoke` checks:
- a wall at 33 km/h is one knock of 58%, with smoke and power loss;
- the car stands on the yard shed slab and is serviced to 0%;
- the tractor goes through states 1→3 and back, with power 0.82/0.48/0.18
  and no PTO at state 3;
- excavator damage takes power.

## Update 2026-12-17 (10) — Volvo XC90, a third drivable vehicle

- `landworks/scripts/car.gd`: a rigid body on four ray-cast tyres, the same pattern as `tractor.gd`. It has a 184 kW / 350 Nm torque curve, a torque converter, an 8-speed auto, a 180 km/h governor, slip-angle tyres sharing one friction ellipse, ABS, a Space handbrake that locks the rears, bump/rebound damping, anti-roll bars and a bump stop. Continuous CD is on.
- Grip comes from the earthworks soil under each tyre (`_surface_kind`, `_grass_cover`, `track_grip_factor`). Any non-soil static ground counts as "sealed" (mu 0.97).
- Skid marks are a MultiMesh strip, capped at 1400, fading over 45 s. Dust comes off the rear tyres on bare ground. Ruts on bare topsoil/clay go through `earth.deform_track_sweep`.
- `sandbox_world.gd`: Tab now cycles tractor → excavator → car (`active_machine == 2`). The car also has its own camera, HUD, F8 reset, `animals.watch`, water and far-sleep entries. It is parked at `CAR_PARK` on the access track.
- Model: `landworks/assets/vehicles/xc90/XC90_V3C_GAME.glb` (69.6k tris) from the user's handover zip. It is merged at load into one mesh per material, plus wheels and brakes. **There is no licence or attribution file in the zip.** Its README says the mesh was generated procedurally with no external mesh. The car is silent: it has no audio hooked up yet.
- Merged into main after the pad and mowing work: the handbrake is also on
  the pad's `auger_run` button (Nintendo Y), the button that is Space on
  every machine - auger, mower blades, handbrake.
- Test: `car_smoke` (registered). Results: 0–100 km/h in 7.69 s, 100–0 km/h in 42.4 m, a 0.96 g turn with 3.2° roll that stays upright, and a 0.67 s jump that lands upright. Also passing: reset, machine_controls, countryside, cattle, livestock, rigged_model, machine_visual.
- Seen in the running game (windowed probe):
  - The model reads correctly, wheels and brake lights included.
  - A handbrake turn lays continuous marks and raises dust on the yard dirt.
  - A 0.75 m kicker at 50 km/h gives 0.55 s in the air, and it lands upright.
  - It stops against paddock fences. Hitting a site block at speed can roll it onto its side; F8 resets it.
- Skid-mark strips are pulled 0.10 m towards the eye in view space. The drawn ground sits above the collision ground between grid points, so strips laid on the contact were disappearing in patches.
- `frame_profile` (windowed): 10.2 fps with the car, 10.3 without it. The car adds about 67 draw calls and 70k triangles. The low absolute figure is because two other Godot processes were running at the same time.

## Update 2026-12-17 (9) — grass decals on bare ground, landscape test, dig note

- **Grass decals.** The pack's `sparse_kikuyu` (a creeping runner) and
  `dry_grass` (a strip of dry tufts) are top-down decals with alpha, not
  tiles or cards. The earthworks ground shader (also the fine chunks) now
  scatters them over bare, undisturbed topsoil: the yard, the access strip
  and the clay work area. Each 3.5 m cell gets at most one decal, in 70% of
  cells: 38% runners (1.4 × 2.8 m) and 32% tufts (3.0 × 1.0 m), randomly
  placed and turned. They fade out between 40 and 90 m.
  - Graded to the painted meadow: runners to its olive, tufts to straw. The
    photographs at full strength read as pale lime specks.
  - Where: flat ground (`level`) whose cell colour is still the topsoil tint
    (`topsoil_tint`), not grass. Ruts (darkened), clay and gravel faces,
    and banks get none.
  - Known limit: the shader cannot see dig history, so a shallow fresh cut
    in topsoil can still show one until it is rutted or the cell changes
    colour.
- **`landscape_smoke`** renders screenshots, so headless it waited for ever
  for a frame (frame_post_draw never fires). It now fails at once with
  "LANDSCAPE FAIL needs a window" (exit 4). Run with a window, it passes.
  `docs/LANDSCAPE_INTEGRATION.md` says so.
- **Frame rate after the farm work** (`frame_profile.gd`, digging, this
  laptop, back to back): `0e04da7` (before the fences, gates, herds,
  livestock pack and grass decals) 20.2 fps, physics 20.8 ms a frame; now
  20.5 fps, 20.2 ms. GPU and draw calls (about 4,450) unchanged, every probe
  section within a few percent. A first run straight after the test sweep
  read 17.4 fps and 29 ms physics: throttling, not the build. Draw calls
  are well above the ~2,600 in "Frame rate" below on both builds, so that
  rise predates this work.
- **Livestock checked in game**: all 30 cattle rigged, grazing heads-down
  and walking as herds inside their paddocks; 14 chickens foraging in two
  flocks by the homestead and hay barn. Every herd draws the pack's black
  cow, including those `HERDS` lists as Hereford and Murray Grey. Kept as
  all-Angus by choice: a hide recolour (Hereford red and white, Murray
  Grey) was tried and dropped.
- **Cow grazing pose and turning** (`livestock_rig.gd`, `animals.gd`):
  grazing now drops the neck from the withers in one line (Neck 1.8 rad,
  Neck1 0, Neck2 -0.1, Head -0.75 at full graze) so the muzzle reaches the
  grass; before, the bend was spread down the neck and the head curled
  under, about 0.5 m short.
- **Cow turning: a pivot gait.** `_move` records each beast's turn rate
  (`"turn"`). Slow turns pivot about the hindquarters (0.5 m behind the
  middle; `_move` shifts the body for it), at 0.5 rad/s standing, and a turn
  of over a radian is mostly made standing before it walks on. In
  `pose_cow`, `pivot` (turning, not under way) gives about three short steps
  a radian: forelegs side-step toward the turn (roll 0.17), crossing and
  spreading; hind legs step nearly in place; the forward swing is cut 95%;
  the back bends into the turn, leans out of it, and the head leads. Planted
  forefeet slide 0.2-0.45 m a radian (1.15 m if turned on still feet). The
  instant quarter turn on unwalkable ground is now a goal to the side.
  In game, 1,376 near-still turning samples, legs stepping in all but 5.
  `livestock_smoke` and `cattle_smoke` PASS.
- **Machines are solid to the stock** (`animals.gd` `shove`, called for
  every cow each frame and from `poultry.gd` for every hen). Every body of
  each watched machine (each `watch` body, the bodies under it, and its
  machine's other bodies - excavator tracks, house, boom, bucket, blade) is
  tested as a box in its own frame. A beast inside is pushed out of the
  nearest side and bolts; the first touch costs the machine the momentum it
  gives the beast (cow 550 kg, hen 2.2 kg), then only hoof drag (0.6 g of
  its weight); a cow pinned on a fence stands and all but stops it. Probe:
  tractor at 2.3 m/s into a cow drops to 1.3, then shoves it 3.6 m in 2 s at
  1.5 m/s. `animals.bumps` counts touches. A new vehicle is covered once it
  is in `animals.watch`.
- **Old primitive props gone**: the box "rock", crate, clay block and
  timber cylinder (`_make_prop`) are removed. The excavator's built-in
  1.5 t `Suspended_Test_Load` stays (the lab rig reads it every tick) but is
  hidden, frozen, collides with nothing and is not in `props`;
  `sandbox_hook_smoke` now hooks a block-yard block.
- **No wires over the creek**: fences used to sling two strands across it
  with no posts (`_floodgate`); they now end on a strainer at each bank. The
  cattle barrier across the water is kept.
- **The country is drivable out to the river and beyond**
  (`countryside.gd`, `DRIVE_HALF_M` = 195 m each way from the centre;
  the diggable world is still the 140 m heightfield). The ring's ground
  is laid in even 3 m squares out to there, and the very triangles drawn
  are one `ConcavePolygonShape3D` (`DriveCountry`, ~24.5k triangles), so
  wheels sit on what is seen. Wire fences there are solid (one
  `WireFences` body of boxes, put together before it enters the world);
  every gateway in it swings for a machine (95 gateways, 190 leaves), the
  lanes' side and end gates included; trees and sheds there are solid. A
  boundary fence with no gateways closes it, and the unseen `DriveBoundary`
  wall 2 m past it closes the gap where the river runs through. It cannot
  be dug. The sink under the painting moved out (`SINK_FROM_M` 185,
  `SINK_TO_M` 245, `RING_REACH_M` 320) so the drivable corners stay level.
  Countryside build 3.4 s -> 5.1 s.
- **The river is water to wade**: `water.gd` asks `outer_surface` /
  `outer_flow` (set by the countryside: `river_surface_at`,
  `river_flow_at`, following `set_flood`) past its own grid, so hulls take
  buoyancy, drag and the current there. Probe: the tractor out the east
  lane, through the edge gate and the lane's end gate, down the bank and
  in to 1.2 m, slowing from 2.7 to 1.0 m/s with 3.5 kN of lift.
- **Water ignores ground surfaces as obstacles**: `add_obstacle` skips
  `ConcavePolygonShape3D` - the drivable country's bounding box had stood
  an 8 m wall of water at the creek inlet.
- **`countryside_smoke`**: "nothing past the edge of the world has
  collision" became "nothing past the drivable country" (the design
  changed, not the strictness), plus rays that must land on the drawn
  ground by the river, in its bed and on far paddocks, and find nothing
  past the boundary wall.
- **Painted backdrop lifted into valley sides** (`landscape_backdrop.gd`
  `LAYERS`): far ranges to about 6 degrees over the yard's horizon,
  pastures 4, near treelines 3 (they were a strip mostly behind the 3D
  hills). Each belt carries on below its art in its lower colours to
  `BELT_FOOT`, so no gap shows under it, and `MUTE` 0.22 takes the colours
  toward grey to sit with the modelled country.
- **The auger has a stand**: `sandbox_world.gd` `AUGER_STAND` (10, 0, 3),
  east of the excavator past its reach - an A-frame with the auger hung
  plumb in it, solid. M takes it onto the arm and the stand shows empty;
  the excavator HUD line says "M auger" / "M bucket".
- **Open: `block_kit_smoke` fails since 7e8a70e** - "The starting wall
  settled with 3 interlocks, not the 4". The animals' shove loop never
  touches anything in that run; the wall's settle flips with frame timing
  (shove in plus a 1.5 ms delay in `animals._process` passes again), so
  something on the process side reaches the blocks' physics. Not chased
  down yet; the gate is untouched. Full suite otherwise 45/46.
- **Frame cost of the bigger country**: frame_profile on the same machine
  the same day, 11.6 fps / 24.8 ms physics / 4,411 draws before, 10.9 fps /
  26.8 ms / 4,549 after (the machine itself read about half its usual
  rate both times).
- **`playable_dig_regression` with fine ground**: the open note was stale
  and is marked resolved (see below). Fine ground is on in the test (13
  fine chunks headless), shell 52 mm against the 60 mm limit.
- **The pad is the main interface** (`pad_bindings.gd`, PROFILE_VERSION
  unchanged; new ids take their defaults over a saved profile). By
  Nintendo's printing: B empties the bucket (`dump_spoil`), Y starts and
  stops the auger (`auger_run`), X cab/follow view (`view`), L-click
  centres the cab view (`look_reset`), R-click opens the **site menu**
  (`site_menu`). The menu (`sandbox_world` `SITE_MENU`): next job, overlay,
  weather, bucket/auger swap, blocks, inspection view, ISO/SAE, save, help,
  pad setup - D-pad picks, A does it, B or R-click closes. While it is up
  `pad.menu_open` makes `value()` read nothing; the menu reads
  `menu_value()`. Tractor: D-pad up/down works the rear blade's linkage
  when the blade is on, the tray otherwise.
- **Fill gauges** (`fill_gauges.gd`, top right): a bucket icon per soil
  carrier - excavator bucket, trailer, tipper - filled to its share of rated
  volume with the % under it, heaped past 100 shown as a crown; the one in
  hand bright.
- **Grading judged on 1.35 m squares** (`grading_jobs.gd` `SQUARE_CELLS`
  3): each square's MEAN error against design decides on grade / cut /
  fill, weighted by its cells; overlay coloured by square. Tolerances and
  `COMPLETE_FRACTION` unchanged.
- **Softer ground, working blades**: `earthworks.DIG_EASE` 0.6 -> 0.45;
  `BLADE_EASE` 0.4 on `blade_push` (dozer and tractor rear blade), which
  were charged a bucket's cut price out of drive pull alone: the pull and
  work budgets go 1/0.4 as far, while the soil's force (and so the blade's
  reaction) is unchanged - scaling the force instead dropped
  rear_blade_smoke's push-back to 84 N. The dozer
  blade now cuts only while the tracks are commanded
  (`last_track_command_mps` > 0.05): braked, their "force" is the brakes
  holding the arm's reaction, and the rocking shaved the ground in front of
  a dig.
- **Boom-down governor** (`excavator_work_lab` `track_lift_m`,
  `BOOM_LIFT_START_M` 0.05 / `FULL` 0.12, playable only): once a boom-down
  press rocks the tracks, its cap eases to the boom's holding moment.
  `track_lift_m` is the spread of the four patch rays' drops, counting
  only hits on non-RigidBody colliders - counting the blade or bucket read
  0.18 m standing still, sagged the boom at spawn and dented the dig spot.
  Front-lift probe (boom pressed down, bucket planted, stick -1.6..-0.6):
  before 0.87-1.05 m rise / 43-51 deg; after 0.04-0.05 m / 2-3 deg.
- **Track end wedges** (`track_end_ramp_m` 0.22, `track_end_rise_m` 0.30,
  set only by `sandbox_excavator`): the calibrated box stays, plus a
  convex wedge at each end rising from 15 mm up its end face to 0.30 m,
  0.22 m out. Replacing the box with a hull (any hull, even near-square)
  dropped playable_dig_regression's bucketful 0.18 -> 0.14 m3. Tram probe
  over a 0.2 m lip and ruts, 16 s: box 9.09 m with 267 stalled ticks,
  wedges 10.68 m with 53.
- **Auger**: its own on/off (Space, pad Y); the bucket controls curl again.
  Rotor turns anticlockwise from above while boring (the flights are
  left-handed; it was screwing out). Bored cells are flagged
  (`earthworks.bored`): slump and fine relax send nothing into them, a
  bucket or blade cut clears the flag. Spoil leaves at `SPOIL_OUT_M` 0.75,
  clear of the hole. The flag is not saved: a reloaded site's holes slump.

## Update 2026-12-17 (8) — the MIT livestock pack: a rigged cow, and chickens

`Durham_Park_MIT_Livestock.zip` (Microsoft, MIT; `LICENSE-MIT-livestock.txt`
kept with the models) put `cow.glb`, `hen_brown.glb`, `hen_white.glb` and
`rooster.glb` in `assets/nature`. They are rigged (3ds Max bipeds) with no
clips, so `livestock_rig.gd` poses the bones by script.

- Cattle: every herd is now drawn with the rigged cow (slot `cow`, ahead of
  the Angus; the Angus, still poses and drawn cattle remain the fallbacks).
  A four-beat walk that blends into a trot with speed, the head right down
  to graze or drink (the neck bends at its base; the forelegs, which hang
  off the neck in this rig, are pinned), chewing, ear flicks, tail swish,
  and the head turned toward a machine it is watching. Posed at tiered
  rates with the clips (`_advance_clips`).
- Chickens: `poultry.gd`, made by `animals.gd`. Two flocks (a rooster and
  7 hens by the homestead, a rooster and 5 by the hay barn) in herd 0's
  paddock, kept out of `animals.herd`. They forage close together (peck
  bursts, scratching and stepping back, head snaps), the rooster leads them
  to new ground every so often and crows, a machine within ~8 m scatters
  them running with wings going and they regroup after, and in rain they
  shelter by home. Fences, gates, buildings and water are respected.
- Test: `livestock_smoke.gd` (`LIVESTOCK PASS`, in the runner): 30/30 cattle
  rigged, hooves stride and lift, head drops 0.7 m to graze, tail swishes;
  14 chickens over three minutes with no fence crossings, strays or
  buildings, mean spread 1.1 m, pecking, scratching, following, crowing;
  scattered 6 m by a machine and back to 1.0 m after.

## Update 2026-12-17 (7) — smooth engine cover, every arm service stops on release

On top of `86250bd`.

- **Cover banding.** The cel shading stepped between the shell's coarse
  vertex normals, which showed as faint vertical stripes around the plan and
  steps across the dome. `COVER_PLAN_STEPS` 48 → 96 and `COVER_DOME_STEPS`
  10 → 20; the dome now shades smoothly from the close and high rear views.
- **Stick and bucket stop on release, like the boom.**
  `_release_boom` became `_release_service`, applied to boom, stick and
  bucket (not in auger mode). A curl or crowd stalled in a cut used to finish
  its stroke on its own once it worked free, up to 0.3 rad after the lever
  was let go.
  - `playable_dig_regression`: its operator let go of curl with the bucket
    stalled half-curled and then lifted. The bucket used to finish curling
    during the lift; now it spilled to 0.10 m³ against the 0.15 gate. The
    lift now curls as it lifts (`[KEY_I, KEY_P]`), as a real operator does.
    The gates are unchanged; it carries 0.18 m³.
- **Front-lifted slew, measured.** Holding boom-down can no longer lift the
  front (the boom-down cap stalls it), so the probe (`liftprobe.gd`) holds
  the front 0.75 m up on a spring at the front track patches. The machine
  then stands on its bucket and rear patches at 15°, and the house is
  slewed for 5 s.

| Front held 15° up, full slew (drift m / yaw °) | Slewed | 3 s after release |
|---|---|---|
| Without the brake anchors or slew brake hold | 0.225 / 11.1 | 0.222 / 12.6 |
| Now | 0.007 / 0.7 | 0.062 / 0.4 |

  A constant lifting force is the wrong probe: once the front comes up
  nothing limits it, and 50–60 kN tipped the machine over by itself.

## Update 2026-12-16 (6) — slew and planted-bucket slides: brakes that hold, no run-on

Uncommitted, on top of `463a8b1`. Playable machine only: the field-trial lab
keeps its calibrated track model (both new behaviours are flags that
`sandbox_excavator._ready` turns on).

- **Braked tracks hold like friction** (`brake_anchors`,
  `BRAKE_ANCHOR_N_PER_M` 1.0e6 in `excavator_work_lab._drive_tracks`). Each
  braked patch is held to the spot where it stopped. It slides, dragging that
  spot along, only once the hold would need more than its grip (the same
  longitudinal cap and lateral budget as before; `LATERAL_GRIP_FRACTION`
  untouched). The brake had been a dashpot only, so any steady load crept it:
  a slew's 25 kN·m, reacted by a bucket on the ground, turned the tracks 7–22°.
- **Slewing keeps the travel brakes on** (`slew_holds_brakes`), even while
  an arm service is worked. Boom-down held during a slew had released them.
- **The slew stops when let go** (`sandbox_excavator`, `_slew_was_held`). On
  release, the target is set to where the slew ramp can stop, and the
  motor's speed command is cut to the house's real rate. The target had
  been up to `SLEW_MAX_LEAD` (20°) ahead, and a stalled motor was still
  asking 0.45 rad/s. Both drove the tracks round after release.
- **The boom stops when let go** (`_release_boom`). Boom-down held with the
  bucket on the ground left the target 0.37 rad below the boom, and after
  release the boom drove down to it and lifted the front. Boom only, and
  only on the lever: the stick and bucket still finish a stalled stroke,
  which `playable_dig_regression`'s load depends on (all three: 0.10 m³
  against the 0.15 gate). Scripted `_advance_target` callers
  (machine_controls, track_runaway) are untouched.

Probe (`slideprobe.gd`; track drift m / yaw °, during → 6 s after release):

| Scenario | Before | Now |
|---|---|---|
| Slew, bucket pressed down | 0.12 / 7.2 → 11.3 | 0.005 / 0.3 → 0.3 |
| Slew, boom-down held, bucket planted | 0.36 / 22.1 → 36.7 | 0.007 / 0.3 → 0.1 |
| Slew in the air | — | 0.03 / 0.1 |
| Curled press / ground drag | 0.053 / 0.05 | unchanged |
| Abuse pose (stick in, boom down) | — | 0.12 / 0.0, bucket 68 mm in |

- The front-lifted slide (1.1 m, 33°) needed the boom run-on to lift the
  front; holding boom-down alone now stalls on the boom-down cap with four
  patches down. Measured with the front held up in update (7). The anchors also act on the rear patches (scaled by
  `rear_gain`).
- The abuse-pose sink (up to 0.4 m past 60 kN) no longer reproduces: 68 mm,
  as a curled press. `OUTLINE_BEARING_N` is unchanged.
- Tests: playable_dig, boom_plant, machine_feel, machine_controls,
  unpowered_soil, slope_stability, earthwork_machine, full_bucket, coupling,
  track_runaway, machine_sound_pack, auger, work_pad_access, below_grade,
  pad_mapping, reset: all PASS. (The last five failures-then-fixes were rerun
  after the boom-only change; the rest passed on the version that released
  every service, which differs only in the stick and bucket.)

## Update 2026-12-16 (5) — cattle stay in their paddocks; gates that swing; herds

**Fences hold cattle** (countryside.gd, "what cattle cannot cross"). Every
fence piece, and every shut gate, is also a line on the ground in
`countryside.barriers`, indexed in 10 m cells. `fence_hit(from, to, radius)`
says whether a step crosses one, or ends within `radius` of one while
closing on it, and gives the way along it. `animals._move` turns a cow's
step into a slide along the fence, or stops her; held up 4 s, she thinks
again. Where nothing is drawn (the creek, the river's margin, a building),
the line is there all the same. Where a fence crosses the creek, two
"floodgate" wires are drawn (no collider; the tractor fords at z = 3).
Out past the world the river and the creek's drawn bed are not walkable.

**Fence layout, rebuilt** (`_fences`, `_paddock_line`). Each line runs
between the lines that cross it, with one gateway in the middle of each
stretch: a 7.2 m gap (`GATE_HALF_M` 3.6, was a bare 9-12 m gap) closed by
two 3.6 m gates hung on posts at its sides. Where a lane crosses a line,
the line stops at the lane's fences, so there are no gaps beside lanes. The
lanes have a gateway into the paddock on each side of every stretch, and a
pair of 3.4 m gates shut at the end. The yard's side fences (x = +/-48) now
stop at z = 52.5, so the strip between the yard and the south edge is one
paddock. The edge apron, where `rise` is 0, is fenced like everywhere else
(it was skipped as "yard", which left holes at the corners). 100 gateways,
200 gates.

**Gates swing** (`_swing_gate`, `_physics_process`). The 8 gateways a
machine can reach swing: the yard's south (farm track), east and west gates,
the z = 52.5 gate at x = -58.7, and the 4 edge gateways onto the lanes. A
gate opens when a machine (`countryside.machines`, the animals' `watch`
list, set in `sandbox_world._build_animals`) is within 12 m of the gateway,
over 1.2 s. It shuts 3 s after the last one has gone, unless a beast stands
within reach of either leaf. Each leaf is its own node (the supplied gate
model, stretched to the leaf). Its StaticBody3D collider stands where the
leaf is when it is fully shut or fully open, and is disabled while it moves,
so a gate never knocks a machine. The edge gateways' gates were always open
before; now they open into the world as a machine comes. Gates out in the
ring stay shut. Lane gates have colliders, so nothing drives off a lane.

**Paddocks** (animals.HERDS). The old rectangles crossed the world's edge
fence, the lanes and the river, so cattle walked through them. Now there is
one per fenced paddock: 0 the south strip (Angus, 9), 1 the creek strip
east of the yard (Hereford, 8), 2 outside the south-west corner (Murray
Grey, 7), 3 out west, north of the west lane (Angus, 6). The rectangle is
still the herd's home range and clamps where they go. With a gate open,
that is what keeps cattle out of the yard.

**Herds** (`animals._herd_think`, `_choose_cattle`, `_follow_point`). Each
herd has a mode: graze, move, drink, drinking or huddle. Grazing, none
strays beyond 12 m of the herd's middle. After 45-110 s the lead cow walks
12-30 m to fresh grass. The rest follow, each 2.6 m behind the nearest one
further along, a little to one side, and step out to catch up. When thirsty
the herd goes down to the creek together, each to its own place along the
bank, and leaves when they have all drunk. In rain it bunches up, tails to
the weather. A herd change reaches the lead cow first and the rest over the
next few seconds.

**Tests.** New `cattle_smoke` (in the runner, `CATTLE PASS`), which checks
four things:
1. Each herd's paddock is sealed: a 0.5 m flood fill from the herd never
   gets out.
2. A cow walked straight at the yard's south rail, the shut farm-track gate
   and the wire at z = 96.5, with her home range removed, stops at 53.1,
   53.1 and 95.7.
3. The gate opens fully for the tractor and lets a cow through. It stays
   open while a cow stands in its swing, and shuts once she and the tractor
   have gone.
4. Seven minutes of herds: no fence crossed, none out of its paddock, they
   follow, the creek herd drinks 8 of 8 together, and the mean spread is
   4.3 m (worst 7.1). `countryside_smoke` and `water_smoke` still pass:
   - countryside_smoke: wall stop 51.28, through the gate to 65.0;
   - water_smoke: no cattle in the yard, the cow moves 13.3 m off.

Run against HEAD's `sandbox_excavator.gd`/`excavator_work_lab.gd`: the
working tree's in-progress excavator edits did not compile at the time
(`_release_boom()` missing).

## Update 2026-12-16 (4) — engine cover to the concept art, machine self-contact

The slide fix and the first cover shell are in `b728e58`. The cover was then reshaped to the concept art.

### Engine cover
- The model's rear engine cover is a lumpy pillow: its top runs from 1.16 to
  1.32 m and its sides from 0.96 to 1.12 m (housing frame). Two fixes were
  tried and dropped: re-creasing the normals (the lumps showed as facets) and
  pulling the vertices onto a clean form (the triangulation and the baked
  paint still carried the lumps).
- `rigged_machine_art._build_engine_cover` replaces it with a chamfered
  hemisphere, after the concept sheet's rear and top views.
  `_strip_old_cover` removes every housing triangle wholly behind x −0.48 and
  above the counterweight, including the model's flat louvres. A clean shell,
  `Engine_Cover_Shell`, a child of `Upper_Housing`, is built in their place:
  - Plan: a D. The tail is a superellipse (n 2.5, 0.89 m deep) across the
    full ±1.12 width, with its flanks on the counterweight's own outline.
  - Section: upright walls to 0.646 m, then a quarter-ellipse dome 0.40 m
    in and up to a flat top at 1.059 m. This is 25% lower than the first
    dome, which ran 0.365–1.29.
  - Grilles: each rear quarter (48–76° off the tail axis) has a recessed
    grille with a dark backing (the model's vent material), painted
    linings and five slats.
  - The dome stops at 68° (`COVER_DOME_TURN`), so it meets the flat top on
    a definite crease all round: the "chamfered hemisphere".
  - Top grille: a dark panel with seven slats sits on the top's left side
    (`COVER_TOP_GRILLE`), clear of the exhaust, as in the concept's top view.
  - Paint: `_cover_paint` is a plain material in the cover's own orange,
    read from its texture at the old top panel. The machine finish only
    weathers plain materials (mottle, grime, mud spatter), so the shell now
    wears like the rest of the machine, as in the concept. Using the
    textured paint had left it clean.
- `_move_rear_decal` scales the rear KUBOTA lettering to 75%, centres it at
  0.505 m on the upright wall, and lays it 4 mm proud of the tail. The KX080-3 lettering on
  the counterweight is not touched.
- The black `Hydraulic_Valve_Bank_Moulded_Cover` on the right ran back into
  the old, taller cover, and stood above the lowered dome.
  `_tuck_valve_cover` draws it down by one factor that depends only on x. It
  is full height at x −0.10 and eases (smoothstep) to meet the dome's own
  height at the shell's front, minus 15 mm. Behind the front it is capped
  just under the dome.
  - A per-vertex squash was tried first. It broke the black cover into
    spikes where the dome curves down at the side.
  - The old housing under the black cover is flattened to the black cover's
    foot. Drawn down by the same amount, it lay against the black and showed
    through in orange tongues.
- `_strip_old_cover` also presses every leftover housing vertex behind
  x −0.25 down under the dome's surface (`_cover_height_at`). Triangles
  reaching forward from inside the shell otherwise rose out through the dome.
- `_raise_exhaust` lifts `Exhaust_Stack` to stand 0.18 m clear of the dome.
  Inside the old, taller cover only its cap showed.
- `Counterweight_Bumper` is re-shaded with 30° creases (`_crease`), and the
  shell uses the same creasing. Its normals were checked corner by corner
  against the originals: all 7176 (housing) and 390 (counterweight) agree in
  sign.

### Machine self-contact (the slide)
- `sandbox_excavator._exclude_self_contact`: the machine's bodies no longer
  collide with each other through Jolt. The only pairs kept are bucket↔blade
  and stick↔blade. Contacts between the arm, boom, upper and undercarriage
  leaked a net push into the chassis through Jolt's position correction.
- The bucket-on-blade contact was also replaced once, by a scripted
  equal-and-opposite force pair. That twisted the upper against the
  undercarriage about the slew, and was taken back out.
- Measured with a parked probe (drift m / yaw °, "after" = 3 s with no
  input):

| Scenario | Before | Scripted blade stop | Now |
|---|---|---|---|
| Bucket curled hard onto the blade | 0.104 / −3.6 | 0.204 / 9.4 | 0.053 / 0.02 |
| Boom-down drag along the ground | 0.308 after, peak 0.72 m/s | 0.056 | 0.051, peak 0.24 m/s |
| Tucked onto the blade | 0.052 | 0.097 | 0.052 |
| Tucked, blade down | 0.092 | 0.104 | 0.092 |
| Slew with the bucket pressed down | 7.2° → 11.3° after | — | unchanged |

- Fixed in update (6). Was: slewing with the bucket pressed into the ground still turns the
  tracks about 7°, and they carry on to about 11° after the lever is let go.
  That is the slew reaction against the tracks' small sideways grip
  (`LATERAL_GRIP_FRACTION` 0.18, which must not be raised; see its comment).
- Tried and dropped:
  - A ground grip on the bucket's bearing points (60 and 12 kN·s/m, only with
    all four track patches down and only when not cutting). It stopped the
    curled-press slide but made the slew run on to 17–19°.
  - A grip only while leaning on the bucket. It changed nothing in the
    curled press and made the ground drag worse (0.056 → 0.785).

Tests after these changes, run one at a time, 18 of 18 PASS: rigged_model,
machine_visual, detailed_skin, detailed_cab, playable_dig, boom_plant,
machine_feel, machine_controls, unpowered_soil, slope_stability,
earthwork_machine, full_bucket, coupling, track_runaway, machine_sound_pack,
auger, work_pad_access, below_grade. The full suite was not re-run.


## Update 2026-12-16 (3) — V17N excavator, lower arm torques, solid bucket, softer ground, sound pack

All uncommitted on top of `fd7e755`, together with update (2) below.

### V17N KX080-3 model
- `assets/engineered/kx080_3_machine.glb` is now `KX080-3_V17N_Bearing.glb`
  (SHA256 `794d1055…bb363`, byte-for-byte). Same hierarchy and pin names as
  V15D; boom 2.337 m and stick 1.614 m are unchanged. The king post moved
  140 mm forward and the boom foot 180 mm. `sandbox_excavator._fit_v17n_geometry`
  holds the measured pins, boxes and masses. The upper's CoM is at z +0.76.
- The model has its own cab interior, glass, mirrors, beacon, wiper, handle
  and work lights, so `_add_cab_fittings` is no longer called. The seated eye
  is now (−0.67, 1.90, −0.18). Hoses were removed in the model on purpose.
- The fitted 1.05 m bucket (`BUCKET_FIT`) is still used, not the model's own.
- `machine_finish._keeps_clean`: any transparent material, or one named
  glass/glazing/lens, gets no mud or outline pass. V17N's glass had been
  made opaque and muddy.
- `rigged_machine_art._running_axis`: a ram is aimed along its mesh's own
  long axis. V17N's swing ram is modelled along Z, and aiming its X turned it
  90° off its pins.
- The V17N textures are extracted next to the GLB as
  `kx080_3_machine_*.png`. Rollbacks are in the session scratchpad only:
  the V15D GLB plus its textures, and the original model.

### Arm torques (reduced)
Each cap is relief (29.4 MPa) × ram area × lever about its pin. Levers come
from the model's pins at neutral. Bores are ASSUMED, not OEM: boom 115 mm
with a 75 mm rod, arm 100 mm, bucket 85 mm.

| Service | Was (kN·m) | Now (kN·m) |
|---|---|---|
| Boom up | 100 | 87.3 |
| Boom down (rod side) | 74 | 50.2 |
| Arm | 58 | 44.8 |
| Bucket | 27.9 | 26.4 |

- `cylinder_moments` now feeds `hydraulic_model.allocate` as well. It takes an
  optional moments dictionary; the lab passes none and is unchanged.
- Boom-down on V17N is knife-edge in boom_plant_smoke: 55.5 held flat in one
  run and 55.0 ran to the boom stop in the next. 50 holds with margin.

### The bucket no longer sinks into solid ground
- The bucket is excluded from the terrain collider so the teeth can cut.
  The guard used to hold only nine points on the bottom arc. A curled
  bucket pressed down went 442 mm into untouched ground, and dragged back
  650 mm, without moving any soil.
- `sandbox_world._read_bucket_outline` takes the fitted bucket's side
  profile (a convex hull of its vertices), leaving out the teeth and the
  mouth. `_guard_bucket_shell` bears on it at the side plates and centre,
  but only where a face points down into the ground.
- Only the deepest outline point per station bears. All three together
  carry at most `OUTLINE_BEARING_N` (60 kN), and past that the ground gives.
  Uncapped, a bucket tucked under the front was squeezed against the dozer
  blade, and Jolt threw the machine 1.7 m.
- Measured: a curled press now goes 12–22 mm in, and the machine stands on
  its bucket. The abuse pose (stick fully in, boom down, the front settling
  onto the bucket) still sinks up to ~0.4 m once that load passes 60 kN.

### Softer ground
- `earthworks.DIG_EASE = 0.6` scales cut resistance for topsoil, clay and
  gravel in `propose_cut`, so the bucket, dozer blade and rear blade all
  soften alike. Rock stays at full strength, as the refusal floor.

### Machine audio: Durham Park Machine Audio v1
- 80 OGG clips plus manifest are in `assets/audio/machine/`. The WAVs and
  `generator.py` were not brought in.
- `machine_sound_pack.gd` is the mixer. Loop layers get a target gain and
  pitch each tick and are smoothed (90 ms). A player runs only while its
  layer is audible. One-shots pick among numbered variants. Group gains
  follow the pack README.
- `sandbox_world._update_pack_voices` maps the sounds:
  - Engine: equal-power crossfade of the idle/low/mid/high bands at the
    manifest rpms, with pitch clamped to 0.90–1.12. The load band follows
    hydraulic power for the excavator, and throttle or blade force for the
    tractor. Key and engine start play at load-in.
  - Auto-idle: steps play throttle up/down.
  - Hydraulics: each service plays its own loop by command and direction
    (boom raise/lower, stick in/out, bucket curl/dump, slew). Blade and
    offset play from their target movement. Relief plays only while a
    worked service is at ≥ 93 % of relief, then the release hiss.
  - Tracks: running gear, a pivot scrub, and one ground surface (grass
    crossfaded against gravel or mud, from the ground kind and wetness).
    A clunk plays as the tracks take up, and the reverse alarm sounds while
    tracking backwards.
  - Bucket: soil or rock scrape by cut rate. The ground contact (or rock
    hit) one-shot comes from the guard's bearing force. Dump sounds are
    chosen by material (gravel / clay→mud / soil), and an empty-bucket shake
    plays at the dump stop.
  - Auger: aux motor while it spins, boring while in soil, spoil release,
    and quick-hitch on mount/unmount.
  - Tractor: HST forward/reverse (exclusive), with the gear selector on a
    change of direction. Tyre roll plus surface. Trailer rattle while towing,
    less when loaded. Hitch pin on any couple or uncouple. Tipper
    lift/lower, tip start/end and load slide. Rear-blade lift/lower, release
    and ground contact.
- Not used, because the game has nothing for them yet: horn, engine stop,
  PTO and mower, mowing grass, parking brake, warning beep.
- `machine_audio.gd` (the synthesiser) stays as the fallback if the pack is
  missing. `machine_audio_smoke` still tests it.

### Tests
- New: `machine_sound_pack_smoke` (in RUN_INTEGRATION_TESTS.ps1).
- Changed by design, with comments:
  - `detailed_cab_smoke` uses the V17N cab group.
  - `machine_visual_smoke` checks aim along each ram's own axis.
  - `auger_tool` applies no push to the machine while a test overrides its
    tip. auger_smoke had rolled the excavator over at 88°.
- Passing on this state:
  - boom_plant, playable_dig_regression (shell 52 mm, carried 0.195 m³),
    auger, machine_visual, machine_feel and machine_controls.
  - earthwork_machine, full_bucket, below_grade, work_pad_access and
    detailed_cab.
  - The 23-test machine and soil set: earthworks, material_mechanics,
    rear_blade, tipper, trailer_load, block_traction, unpowered_soil,
    slope_stability, rigged_model, detailed_skin, coupling and sandbox_hook.
- Full suite (44 tests) on this state: 42 passed first time. site_fx_smoke
  read `rpm` from the new voice, so the mixer now exposes `rpm` and
  `engine_load`; it passed after that. block_kit_smoke settled its starting
  wall with 3 interlocks instead of 4 once, and passed unchanged on re-run:
  treat it as intermittent.

## Update 2026-12-16 (2) — V15D excavator, rearward CoG, far-field sleep

Everything here is UNCOMMITTED on top of `fd7e755`, along with the fine
ground work below. The full suite has NOT been run end to end since these
changes; the tests listed were run one by one.

### The V15D KX080-3 model

- `assets/engineered/kx080_3_machine.glb` is the V15D-R1 model from
  `KX080-3_Final_Landworks_Handover`. The old model is not in the repo.
- Its unused animation was stripped from the GLB: Godot's glTF parser
  logged `ERROR: ... decode_as_quaternions` for it on every import (its
  rotation tracks are VEC3), which fails the integration script's import
  step. The import is now clean.
- New geometry (`sandbox_excavator._fit_v15d_geometry`): boom 2.337 m
  (was 3.6), arm 1.614 m (was 1.75), king post, boom foot, blade pin and
  blade edge moved to the model's pins, track loop 0.335 m up on a 0.256 m
  radius.
- The lab rigs (`excavator_work_lab`, `physical_excavator_lab`) keep their
  own constants; the geometry is now per-instance vars the sandbox sets
  before `_build_machine`.
- **Bucket: the old 1.05 m fitted GP bucket is kept** (user's choice over the
  model's 0.574 m one). The model's bucket meshes are hidden; capacity stays
  1.15 m3 in `earthworks.MAX_BUCKET_M3` and `BUCKET_CAPACITY_M3`.
- The added counterweight shoulder and boom/arm hoses are no longer fitted:
  the V15D model has its own, and they doubled up.
- **Centre of gravity moved rearward.** Boom 430 kg, arm 370 kg, bucket
  300 kg; the 250 kg the shorter front shed went into the counterweight, so
  the machine is still 8,760 kg. The upper's centre of mass is set 0.62 m
  behind the slew. Measured whole-machine CoG: 3 cm ahead of the slew at
  rest (was about 0.6 m ahead), 7 cm at full reach.
- Boom build pose 0.30 rad (lab 0.24): at 0.24 the shorter boom built the
  bucket shell 8 cm into the ground.

Tests changed by design, each with a comment saying why:
- `rigged_model_smoke`: V15D pin spacing; tooth is the fitted bucket's.
- `detailed_skin_smoke`: the arm's clevis head covers the last 0.36 m of
  the boom, so the boom's own steel stops short of the arm pin.
- `machine_controls_smoke`: the pin sweep anchored on the joint NODE, which
  stays at the build pose; on this geometry that is 0.23 m off the real pin
  and read as a 172 mm "gap". Now anchored on the pin. Gates unchanged.
- `playable_dig_regression`: crowd 150 ticks (was 240, which jammed the
  bucket on the dozer blade with the shorter front) and lift 360 (was 180).
  Gates unchanged.

**Resolved since** (see "Resolved: `playable_dig_regression` with fine
ground on"): at the time it failed its shell gate, 98 mm against 60. It now
passes at 52 mm, gate unchanged.

### Far-field sleep (`sandbox_world._far_sleep`, `block_yard.gd`)

Profiled first. Bodies far from the machines were already mostly asleep
(7 of 100 far blocks awake), so freezing them would have saved about 2% of
a frame - and freezing props was dangerous (a frozen body jointed to or
touching something live sent physics to 4.6 s a frame). The cost was the
per-tick SCRIPT work on them.

- Beyond 30 m from both machines a prop or block may sleep and is put to
  sleep once still; inside 22 m props go back to never sleeping, as before
  (they stay awake near machines because Jolt does not wake a body when the
  terrain under it is cut).
- The block yard re-files only awake blocks in its index (full rebuild every
  60 ticks or when the block set changes), skips break checks on sleeping
  blocks, and does not repeat a placement search for a block that has
  already had one while asleep.
- Block yard per tick: 1.89 ms → 0.39 ms (index 0.35 → 0.15, breaks 0.39 →
  0.05, placement 1.07 → 0.10). The sleep pass itself costs 0.04 ms.
- Passed after the change: coupling, reset, unpowered_soil, sandbox_hook,
  block_kit, block_traction, trailer_load, block_yard_stock, tipper,
  chain_limit.

**Measurement caveat:** profiled on battery. The whole frame read 137 ms
(7.3 fps) against 39 ms on mains before, with untouched sections 2-3x
slower too, so absolute numbers from this session are not comparable.
Re-measure on mains; the new 70 MB model (157 materials, 150 textures)
may also cost GPU time and has not been A/B'd.

## Update 2026-12-16 — fine ground near working machines; frame rate

### Fine ground (`earthworks.gd`, "fine ground" section)

- Within `FINE_RADIUS_M` (12 m) of a machine working ground, the ground is
  0.15 m. That means the excavator always, and the tractor for 3 s after its
  rear blade cut or a tray it pulls tipped (`sandbox_world.gd`,
  `set_fine_focus`). Everywhere else it is the 0.45 m grid.
- **The ledger is unchanged.** Every 0.45 m cell still owns one conserved
  `MaterialBatch` and one height. The fine layer is `fine_detail`, one offset
  per 0.15 m point on a 937 × 937 grid, so each cell owns 3 × 3 points.
- **Cuts** (`commit_cut`, `press_surface`, `displace_surface_sweep`,
  `deform_track_sweep`):
  - Each op sets `_tool` (a swept segment with reach and tooth level, or the
    two track footprints).
  - `_fine_imprint` puts a cell's lowered volume on its points by how far
    each stands above the tooth inside the reach, never below the tooth.
  - The surrounding 25 points are held still through a fixed weight table,
    `_fine_weights`. A cut changes only what it cut, and a rim never heaves.
- **Deposits** leave offsets alone and follow the coarse surface, which
  gives soft spoil.
- **`propose_cut`** in fine cells uses the fine penetration
  (`_fine_penetration`). A groove already cut to the tooth has nothing left
  to give.
- **Fine slump** (`_fine_slump`, every 0.12 s, budget 80 cells):
  - Each material's steepest face at 0.15 m is set in `FINE_STEEPEST`: clay
    2.7, topsoil 1.6, gravel 0.9, loose spoil 0.75 (rise over run).
  - Settling across a cell boundary moves the real volume between the two
    batches (`_fine_ledger_move`, split/absorb, with the fine shape held via
    `_fine_holding`).
  - Two earlier versions spread the change over the cell instead. Both
    pushed the far side of a slumping rim up into spikes and fins. Do not
    go back to that.
- **Drawing**:
  - Per fine chunk (same 20-cell chunks), one shared flat grid mesh is lifted
    by an R32F height texture in a vertex shader.
  - The shader is the ground shader with its vertex stage swapped
    (`_make_fine_shader`), so the look cannot drift.
  - The coarse chunk keeps its blades and shelves and stops drawing ground
    there. Chunk-edge points next to coarse ground are forced to the coarse
    surface (`_fine_open`), so there are no cracks.
- **Collision**:
  - Each fine chunk is a `HeightMapShape3D` added as a **shape on the
    existing `MutableSoilCollider` body**.
  - It has to be that body: the bucket's collision exception and the track
    grip check both identify the ground by that body. A separate body
    stopped all digging.
  - The coarse collider is sunk 4 m (`FINE_SINK_M`) under cells that are fine
    on every side.
  - The sink is uploaded with the regular 0.18 s terrain pass (the full
    upload is 3.6 ms).
- **Letting go** (`_fine_deactivate`):
  - A chunk goes coarse 10 s after the last working machine leaves
    (`FINE_LINGER_S`).
  - Its fine mesh and collider stay in `_fine_retiring` until the coarse
    chunk is rebuilt and the coarse collider raised, so no frame lacks ground.
  - Offsets are kept, so the worked shape is back when a machine returns.
- **Ticks, not frames**: the fine colliders are refreshed at the end of
  every earthworks physics tick. The height textures are still uploaded on
  the drawn frame. Refreshing on the drawn frame made the machine's
  ground lag by a frame-rate-dependent number of ticks, and test results
  varied between identical runs.
- **Ruts** (`deform_track_sweep`): a coarse cell sinks whole by the rut
  depth. A fine cell gives up only the share of its points under the
  shoes (`_fine_cover`), so fine ruts are no deeper than the rut model
  says.
- **Shell press and smear** (`press_surface`, `displace_surface_sweep`):
  in fine ground everything under the tool's own footprint gives way
  alike. Their reference point is not the lowest steel, so it is no floor.
- **Saves**: `site_memory.gd` FORMAT 3 stores offsets of worked cells as
  signed bytes of 2 cm (`fine_snapshot` / `restore_fine`). Format 2 saves are
  refused, so the site starts fresh.
- **Cost**:
  - Bringing a chunk in costs about 6.7 ms, at most one per 0.1 s, nearest
    first. Letting one go costs 0.7 ms.
  - While digging, the per-tick fine collider refresh is 0.37 ms (1.2 ms
    p95). The drawn-frame texture upload is 0.02 ms.
  - About 13 chunks are fine around one machine.
- **Test**: `fine_ground_smoke.gd` (FINE_GROUND PASS). It checks:
  - which chunks go fine;
  - an edge inside one cell (0.70 m on the cut line against 0.999 m on the
    row beside it, with the tooth at 0.70);
  - no heave above the bank;
  - fine points average to the ledger;
  - mass;
  - collider equals drawn ground;
  - coarsen after the linger, then restore;
  - save round trip.
- The scripted dig in `frame_profile.gd` does not actually cut, with or
  without fine ground (Dug 0 L). It measures a pressed bucket, not a cutting
  one.

### Resolved: `playable_dig_regression` with fine ground on

Checked 2026-12-17: it passes. `80e6b96` (2026-12-10) measures the shell
against the ground as drawn (`surface_height_mesh`), not the 0.45 m column
staircase, and the gate's recorded peaks were crossings of that staircase's
risers. Fine ground is on in the test (13 fine chunks round the excavator,
headless); shell 52 mm against the unchanged 60 mm limit, every run
2026-12-16/17. The history below is kept for the attempts.


- With fine ground on, the shell is buried 71 mm on the curl, against the
  gate's 60 mm limit. It is 49.8 mm with fine ground off, so the gate
  passes without fine ground. The gate is not relaxed.
- During the curl the machine levers on the bucket (its front lifts 4-7
  cm), and **no cut is happening** at the peak. The coarse grid averaged
  the face ahead of the bucket away. On the sharp fine face, a levering
  machine's lean bears on one corner point of the shell guard
  (`row -0.68, x -0.45`) and sinks it.
- Tried, none passed:

  | Attempt | Result |
  |---|---|
  | Lifting the tooth floor on the imprint | No change |
  | Fine slump off | No change |
  | Side plates pushing soil to a berm | 76 mm; the berm raises the interpolated surface under the bucket |
  | Cutting to the lowest front steel | No effect, because no cut is happening |
  | Tapered tooth edge | 93 mm, and the trench edge is lost |
  | Five-point guard at 3/5 stiffness | 83 mm |

### Frame rate (this laptop: i7-1355U, Iris Xe, 1600 × 900)

| Digging (`frame_profile.gd`) | Before this phase | Now |
|---|---|---|
| Wall frame | 57.7 ms (17.3 fps) | 39.0 ms (25.6 fps), p5 17.8 fps |
| Triangles | 49.1 M | 5.3 M |
| Draw calls | 11,443 | about 2,600 |
| GPU | – | 30 ms |
| Render CPU | – | 10 ms |
| Physics per frame | – | 17 ms (about 3.4 ms a tick) |

**30 fps is not reached while digging on this machine.** Run-to-run spread
is about ±10% (the CPU throttles).

What changed:
- `model_library.gd`:
  - placements tiled 64 m;
  - LODs generated, with leaf cards never simplified;
  - canopy copies baked into the leaf surface;
  - surfaces differing only by flat colour merged into one vertex-coloured
    surface (`_merged_flat`).
- `countryside.gd`:
  - far gums `lod_bias` 0.25;
  - homesteads baked per material (about 1,800 nodes down to 102);
  - **half the trees** at the user's request, foliage kept dense (gums 472
    down to 242). `countryside_smoke` tree floor 600 → 300, by design.
- `rigged_machine_art.gd`: track shoes drawn as one MultiMesh per side.
- `animals.gd`: cattle skeletons posed by hand at a distance-tiered rate.
  This took about 9 ms down to under 1.
- Sun: 2 shadow splits, 70 m.
- Ground blades are their own instance per chunk, not drawn past 60 m
  (`GRASS_VISIBLE_M`).
- Block lifting inserts and eyes: not drawn past 35 m, no shadow.
- `sandbox_excavator.update_strap`: only loads that could be nearest get
  their points transformed (0.26 → 0.15 ms a tick).
- Sleeping props are skipped in ground drag (0.30 → 0.09 ms a tick).
  Asleep means zero velocity, so it was a no-op anyway.
- `frame_profile.gd` now also reports `gpu frame` and `render cpu`.

Tried and not kept:

| Change | Result |
|---|---|
| One shadow split | Saved about 3 ms; excavator shadow visibly blocky |
| Physics on its own thread | Slower |
| 3D at 70% resolution | GPU −5 ms, wall only −2 ms (CPU-bound) |
| Fewer far canopy copies | Not where the cost was |

Where the rest is:
- Each 120 Hz tick costs about 3.8 ms. Of that, 1.7 ms is
  `sandbox_world._physics_process`: block yard 0.6, track soil 0.4, cut 0.2,
  strap 0.15. Earthworks is 0.45 and water 0.37.
- Render submission is 10 ms.
- The block yard's per-tick bookkeeping is the next pure-optimisation target.
  It is gameplay-critical; any change needs the block tests watched.

## Update 2026-12-15 (5) — denser gums, excavator export

- **Gums** (`assets/nature/models.json` "gum"): darker leaf grade `#4f7834`,
  bark `#a39a8a`. The canopy is thickened with turned, shrunk copies of the
  leaf surfaces (`canopy`: 2 copies on the full model, `lod_copies` 4 on the
  far LOD, whose own crown is thin). `model_library.gd` applies it.
- The drawn jacaranda and wattle shrubs are gone; those spots are now gums
  (`countryside.gd`). The fog density is 0.0005, down from 0.0011, so the
  middle-distance timber stays green; the backdrop draws the blue ranges.
- **Excavator export**: `tools/export_excavator.gd` writes
  `exports/kx080_excavator/`. That is `parameters.json` (bodies, shapes,
  joints, controller hinges, every constant and variable of the script
  chain, the rig binding and the source GLB's node tree) plus
  `kx080_as_built.glb`. The folder also has copies of the source GLBs and a
  README covering frames, units, the control path and which tests gate each
  parameter. `exports/.gdignore` stops Godot importing it. Rerun the tool
  after any machine change.
- Still open: with the bucket planted and the front lifted, the machine
  slides about 1.1 m (33° of yaw with slew held). The cause is the track
  contact forces.

## Update 2026-12-15 (4) — water against things, the fenced edge, tones, props, the auger

**Water banks up against what stands in it** (water.gd, "things in the
way"). Blocks, crates, the new logs, rocks and culverts (`water.loose` is
the world's `props`, read as it grows), and the buildings, tanks and trunks
in the world (`add_obstacle`) stand on the bed wherever they cover half a
0.9 m cell, raising it to their top. Water coming at one stops, banks up
and finds its way round or over; water a block is set down in stands on it
and runs off, so nothing is made or lost. Anything under 0.35 m across - a
post, a wire, a culvert's wall - lets water by, so a culvert laid in the
creek carries it through its bore. Where water strikes one the surface is
drawn heaped by the velocity head (v^2/2g, doubled) and frothed. Rain is
routed on the soil itself, so gaps between blocks are not holes.
water_smoke 1b: a wall across the creek banks it up 0.24 m in two minutes
(the creek's 0.6 m3/s filling the reach behind it), nothing past it, the
books balanced, and it drains back when lifted.

**The world's edge is fenced** (countryside.gd, "the world's edge"):
post-and-rail, solid, 0.8 m in from the edge, with four gateways (south on
the farm track, west and east on the yard's gate line, north) whose gates
stand open. Out of each runs a lane: real ground (a trimesh collider on the
country's own surface) 6.8 m wide, fenced both sides, gravelled with the
pack's clay-gravel tile, out to 90 m or the river, a shut gate at its end.

**Tones graded to the painted backdrop.** The panorama's pastures sample
at #7e7544-#a18b42; the meadow was lime. meadow_sun/cool, the paddock
palette and the river flats moved to golden-olive; saturation 1.16 -> 1.02,
contrast 1.12 -> 1.06. The ground pack's kikuyu tile is in the grass and
its clay-gravel tile in bare soil, as light and shade only (2 m mirrored
repeats, faded out past 25-70 m); `ground_textures.gd` loads the PNGs at
run time (halved to 627 px). The two overlays (sparse kikuyu, dry grass)
are copied in but not yet placed.

**Working props** (assets/working): three gum logs, four river rocks and
two socketed culverts loose on the creek's west bank upstream, liftable
like any prop, collision as the pack gives it (capsule, ball, sixteen
wedges round an open bore). The rollover tipper is parked beside the shed
as a solid prop; it is not the working trailer (see below).

**The post-hole auger** (auger_tool.gd, assets/auger). M swaps it with the
bucket: the bucket curls in and is hidden, untouched; the auger hangs plumb
from the bucket pin. The bucket service spins it (curl digs, dump
reverses). Turning, it bores at its flight pitch times its speed (~0.26
m/s at 55 rpm) to 1.8 m; the columns within 0.33 m of its axis come down to
the pilot. Spoil rides the flights (0.1 m3), any more spills at the collar,
and spun clear of the hole the flights fling it as a ring 0.5-1.1 m out:
the hole's volume is the ring's. Pushed past what it has bored, or not
turning, the ground pushes back on the stick (600 kN/m, capped 60 kN).
auger_smoke checks all of it, and that lowering it on the boom bores.

**The rollover tipper is a second working trailer** (rollover_trailer.gd).
It parks beside the shed on its jockey stand; reverse the tractor's ball
under its ring and it couples like the farm trailer (the hitch takes
whichever ring is nearest). N/B then work the trailer on the ball: this
one's bin, hung in its bearings 1.18 m up, rolls rearward to 90 degrees and
empties out of its open top over the angled face (from 57 degrees, 0.3
m3/s). It shares the farm trailer's running gear - work_trailer.gd now
takes its track, axle, hitch, tip limit and spring from vars, defaults
unchanged - and has its own soil container (1.1 m3), load drawn in the bin,
and HUD line. The farm trailer is unchanged. tipper_smoke: parks, couples,
tows 10.6 m, holds 0.695 of 0.7 m3 poured in, rolls to 90.1 degrees, empties
behind, mass drift 0 kg, comes back down.

The auger bores through the soil ledger (columns split into a store the
ledger counts) and flings its spoil as loose soil, which bulks ~12%.

**Excavator tramming** is 1.25 m/s (4.5 km/h) at full lever, capped 1.39
m/s (5 km/h), was 0.70/0.80 - about the KX080's high range.

**Drawn props removed.** The kangaroo herds are gone (animals.gd HERDS;
water_smoke now wants none). The drawn weatherboard barn and the yard's
survey stakes (art_scene.gd) are gone. The drawn hay barns are the supplied
shed precinct now (hay_barn calls shed_precinct first, as iron_shed does),
the drawn rain tanks are the supplied rain_tank, and the drawn granite
outcrops are gone (countryside_smoke wants none, and 7+ supplied sheds).
The homesteads stay drawn: no house model has been supplied.

**Graded further toward the painted backdrop.** Meadow cool/sun
(0.24,0.32,0.13)/(0.66,0.59,0.26) with the green dominant; grass blades
green with one in three straw-gold; paddocks green-gold rather than pale
straw (#7c8a3c..#b3a14e). model_library takes a per-slot colour grade from
models.json ("grade": material-name-part -> multiplier); the gums' leaves are
graded to the painting's dark olive (#6f8a52) and their bark toned down.

**Fix: a gum log fell through the ground** over and over. Logs 1.1 m apart
at different yaws crossed each other at spawn, and the solver pushed one
down through the heightfield. They now lie parallel, 0.65 m apart.

**Running Angus** (assets/nature/angus_animated.glb, the Running Angus
pack's 23-bone heifer with Idle/Walk/Run/Graze/Alert). A rigged file whose
name has "animat" in it is used alone; the standing/grazing poses stay as
the fallback. Clips loop, are chosen by speed and state (watch -> Alert),
and are played at ground speed / the clip's own pace (models.json
walk_mps 0.66, run_mps 2.35, scaled by the fitted size).

## Update 2026-12-15 (3) — the supplied model packs, painted distance, F12 gone

**Three model packs are in** (`landworks/assets/nature/`, see its README):
Farm Assets V2 (Angus heifer standing and grazing, river gums mature and
young with distance meshes, wire span, strainer, end post, gate), the Shed
Precinct (open-front shed, rain tank, firewood, trough, grass tuft) and the
Riverbank kit (reeds, rushes, pebbles, cobbles, driftwood, gum roots, leaf
litter). Loaded at run time by `model_library.gd`; nothing is imported.
- Cattle: the poses have no rig. An animal shows the grazing mesh head-down
  (grazing or drinking, standing still), the standing one otherwise, and
  walks with a whole-body bob and roll (`animals._pose_still_model`).
- Gums: 63k triangles each, so they go in 40 m patches, each drawing the
  full tree to 55 m and the pack's 6.5k distance mesh beyond.
- Fences: each 3 m wire bay is one span model stretched to it and sheared to
  the ground; a strainer closes each unbroken run; the yard's post-and-rail
  keeps its drawn rails on the pack's end posts; gates hinge on the model's
  origin. Solid boxes are unchanged.
- Sheds: `iron_shed()` builds the precinct layout instead when `shed.glb`
  is there. It is solid as the pack makes it - back and end walls, bay
  posts, tank, wood, trough - so the bays can now be driven into.
- Banks: reeds take the drawn reeds' places; stones, rushes and driftwood
  gather about them; root fans and litter under the gums on the banks.
  Visual only.

**The distance is the painted panorama again**, as before the countryside
work: no 3D timbered ranges (the 2600 far trees are gone) and no grading in
the sky shader. The modelled country sinks under the backdrop skirt from
140 to 215 m out, below the painted horizon; trees stop at 140 m.
countryside_smoke's counts follow: trees >= 600 (746 now) and fences by
length (>= 3000 m; 4265) since models stand in for the drawn parts.

**F12 to the old yard is gone** from the game, its hint and the docs.
`test_yard.tscn` itself stays: the labs still go to it.

**Two physics follow-ups to (2).** The bucket's 0.75 ground grip now acts
only while the machine leans on it (fewer than 4 track contacts): always on,
it held the bucket in the soil through a curl and buried the shell 205 mm
(playable_dig_regression allows 60). And the fast pour (1.6 s) runs only
once the bucket is rolled well over (opening 0.70-0.95 down); barely tipped,
through a curl, it pours at the old 0.115 m3/s, or each new bite poured
straight back out under the shell (170 mm). Dig 46 mm; a full bucket still
empties into the tray in about a second. The drawbar measured 0.14-0.18
on the snapshot with the always-on grip, 0.24-0.25 now.

## Update 2026-12-15 (2) — loads, the front-lift slide, model slots, light

**The trailer did hold its load; it did not look like it.** A full bucket
tipped over the tray landed 0.82 of 0.98 m3 in it and none on the ground. The
load was drawn as a flat slab with every normal pointing up (no shading - it
read as the floor) and in the near-white "gravel" tint, because
`container_kind` only answers clay or gravel. Now: `container_display_kind`
reports the layer most of the load was cut from, and the tray and bucket
loads are heaps (`_tray_heap_mesh`, `_heap_mesh`) - a cone at its angle of
repose that widens to the boards and stands proud when full, with clods,
generated normals, and its height scaled to the ledger's volume. Their
triangles were first wound inside-out, which showed the white galvanised
floor through the heap; watch the winding if they are touched.

**Dumping** ran at 0.115 m3/s on the path the game uses (a 1.15 m3 bucket
took ten seconds). It is `DUMP_RATE_M3S` = a full bucket in 1.6 s, still
scaled by how far the bucket is rolled over and by clay adhesion.

**The slide with the front lifted.** Reproduced (`scratchpad lift.gd`): boom
forced down so the machine stands on its rear patches, then slewing - it spun
170 degrees and slid 7.5 m at 3.8 m/s. Instrumented, the tracks were braking
at their limit while the machine accelerated: what drove it was the planted
bucket, whose ground contact (`_apply_uncut_bucket_contact`) resisted sliding
with only 0.18 x a contact force capped at 28 kN - 5 kN at most - so the
pivot skated. `BUCKET_GROUND_MU` = 0.75 and a stiffer dashpot: now 0.1 m and
6 degrees. In the track model (`excavator_work_lab._drive_tracks`), a side on
a single patch keeps its brakes while the arm works, holds to its full grip
sideways and gets the whole side's load; those alone did NOT fix it (the
arrest gain was tried and is in, the brake cap to grip is in).

**Supplied models** (`model_library.gd`, `landworks/assets/nature/README.md`):
drop angus/hereford/kangaroo/gum/fence_post/fence_rail/fence_picket/gate GLBs
in that folder and they replace the drawn ones - read at runtime by
GLTFDocument (no editor import), sized from their own bounds, trees and fence
parts multimeshed with their own materials, animal clips picked by state.
Tested with stand-ins built in centimetres; they were removed again. The old
drawn-only fences at x = +/-47 (`art_scene._wooden_fence`) are gone - they
doubled the solid yard fence at +/-48.

**Light**, towards the reference paintings: sun lower (31 deg) and warmer,
sharper shadows, less ambient, more contrast; the yard's gravel layer is a
warm earth (#8e7458) instead of cream; deeper shade-greens and golden tops in
the meadow; the sky shader grades the panorama to a deeper blue zenith with
warm cloud edges.

## Update 2026-12-15 — water, weather, the creek, cattle and kangaroos

**Surface water (`water.gd`, child of the earthworks node).** A virtual-pipes
shallow-water model on cells two soil cells square (0.9 m, 157x157), stepped
at 15 Hz (every 8th physics tick) and only over wet cells and their
neighbours. The bed is the soil's own surface: `earthworks._mark_chunk` sets
`water_dirty` per chunk and the water re-reads those chunks, so tipping soil
into water raises it, a bucket under water muddies it, and a trench from the
creek floods a hole. Every litre is booked (`budget_error_m3()`): creek inflow,
rain, ground-water seepage in; the south-edge outfall, soaking and dried-up
films out. Two traps found on the way:
- a cell holding a film under `WET_M` must not send water anywhere - it can be
  in the work only as a neighbour, and its dry neighbours are not, so what it
  sent vanished (the books were out by 2-4 m3);
- `volume_m3()` must sum every cell, because rain gathers in a low point from
  its first fraction of a millimetre, before that cell counts as wet.
Rain is routed down the steepest way (D8) to low points, `_route_runoff()`,
re-run at most every 4 s while it rains and the ground has changed (about
50 ms - a small hitch while digging in rain; it could be spread over frames).
A low point counts as a hole if it is below the ground's own lie
(`meadow_level`) or has a rim; flat yard keeps its rain. Ground water stands
2.2 m down in the yard (less after a wet spell), at the creek's level near it;
a hole dug below it seeps full. Time-lapsed: a storm rains 1.6 mm/s.

**Machines in water.** `add_body()` boxes each machine's collision shapes and
reaches the box down to the ground (wheels and tracks get wet first). Each
physics tick: buoyancy and quadratic drag at the four corners, against the
current, capped at 85% of the machine's weight. Each water step the hulls
lift the bed under them (`held`), so water is pushed aside - a bow wave
going in, a trough behind - with nothing made or lost. Spray per machine;
splash and drip for the bucket and the blade (`watch_point`). Forces only act
when a machine is wet, so no yard test sees them. Wet ground and standing
water take a little off `track_grip_factor` (gravel least).

**The creek** is part of the landform (`earthworks.creek_*`, `LANDFORM` 3, so
old saves are refused once): in from the north edge at x~58, past the east
yard fence (moved 57 -> 48 to clear it; the gates moved with it), out of the
south edge and on to the river. Bed 0.6 m deep at the north edge to 1.16 m at
the south, banks under 11 deg, gravel bed, topsoil banks (strata now follow
the lie of the land: `_stratum_at(height - rise)`, the same as before in the
yard and on the hills). Base flow 0.6 m3/s runs ~0.2 m deep at ~0.5 m/s;
a wet spell brings it to 2.2 m3/s. Past the edge `countryside` draws it on
(`_creek_ribbon`), takes the hills out of its corridor so it falls steadily,
and puts reeds and river gums along it (six solid gums in the world). The
river now uses the same water shader. The backdrop skirt went from -0.6 to
-2.5: at -0.6 it showed as a flat sheet over the creek bed at the edge.

**Weather (`weather.gd`).** F11 steps fine -> rain -> storm; left alone it
changes every few minutes (never in tests: `auto` is off headless). Cloud
leads, rain follows; it drives the env (light, fog, grade), an `overcast`
sky uniform, the soil shader's `wetness`, rain streaks and splashes round the
camera, the water (rain, wet spell -> creek flow), the river and creek
levels outside, lightning and thunder, and synthesised rain sound.

**Animals (`animals.gd`).** 30 cattle (Angus, Hereford by the creek, Murray
Grey) and 24 eastern greys, drawn from simple parts and posed by script - no
physics bodies. Cattle graze, wander with the herd, walk to the creek to
drink, bunch and turn tail in rain, and move off from a machine; roos sit up,
graze, bound off over fences and look back. Thinking is staggered (every 3rd
frame, 10th when far) and ground heights cached: 0.7 ms a frame for all of
them (it was 21 ms reading ground heights three times an animal a frame).

**Tests.** `water_smoke` (new, in the runner): creek steady and balanced, the
yard dry; a storm fills a dug hole level to 1 mm; ground water fills a deep
hole; displacement raises a pond without changing its volume; a trench lets
the creek into a hole; the weather comes and clears; the tractor fords the
creek (lift ~1.8 kN, drag ~2.3 kN, spray, pushes water) and gets out; no
animal in the yard; a cow moves off from the tractor. `visual_snapshot` adds
`landworks_creek.png` and `landworks_storm.png`.

## Update 2026-12-14 (3) — the countryside: Hunter Valley paddocks, gums, river, ranges

New `countryside.gd` (tabs), built by `sandbox_world._build_countryside()`
last in `_ready`; `countryside_smoke.gd` gates it (`COUNTRYSIDE PASS`).
Style follows the Hunter Valley NSW concept paintings (a first pass drifted
Tuscan - terracotta, cypress, dry-stone - and was redone).

- **Rolling ground inside the world, outside the yard.** `earthworks.
  landform_rise(x, z)` adds up to ~1.2 m of gentle roll (<= 9.9 deg) past
  |x| 46 and south of local z 68 (world z 48), feathered over 14 m, and
  eased back to the flat apron 2.5-16 m in from the world's edge
  (`below_grade_smoke` holds that apron level - nothing drives off a bank).
  Inside the yard box it is exactly zero; the smoke test checks cell by cell.
- **The earthworks node is at world z -20.** Its grid, `GRID_MIN` and the
  landform are in its own frame; `countryside.gd` reads `origin` from the
  node and converts.
- **`meadow_level`** (per cell, the untouched height) replaces
  `BASE_HEIGHT` in the grass test and in `_surface_kind`, so a hillside is
  grass and topsoil, not a "heap".
- **Site saves carry `landform`**: a save from the old world is refused
  (the paddocks would be poured back flat). Existing saves are lost once.
- **`machine_controls`' drawbar is flaky at HEAD - not caused by this.**
  Measured on `36e12fc` with this work stashed: 0.257, 0.258, 0.132,
  0.215 m (gate 0.20). Same spread with the countryside on, off, its
  colliders streamed, or none in the space at all. It can fail any sweep.
  The earlier write-up blaming the blade's `contact_monitor` (update (2)
  below) was very likely this same run-to-run spread; the setting is
  harmless either way. The limit is not moved. Root cause not found: the
  physics has no frame-rate-dependent step that I could see, so it may be
  Jolt-side nondeterminism in the long soil run. Worth its own look.
- **Past the edge**, a visual-only ring of country (same height function at
  the edge, so no seam) out to 430 m: paddocks in green and dry gold, a
  river with reeds and river gums east of the yard, and timbered ranges
  going blue. ~3100 gums (near ones cast shadows), granite outcrops,
  ~4.5 km of post-and-wire fence on star pickets, homesteads (weatherboard,
  iron roof, verandah, tank, jacaranda), iron sheds with rusting roofs,
  hay barns.
- **Solid where reachable**: post-and-rail fences with open steel gates (on
  the lane at z 52.5 and at z 15 east and west), the iron shed behind the
  blade park, the south farm, paddock gums and boulders. Nothing outside
  the world has collision. The smoke test drives the tractor into the
  rails (stops at z 51.3, fence at 52.5) and up through the gate.
- **The backdrop skirt** started at y -0.01, 2 cm proud of the flat north
  edge: a dark strip along the seam. Now starts at -0.6.
- Cost: ~0.5-0.9 s added to world build.

## Update 2026-12-14 (2) — rear grader blade on the B7100's three-point linkage

`rear_blade.gd` is a 165 kg, 1.52 m rear blade, parked at (−16.5, 13), left
of the tractor's start.

How to use it in play:
1. Drop the trailer (H).
2. Line up in front of the blade and reverse slowly and roughly square.
   It couples when the ball ends are within 0.38 m of the headstock, the
   relative speed is under 1 m/s, and the yaw is within 20°.
3. Q and E raise and lower it, over about 0.8 m of travel
   (`LIFT_MIN` −0.30 to `LIFT_MAX` +0.50).
4. H drops it again.

The drawbar and the blade lock each other out: the trailer will not couple
while the blade is on, and the blade will not couple while the trailer is.

**The linkage is a spring and damper, not a weld.** It runs from the
tractor's `THREE_POINT_LOCAL` (plus lift) to the blade's hitch, plus an
angular spring that keeps the blade square. Its force is applied equally and
oppositely to both bodies. The limits are those of a real three-point
linkage:
- `LIFT_N` 4.4 kN up.
- `DOWN_N` only 650 N down, because the lift is single acting and the blade
  bites by its own weight.
- `PULL_N` 15 kN.

A Generic6DOF joint was not used because Godot freezes whatever relative
pose exists at the moment the joint is created. Coupling ramps the
stiffness in over 0.7 s.

**Cutting.** The edge sits 35 mm below the plate's collision box, so it
shaves the high spots and levels the ground. It cuts through the same
`earth.blade_push` the excavator's dozer uses, with the tractor's available
HST force, and the cut force is applied back on the blade.

**Tractor art.**
- `three_point_art.gd` draws the lower links, lift arms and top link,
  following the blade.
- The B7100 parts now get `field_finish` (the warm-orange shift, plus dust
  on the tyres and castings).
- `visual_snapshot` adds `landworks_tractor_blade.png`.

**Test.** `rear_blade_smoke` checks the following:
- Reversing couples the blade.
- The lift holds its weight (1618 N against 1619 N) with 0.30 m of
  clearance.
- A lowered pass cuts about 0.11 m³ and travels 2.3 m against 4.4 m with
  the blade carried.
- A dropped blade stays put.

Placing the tractor in a test: release the drawbar and wait a few ticks
before moving the tractor, otherwise the pin drags it back.

**Two findings to keep:**
- **Do not turn on `contact_monitor` casually.** With it enabled on the
  parked blade, `machine_controls_smoke`'s drawbar pull varied from 0.13 to
  0.26 m between identical runs, against a 0.20 m gate. With it off, the
  pull is steady at 0.24 m, the same as with no blade at all. The excavator
  is nowhere near the blade, so this is solver-level run-to-run variation,
  not a contact. The blade's test checks leg clearance instead.
- **Machine audio is not built headless.** `machine_audio.gd` skips the
  player when there is no real audio output. The generator stream was
  intermittently segfaulting Godot on exit after tests had already printed
  PASS (`trailer_rest`, `build_stamp`, `detailed_skin`).

## Update 2026-12-14 — painted look, grading jobs, machine sound, dust

**Painted look** (`earthworks.gd` soil shader, `sandbox_world._build_environment`).
The soil is painted with broad fbm washes, rotated brush strokes, clod dabs and
drifting cloud shadows. The grass is denser, sways in the wind, has the odd
flower, and carries a translucent lighting term. The sun is warm (`#ffe5c0`),
the ambient light is cool and comes from the sky, and there is a little
aerial fog and SCREEN glow. Two things to know in the Compatibility renderer:
- The terrain chunks are back-facing, so the fragment shader flips `NORMAL`
  when `!FRONT_FACING`.
- A custom `light()` must divide by PI, or the ground is overexposed.

The grass hash is now `hash(Vector2i)`. The old linear hash drew rows.

**Grading jobs** (`grading_jobs.gd`, built by `_build_grading`).
There are three design surfaces: a footing pad cut to RL −0.40, a swale
0.55 m deep with 1.5:1 batters, and a bund filled to +0.32. The cells are
scored against design every 0.4 s:
- A cell is on grade within ±50 mm.
- A job is complete at 90% on grade.
- Stars come from the share of cells within ±25 mm.

The overlay is a red/blue/green drape, and pink-ribboned stakes read
`C 0.37` (cut) or `F 0.20` (fill). F3 moves to the next job and F4 toggles
the overlay. The overlay rebuilds when a checksum of the job's own heights
changes, because `terrain_revision` does not advance on every height write.
The score only reads soil; it never moves it.

**Machine sound** (`machine_audio.gd`, an AudioStreamGenerator in a 3D player).
It is synthesised from the physics:
- Diesel firing at rpm/60 × cylinders/2.
- Kubota auto-idle: 1150 rpm, 2000 rpm when working, with droop under
  hydraulic load.
- Pump whine scaled by flow and pressure, and a relief hiss above 88% of
  29.4 MPa.
- One track clank per 171 mm link.

The tractor is a 3-cylinder engine with no pump and no tracks. `synth()` is
deterministic and is tested without a sound card.

**Dust** (`dust_fx.gd`, GPUParticles3D, whose `amount_ratio` sets the rate).
The emitters are at the bucket lip (driven by the cut rate), at the
discharge (driven by the dump rate), and behind the tracks and wheels
(driven by ground speed × bare ground, where grass cover holds dust down).
Each soil kind has its own dustiness: clay gives 0.3 of topsoil's dust.

New tests: `grading_jobs_smoke`, `machine_audio_smoke` and `site_fx_smoke`
(standing still raises no dust and idles the engine, the levers raise the
revs, cutting raises lip dust, and driving raises track dust).

## Update 2026-12-11 — the three old reds are green; full suite 34/34

- **`below_grade_smoke`** rewritten for the full-world soil: production
  scenery plus soil (material mechanics on), a trench dug in 0.3 m passes
  (one sweep 1.5 m down leaves an overhang, correctly), ray reaches the
  trench floor at -1.547 m, the world-edge apron is flat, volume balances
  to 0.5 mL, and digging stops at bedrock (-10.0 m).
- **`block_kit_smoke`** — three real faults under it, not just stale counts:
  1. `block_yard._try_place` skipped any block with ANY lock, including
     being the lower half; if the block above locked first, a block could
     never lock to the one beneath. Column joints were 2 or 3 by visit
     order. Now only a block that already rests on something is skipped.
  2. `_at_rest` passed blocks made at rest in mid-air, so the starting wall
     was welded before it landed and the drop put 4-7 kN through the
     joints. It now also needs a contact. The wall is stocked from the
     ground under it (`_ground_under`), still with 20 mm clearance: a box
     spawned 4 mm over the heightfield is kicked 6.8-7.2 kN sideways.
  3. `SHEAR_RATING_N` 3800 was calibrated on 950 kg/m3 blocks; `918e017`
     made them 550 and the rating was never reached by a topple again (the
     lean backstop did every break). Re-measured: standing column <= 213 N
     per joint, toppling 2,687-3,324 N. Now 2000 N. The test's push forces
     are derived from the catalogue masses; the clear check uses the real
     stock count; the full-bay wall clears the 109 stock blocks first
     (120 laid, 207 interlocks, all asleep).
- **`earthwork_machine_smoke`** drove target angles with the machine neither
  operated nor scripted, so `_bucket_cut_intent` refused every cut; and it
  slid the whole 140 m soil node under the machine. It now digs with the
  keyboard levers in front of the start position: 0.372 m3 cut, 238 cut
  events, peak 22.5 kN, mass error 0.0000007 kg, all 0.419 m3 dumped.

Field trials were not rerun: nothing touched tracks, tyres or hydraulics.

## Update 2026-12-10 (2) — bucket–soil engagement; the dig gate is green

`playable_dig_regression` **passes**: 45–52 mm of shell penetration over
four runs, under the unchanged 60 mm limit. Four changes, in
`earthworks.gd`, `soil/material_batch.gd` and `sandbox_world.gd`:

1. **The steel meets the ground that is drawn.** `surface_height` returns
   the nearest 0.45 m column: a staircase. The terrain mesh is triangles
   between column corners. Instrumented tick by tick, both of the gate's
   peaks (93 and 83 mm) were single-tick crossings of a ~55 mm riser that
   is not on screen, and each one kicked the bucket (angular velocity
   1.5 → 3.4–4.0 rad/s) through the shell guard. New
   `earth.surface_height_mesh` samples the mesh's own triangles. The shell
   guard, the uncut-contact spring and `_smooth_bucket_shell` use it, so
   the kicks are gone (peak 1.8 rad/s). The gate now measures against it
   and still prints the stepped figure (`stepped_pen_m`, ~80 mm), so the
   change of measure is visible, not hidden. **This is a change of what is
   measured, not of the limit**; read it that way.
2. **Cutting resistance follows how the teeth are presented.**
   `MaterialBatch.resistance` used fixed factors 1.4 and 1.8. Those are
   exactly McKyes' wedge factors Ng and Nc for moist topsoil at a 45° rake.
   It now solves the wedge (Reece's equation, minimum over the failure
   angle) from the rake angle and the profile's own phi and steel friction.
   `sandbox_world._tooth_rake` is the angle between the bucket floor
   (`BUCKET_FLOOR_LOCAL` → tooth) and the tooth's travel. In the dig's curl
   it runs from about 30° to past 100° (heel-first). Past vertical the wedge
   has no solution, and the factors are held at the bluntest angle that
   solves. Callers that pass no rake (fixtures, the lab) get the old
   numbers.
3. **Filling resistance.** The load already in the bucket is a surcharge
   on the incoming slice (`_bucket_surcharge_pa`: load density × g × fill ×
   0.55 m mouth). It enters Reece's q·d·Nq term, so a bucket gets harder to
   fill as it fills.
4. **A full bucket still meets the bank.** It used to stop cutting and meet
   only the uncut-contact spring (sideways drag capped at 18%), so it could
   be shoved through ground nearly free. Below `BUCKET_SPILL_ROOM_M3` it
   now cuts against the full surcharge, and the slice spills over the lip
   ahead (`earth.spill_ahead`: particles, remainder onto the next column;
   mass exact). New gate `full_bucket_smoke`: capacity holds at 1.150 m³,
   it meets ~160 kN of resistance, spills 5–26 L, and mass error is 0.0000 kg.

Cut per scripted cycle 0.37 m³. Field trials: 13/13 pass, summaries
bit-identical. Suite: everything green except the three pre-existing reds
below (`below_grade`, `block_kit`, `earthwork_machine`).

**Runs are not deterministic.** Keyboard input is sampled per rendered
frame, so the scripted digs vary run to run (dig gate 45–52 mm, spill
5–26 L). Judge gates on more than one run.

**Not done:** the bucket's side plates still cut only where the 0.45 m
cells' centres fall inside the edge's sweep; the grid is too coarse to
resolve a 1.05 m tool well. Bearing-capacity yield of the shell, as
opposed to the stiff guard spring, is still open.

## Update 2026-12-10 — the boom self-lift is fixed (supersedes §3)

**The diagnosis in §3 below was wrong about the cause.** The playable
machine does not use `BOOM_TORQUE_LIMIT_NM`: `sandbox_excavator.gd` sets
`torque_limit_overrides["boom"] = 100000`, so lowering the constant to 62000
(or 500) never reached it. The "disabling the motor held it too" reading is
also an artefact: `_drive_hydraulics` rewrites `PARAM_MOTOR_MAX_IMPULSE`
every tick, so a value set between ticks never reaches a step. The motor
cap *does* bound the arm.

Measured through the override, boom_plant_smoke's manoeuvre:

| symmetric boom cap | rise | pitch |
|---|---|---|
| 62 / 70 / 75 kN·m | 0.000 m | 0.0° (boom stalls on the planted bucket) |
| 80 / 88 / 100 kN·m | 1.01 m | 46° (tips all the way to the boom stop) |

**Fix:** a real boom presses *down* on the rod side of its cylinder, which
has less area than the head side that lifts. `excavator_work_lab._drive_hydraulics`
now uses `torque_limit_overrides["boom_down"]` while the boom is asked to go
down (request beyond 0.02 rad/s), floored at 1.15× the arm's gravity
moment so a lowered load stays braked. Only the playable machine sets it
(74 kN·m); the lab rigs and field trials are untouched.

- `boom_plant_smoke`: 1.018 m / 46.0° at HEAD → **0.003 m / 0.2°**, now
  registered in `RUN_INTEGRATION_TESTS.ps1`. Thresholds unchanged.
- With the stick tucked in (−1.8) the machine can still lift itself on
  purpose: 0.89 m — "only with intentional effort".
- `playable_dig_regression` stays red, as it was: curl shell penetration
  **91 mm at HEAD** (not the 76 mm in §3/test_results) → 93 mm. The plunge
  phase now cuts ~0.01 m³ instead of 0.30; at HEAD that came from the
  machine tipping onto its bucket. Cut per cycle 0.377 m³ (0.674 at HEAD).
  68 kN·m was tried first: 100 mm, so 74 was taken.
- Field trials: all 13 pass; summaries bit-identical to the 32229d2 run.
- `drag_clay_1000`'s 0.368 m lift is in the *lab* rig, which keeps its
  symmetric 75 kN·m cap. Not addressed here.

**Pre-existing reds found in the full sweep, all identical at HEAD:**

- `below_grade_smoke` calls `sandbox_world._build_terrain`, removed in
  `918e017`; it errors and hangs until timeout. Needs rewriting against the
  full-world soil.
- `block_kit_smoke` expects 9 bay blocks; `918e017` stocks 109. Wall
  interlock checks also fail (3 joints, not 4).
- `earthwork_machine_smoke` (already known, fails at 8137e7a).
- `RUN_INTEGRATION_TESTS.ps1` expected `BLOCK_YARD_STOCK PASS`; the test
  prints `BLOCK_STOCK PASS`. Fixed.

## What this phase set out to do

Four questions were asked of the build, and one correction accepted:

1. Is the soil subtracting properly when dug? It seemed not.
2. Is the larger bucket also larger volume and capacity?
3. The excavator seems to lift too easily when pushing the boom down.
4. Soil still not visible in the trailer.
5. *"also the weight to lift would be more than the undercarriage, also a
   portion of the whole machine?"* — accepted, and it is correct.

Two decisions were taken on the bucket and the lift:

- Bucket width: **keep 1.05 m, fix the soil** (rather than shrink it back).
- Boom lift: **some of both** — lower the lifting force somewhat, let the
  soil yield, and have the machine lift only with intentional effort.

## Answers, with the measurements behind them

### 1. Soil subtraction — it was working, and now works on a plunge too

Soil *was* being removed: 0.55 m³ per dig cycle, ground dropping
0.12–0.16 m. What looked like "not subtracting" was the bucket shell
sinking into the ground instead of pushing soil aside.

Cause: `earthworks.displace_surface_sweep` only moves soil **along the
direction of travel**, and requires 2 mm of horizontal distance to do
anything at all. A boom-down plunge is almost entirely vertical —
measured **5.56 m of descent against 0.31 m of travel** across the dig
regression's lower phase — so a plunge displaced nothing.

Fix: `earthworks.press_surface` moves soil out from under the tool's
footprint to the ring just outside it, volume-conserving, with **nothing
entering the bucket** (only real cutting does that). The rate is the
shell's own width × its bearing arc × how far it came down this tick, so
it is self-limiting: a shell that has stopped descending sweeps nothing.

Result: shell penetration in the plunge phase **205 mm → 45 mm**.
`_smooth_bucket_shell`'s tuned rate limit was also replaced by what the
shell geometrically sweeps.

Two things were tried here and reverted, both documented in the code as
"DO NOT", because they will look like good ideas again:

- **Driving the press from the guard's per-contact descent**, to catch the
  curl as well as the plunge. The arc's own points carry the bucket's
  *rotational* velocity, so removing soil at that rate digs a hole the
  bucket falls into faster, which removes more. It ran away to **816 mm of
  penetration at 13.3 m/s**.
- **Batching the press** to spare collider rebuilds. Owing the volume and
  spending it in 4-litre lumps left the shell buried between flushes and
  took the curl from 76 mm to **97 mm**.

### 2. Bucket capacity — yes, genuinely bigger

`earthworks.MAX_BUCKET_M3 = 1.15` (1150 L, up from 500 L). A single pass
loads 0.479 m³, filling to 1.15 m³ over repeated cuts. The art and the
solver are tied together by a drift check in `detailed_skin_smoke`:
`BUCKET_CAPACITY art_m3=1.15 soil_m3=1.15`.

The **collision box** did not grow with the capacity, and must not. See
"the bucket box" below — this is the single most misleading thing in the
codebase and it has now caught two people.

### 3. The boom self-lift — diagnosed, NOT fixed (superseded: see the 2026-12-10 update)

The machine stands itself up on its own bucket: **1.016 m of rise and
46.0° of pitch**. Three things were established by instrumentation, and
all three are recorded in the note above
`sandbox_world._guard_bucket_shell`:

- **The machine's own tipping load is sound.** A steady upward force at
  the bucket 6.23 m out, nothing else touching it, moves the machine 5° at
  **27.4 kN** and 18° at **29.8 kN**. Correct for 8260 kg. So the answer to
  question 5 is yes, and the physics already knows it.
- **`PARAM_MOTOR_MAX_IMPULSE` does not bound the arm's reaction torque.**
  With the boom's cap set to **500 N·m** — two orders below the tens of
  kN·m the arm's own weight asks of it — the joint still held the arm,
  sagging 4.6 mrad against 0.0 mrad at the full 75000. **Disabling the
  motor outright held it too**, at 5.0 mrad. This is the important one:
  **every "torque limited" conclusion in this project rests on a parameter
  that does not do that**, and no hydraulic constant can fix the self-lift.
  `BOOM_TORQUE_LIMIT_NM` was lowered to 62000 and put back to its
  calibrated 75000 for exactly this reason — it changed the measured
  self-lift by less than a millimetre.
- **The bucket's soil reaction is not the lifter either.** Zeroing *both*
  reaction paths (`_guard_bucket_shell` and `_apply_uncut_bucket_contact`)
  and the surface yield with them **still lifts the machine 0.881 m** — and
  with the bucket then free to sink, the **stick** takes hard Jolt contact
  with `MutableSoilCollider`, because only `digger.bucket` is excluded from
  the heightfield (`sandbox_world.gd:393`).

The field trials corroborate it in a second, independent rig: the machine
rises **0.368 m dragging a tonne through clay** (`drag_clay_1000`), and
that is identical at both bucket widths, so it is not from the bucket.

**What this needs** is a proper arm-to-soil contact model — boom and stick
excluded from the heightfield and answered by bearing capacity the way the
bucket already is — not another constant. Force alone cannot serve both
ends: arresting a 4.3 m/s shell inside 60 mm needs upwards of **85 kN**,
while not standing the machine up at full reach needs under **27.4 kN**.
That is the next real piece of work and it was not started.

Also tried and reverted, with measurements, so they are not re-tried:

- A **57 kN bearing cap** on the guard: no effect, because the guard never
  reaches 17 kN, so the cap never binds.
- A **shared reaction budget** across the arm: got the lift from 1.016 m to
  0.984 m only, and took `shell_pen_m` from 0.089 to 0.213.
- **`BUCKET_YIELD_SINK_MPS = 3.00`** (letting the soil yield faster): far
  worse — `shell_pen_m` 0.398, and it excavated **4.07 m³ in five seconds**
  from under the bucket.

### 4. Trailer soil visibility — fixed

The pour rate was never tied to the new capacity, so a 1.15 m³ bucket
emptied at the old rate never filled the tray visibly.
`BUCKET_EMPTY_S = 2.6` now drives it from capacity
(`rate = earth.MAX_BUCKET_M3 / BUCKET_EMPTY_S`).

Gated by the new `trailer_soil_visible_smoke`:
`TRAILER_SOIL_SEEN full=93% proud_m=0.471 board_m=0.34` — the heap stands
proud of the 0.34 m sideboards.

## Two traps in this codebase

### The bucket box

`sandbox_excavator.gd` sets `shell.size = Vector3(BUCKET_WIDTH, 0.55, 0.80)`
and it has been **0.55 m high since before this phase**. It must stay that
way. The history, which is in a comment there:

- Growing it **backwards** from the cutting edge put the shell **162 mm**
  into the ground, because the bucket is carried pitched and a box reaching
  further back has its rear-bottom corner swing *down*.
- Growing it **upwards** looked like the one safe direction — the bottom
  plane doesn't move. But at **full curl the box is pitched past 90°**, so
  what was its top edge is what reaches down and forward. Measured **76 mm**
  against the 60 mm limit, where 0.55 m of height gives 43 mm.
- Growing it **deeper about its own centre** put 75 mm of box past the teeth
  on both axes, so the bucket rode on the box and the tooth never reached
  soil: the dig gate went from cutting 0.45 m³ to cutting **nothing**.

**This phase fell into it.** The lab rig's bucket box
(`physical_excavator_lab.gd`) was raised 0.44 → 0.60 m alongside the width,
on the assumption that a bigger bucket means a bigger box. It does not. It
was reverted in `32229d2`. A lab rig taller than the machine it stands for
would have calibrated all thirteen field trials against a bucket that does
not exist. **The capacity lives in `earthworks.MAX_BUCKET_M3`, never in a
collision box**, which exists only so the steel can hit things.

### The heightfield collider rebuild

`HeightMapShape3D` has **no partial update** in Godot 4.6.3. Every change
to the ground replaces the *whole* collider, and every body resting on it
is resolved afresh. Two visible faults come from this one cause:

- **The rig gets kicked.** Measured crossing the field at up to **3.3 m/s
  with nothing touching it**, on an unmodified tree as well as a changed
  one. `rigged_model_smoke` now freezes the tray and tractor for its catch
  measurement (and releases both for the tip, since the ram needs something
  to push against) so it tests the tray rather than this bug.
  Waiting for rest was tried: it timed out at **2.48 m/s after 15 s**.
- **Loose bodies sink into the bedrock.** `sandbox_world._lift_sunken_bodies`
  (`SUNKEN_M = 3.00`) fishes them back out, gated by
  `sunken_recovery_smoke`.

`trailer_rest_smoke` owns the drift and its header records what it does
*not* cover: nothing is dug in that test, which is why it is green. Adding
a cut would turn it red today.

## State of the gates

### The 13 field trials — all pass

`validate_physics`: *"All 13 measured behaviour gates passed (provisional
thresholds; not OEM validation)"*. Raw telemetry is in
`field_trials/run_1.05m_bucket/`.

`analyse_work_tests` flags two for REVIEW. **Both are its generic rules
misapplied, not faults:**

- `lift_1000` is a deliberate **stall reference** — 1000 kg is meant not to
  lift at this geometry. The analyser wants slew and travel; the case is
  designed to have neither. Measured lift 0.152 m against the 0.25 m it is
  held *down* to, slew 0.03°, travel 0.14 m. Exactly as designed.
- `lift_pivot_500` is a **neutral turn**. The analyser reads `base_travel`
  0.085 m as DID_NOT_TRAVEL; a pivot is supposed not to travel. It yawed
  **120°** against the 35 required, drifting 0.139 m of its allowed 0.9.

**The wider bucket did not disturb the trials.** A/B on `drag_clay_1000` at
both widths (`field_trials/ab_baseline_0.65m_bucket/`):

| field | 0.65 m wide | 1.05 m wide |
|---|---|---|
| peak lift | 0.368 m | 0.368 m |
| peak soil drag | 2675 N | 2675 N |
| chassis tilt | 1.906° | 1.950° |
| object displacement | 1.773 m | 1.836 m |
| base travel | 3.285 m | 3.290 m |

**A gate gap, left open deliberately.** Nothing in the battery bounds
`peak_lift_m` for the five ground-handling cases — the 0.25 m hold-down
applies *only* to `lift_1000`. So the 0.368 m machine lift passes unchecked.
No check was added, because it would turn five trials red at once over a
cause already recorded and understood, and a battery that is red for a
known reason stops being read. The gap is written into
`validate_physics.GROUND_HANDLING`; **the bound belongs with the
arm-to-soil contact model that fixes it**, so it goes green with it.

## How to run things

The Windows batch runner `tools/windows/RUN_FIELD_TESTS_WINDOWS.bat` ends
with `pause` and will block. Run the three Python steps directly instead.
`python` is not on PATH on this machine; use `py`.

```
py tools/run_work_tests.py --godot runtime/Godot_v4.6.3-stable_win64_console.exe --out field_test_results
py tools/analyse_work_tests.py --dir field_test_results
py tools/validate_physics.py --dir field_test_results
```

`run_work_tests.py` has a **240 s timeout per case**, so do not run it
concurrently with anything heavy — CPU contention produces false timeouts.
`field_test_results/` is gitignored, which is why the telemetry is in this
zip and not in the repository.

`RUN_INTEGRATION_TESTS.ps1` **throws and halts on the first failure**, so it
cannot show the whole picture in one pass. To sweep every case, extract the
list and run them individually:

```
grep -oE "^    [a-z_]+ = '[^']+'" RUN_INTEGRATION_TESTS.ps1 | sed "s/^    //" | sed "s/ = '/|/" | tr -d "'"
```

## Conventions worth knowing

- **Never relax a physics limit to accommodate a change.** The dig gate is
  red at 76 mm against its 60 mm limit and the limit was not moved.
- Indentation differs per file. **4 spaces**: `sandbox_world.gd`,
  `sandbox_excavator.gd`, `earthworks.gd`, `machine_input.gd`, `tractor.gd`,
  `excavator_work_lab.gd`, `physical_excavator_lab.gd`,
  `detailed_skin_smoke.gd`, `playable_dig_regression.gd`. **Tabs**:
  `pad_bindings.gd`, `pad_setup_screen.gd`, `work_trailer.gd`, `coupler.gd`,
  `rigged_machine_art.gd`, `block_kit.gd`, `reset_smoke.gd`,
  `rigged_model_smoke.gd`, and all newer smoke tests.
- Surface variation must be **albedo**: the GL Compatibility renderer has no
  SSAO and no reflections.
- Bash heredocs mangle backslashes here; build escapes with `chr(92)` or use
  an editor tool.

## What is in this zip

- `HANDOVER.md` — this file.
- `source_at_head/` — every tracked file at `32229d2` (411 files).
- `diffs/full_phase.diff` — the complete `8137e7a..32229d2` diff.
- `diffs/commit_log.txt` — both commit messages with per-file stats. The
  messages carry the measurements; they are worth reading.
- `field_trials/run_1.05m_bucket/` — telemetry and summaries, all 13 cases.
- `field_trials/ab_baseline_0.65m_bucket/` — the A/B run at the old width.
- `test_results/` — the integration suite sweep, case by case.
