# Binds the rigged KX080-3 and farm-tipping-trailer GLBs onto the live physics
# bodies. Every art node follows a genuine rigid body or a solved joint angle;
# this script never writes a body transform, creates a collision shape or
# fabricates a working angle. Cylinders are aimed at their real pin partners
# each frame, the way the source rig aims them with Damped Track.
extends Node3D

const MACHINE_GLB := "res://landworks/assets/engineered/kx080_3_machine.glb"
const TRAILER_GLB := "res://landworks/assets/engineered/farm_tipping_trailer.glb"
const BUCKET_PACK := preload("res://landworks/assets/engineered/buckets_alloyzy.glb")
const BUCKET_FIT = preload("res://landworks/scripts/fitted_bucket.gd")
const FINISH = preload("res://landworks/scripts/machine_finish.gd")
const PLUMBING = preload("res://landworks/scripts/machine_plumbing.gd")
const BODYWORK = preload("res://landworks/scripts/machine_bodywork.gd")

# Both models are authored +X forward, +Y up, machine-left -Z. The sandbox
# drives every limb along -Z, so the bound art carries a quarter turn.
const MODEL_YAW := PI * 0.5

# Undercarriage running gear, measured from the model: sprocket and idler
# centres at +/-1.07 m, 0.355 m up, 0.245 m pitch radius, 39 shoes a side.
const TRACK_RADIUS := 0.245
const TRACK_HALF_STRAIGHT := 1.07
const TRACK_CENTRE_HEIGHT := 0.355
const TRACK_GAUGE_HALF := 0.875
const TRACK_LOOP := 2.0 * (2.0 * TRACK_HALF_STRAIGHT) + TAU * TRACK_RADIUS
const SHOES_PER_SIDE := 39

var excavator: Node3D
var trailer: Node3D
var machine_root: Node3D
var trailer_root: Node3D
var bound_parts := 0
var missing_parts: Array[String] = []
var cylinders: Array[Dictionary] = []
# Parts that pivot on one body and must keep pointing at a point on
# another, like the bucket's guide links reaching for its knuckle.
var linkage: Array[Dictionary] = []
# Parts whose origin must sit on a pin that belongs to another body.
var followers: Array[Dictionary] = []
var track_shoes: Array[Array] = []
var track_phase := [0.0, 0.0]
var shoe_basis := Basis.IDENTITY
var track_updates := 0
var bucket_tip: Node3D
var tray_art: Node3D
var wheel_art: Array[Node3D] = []
var blade_art: Node3D
var king_post_art: Node3D
var cab: Node3D
var bucket_fill: MeshInstance3D
var fill_step := -1
var fill_material := ""

func _instantiate(path: String) -> Node3D:
	var packed := load(path) as PackedScene
	if packed == null:
		push_error("Landworks: missing rigged model " + path)
		return null
	var root := packed.instantiate() as Node3D
	# The baked demo clip must never drive a part whose angle the solver owns.
	var player := root.find_child("AnimationPlayer", true, false)
	if player != null:
		player.get_parent().remove_child(player)
		player.queue_free()
	add_child(root)
	return root

func _find(root: Node, part: String) -> Node3D:
	if root == null:
		return null
	var node := root.find_child(part, true, false) as Node3D
	if node == null:
		missing_parts.append(part)
		push_error("Landworks: rigged model has no part named " + part)
	return node

# Reparents a model part onto a physics body. `offset` is the part's rest
# position in the body's own frame; limb pivots sit exactly on the origin.
func _bind(part: Node3D, body: Node3D, offset: Vector3 = Vector3.ZERO) -> Node3D:
	if part == null or body == null:
		return null
	var parent := part.get_parent()
	if parent != null:
		parent.remove_child(part)
	body.add_child(part)
	part.transform = Transform3D(Basis(Vector3.UP, MODEL_YAW), offset)
	bound_parts += 1
	return part

# Hides every mesh in a subtree. The one-level version below missed the
# procedural tyres, because M.tyre hangs its meshes off a support node rather
# than off the wheel root, so they kept drawing through the modelled wheels.
func _hide_all_meshes(node: Node) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).visible = false
	for child in node.get_children():
		_hide_all_meshes(child)

# Binds a part that has to keep turning, preserving the orientation it carries
# in the model. _bind replaces a part's basis outright, which is right for a
# limb pivoting on its own origin and wrong for a wheel: a wheel holds its own
# rotation in the model and would be laid flat by it.
func _bind_spinning(part: Node3D, spinner: Node3D) -> Node3D:
	if part == null or spinner == null:
		return null
	var own: Basis = part.transform.basis
	var parent := part.get_parent()
	if parent != null:
		parent.remove_child(part)
	spinner.add_child(part)
	part.transform = Transform3D(Basis(Vector3.UP, MODEL_YAW) * own, Vector3.ZERO)
	bound_parts += 1
	return part

func _hide_primitive_art(body: Node) -> void:
	# The placeholder blocks and cylinders stay in the tree so collision shapes
	# and their positions are untouched; only their meshes stop drawing.
	for child in body.get_children():
		if child is MeshInstance3D:
			(child as MeshInstance3D).visible = false

# Which way a part's barrel or rod actually runs from its own pin. Barrels are
# modelled extending +X from the pin, rods extending -X, so aiming both the
# same way leaves the rods projecting out of the back of their cylinders.
# Read it from the mesh instead of assuming: the geometry is the authority.
static func _axis_sign(node: Node3D) -> float:
	if not (node is MeshInstance3D) or (node as MeshInstance3D).mesh == null:
		return 1.0
	var box: AABB = (node as MeshInstance3D).mesh.get_aabb()
	return 1.0 if absf(box.end.x) >= absf(box.position.x) else -1.0

func _register_cylinder(barrel: Node3D, barrel_pin: Node3D,
		rod: Node3D, rod_pin: Node3D) -> void:
	if barrel == null or rod == null or barrel_pin == null or rod_pin == null:
		return
	cylinders.append({"barrel": barrel, "barrel_pin": barrel_pin,
		"rod": rod, "rod_pin": rod_pin,
		"barrel_sign": _axis_sign(barrel), "rod_sign": _axis_sign(rod)})

# Points the part's own running axis at a world target, keeping it upright.
static func _aim(node: Node3D, target: Vector3, sign: float = 1.0) -> void:
	var origin := node.global_position
	var direction := target - origin
	if direction.length_squared() < 1e-8:
		return
	var x := direction.normalized() * sign
	var reference := Vector3.UP if absf(x.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
	var z := x.cross(reference).normalized()
	var y := z.cross(x).normalized()
	node.global_transform = Transform3D(Basis(x, y, z), origin)

func _aim_linkage() -> void:
	for follower in followers:
		var part: Node3D = follower["part"]
		var pin: Node3D = follower["pin"]
		if is_instance_valid(part) and is_instance_valid(pin):
			part.global_position = pin.global_position
	for link in linkage:
		var part: Node3D = link["part"]
		var target: Node3D = link["target"]
		if not (is_instance_valid(part) and is_instance_valid(target)):
			continue
		_aim(part, target.global_position, float(link["sign"]))
		# Deliberately NOT stretched to span the gap. That gap really does
		# change — 0.09 m to 0.63 m across the sweep, because the physics
		# turns the bucket on a plain hinge with no linkage constraining it —
		# but the ram's rod is parented to these links, so scaling them threw
		# its origin up to 0.63 m off its own pin. Pointing at the knuckle is
		# the part that matters; the link keeps its modelled length.

func _aim_cylinders() -> void:
	_aim_linkage()
	for cylinder in cylinders:
		var barrel: Node3D = cylinder["barrel"]
		var rod: Node3D = cylinder["rod"]
		if not is_instance_valid(barrel) or not is_instance_valid(rod):
			continue
		var rod_pin: Node3D = cylinder["rod_pin"]
		var barrel_pin: Node3D = cylinder["barrel_pin"]
		_aim(barrel, rod_pin.global_position, float(cylinder["barrel_sign"]))
		_aim(rod, barrel_pin.global_position, float(cylinder["rod_sign"]))

func _build_tracks(source: Node3D, body: Node3D) -> void:
	var shoe := _find(source, "Track_L_Shoe_00")
	var mesh: Mesh = (shoe as MeshInstance3D).mesh if shoe is MeshInstance3D else null
	# Lay the shoe plate square across the track. Which of the mesh's own axes
	# is the 450 mm width, which the 153 mm pitch and which the plate
	# thickness is read from the mesh itself, because the importer may bake a
	# node's rest rotation into the geometry. Without this the plate ends up
	# edge-on and the tracks look far too narrow.
	if mesh != null:
		var box := mesh.get_aabb()
		var sizes := [box.size.x, box.size.y, box.size.z]
		var width_i: int = sizes.find(sizes.max())
		var thin_i: int = sizes.find(sizes.min())
		var pitch_i: int = 3 - width_i - thin_i
		var columns := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
		columns[width_i] = Vector3.RIGHT   # gauge: across the track
		columns[pitch_i] = Vector3.BACK    # pitch: along the belt
		columns[thin_i] = Vector3.UP       # plate thickness
		var oriented := Basis(columns[0], columns[1], columns[2])
		if oriented.determinant() < 0.0:
			columns[thin_i] = Vector3.DOWN
			oriented = Basis(columns[0], columns[1], columns[2])
		shoe_basis = oriented
	# The 78 individual shoes are replaced by two MultiMeshes: the same steel
	# shoe drawn 39 times a side, circulating on the measured loop.
	for n in range(SHOES_PER_SIDE):
		for prefix in ["Track_L_Shoe_", "Track_R_Shoe_"]:
			var individual := source.find_child(prefix + "%02d" % n, true, false)
			if individual != null:
				individual.get_parent().remove_child(individual)
				individual.queue_free()
	if mesh == null:
		push_error("Landworks: rigged model has no track shoe mesh")
		return
	# Plain mesh nodes, one per shoe. A MultiMesh silently refused transform
	# writes here (a direct set_instance_transform did not read back), which
	# left every plate at identity and was the real reason the tracks looked
	# narrow. 78 static meshes cost nothing and are what the model shipped.
	for side in [-1.0, 1.0]:
		var belt := Node3D.new()
		belt.name = "CirculatingTrackShoes_Left" if side < 0.0 else "CirculatingTrackShoes_Right"
		body.add_child(belt)
		var row: Array[MeshInstance3D] = []
		for n in range(SHOES_PER_SIDE):
			var plate := MeshInstance3D.new()
			plate.name = "Shoe_%02d" % n
			plate.mesh = mesh
			belt.add_child(plate)
			row.append(plate)
		track_shoes.append(row)
	_update_track_transforms()

func _track_sample(distance: float, side: float) -> Transform3D:
	# Stadium loop around the rear sprocket and front idler, tangent-continuous.
	var s := fposmod(distance, TRACK_LOOP)
	var y := TRACK_CENTRE_HEIGHT
	var z := 0.0
	var angle := 0.0
	var straight := TRACK_HALF_STRAIGHT * 2.0
	var arc := PI * TRACK_RADIUS
	if s < straight:
		z = -TRACK_HALF_STRAIGHT + s
		y -= TRACK_RADIUS
		angle = PI
	elif s < straight + arc:
		var t := (s - straight) / TRACK_RADIUS
		z = TRACK_HALF_STRAIGHT + sin(t) * TRACK_RADIUS
		y -= cos(t) * TRACK_RADIUS
		angle = PI - t
	elif s < straight * 2.0 + arc:
		z = TRACK_HALF_STRAIGHT - (s - straight - arc)
		y += TRACK_RADIUS
	else:
		var t := (s - straight * 2.0 - arc) / TRACK_RADIUS
		z = -TRACK_HALF_STRAIGHT - sin(t) * TRACK_RADIUS
		y += cos(t) * TRACK_RADIUS
		angle = -t
	return Transform3D(Basis(Vector3.RIGHT, angle) * shoe_basis,
		Vector3(side * TRACK_GAUGE_HALF, y, z))

func _update_track_transforms() -> void:
	track_updates += 1
	for index in range(track_shoes.size()):
		var side := -1.0 if index == 0 else 1.0
		var row: Array[MeshInstance3D] = track_shoes[index]
		for n in range(row.size()):
			row[n].transform = _track_sample(
				float(n) * TRACK_LOOP / float(SHOES_PER_SIDE) + track_phase[index], side)

func attach_excavator(machine: Node3D) -> void:
	excavator = machine
	machine_root = _instantiate(MACHINE_GLB)
	if machine_root == null:
		return
	# Collect every part before reparenting: binding a limb carries its whole
	# subtree, so the references must be taken while the rig is still intact.
	var undercarriage := _find(machine_root, "Undercarriage")
	var upper_swing := _find(machine_root, "Upper_Swing")
	var bracket := _find(machine_root, "Boom_Swing_Bracket")
	var boom := _find(machine_root, "Boom")
	var arm := _find(machine_root, "Arm")
	var bucket := _find(machine_root, "Bucket")
	var blade := _find(machine_root, "Dozer_Blade")
	bucket_tip = _find(machine_root, "Bucket_Tip")
	# The bucket linkage. Bucket_HLink rides the bucket, while the guide links
	# and the ram's rod ride the arm, so with everything rigid the knuckle
	# swung away from the links that are supposed to hold it the moment the
	# bucket turned — and the ram, having both of its pins on the arm, never
	# changed length at all.
	var hlink := _find(machine_root, "Bucket_HLink")
	var guide_links := _find(machine_root, "Bucket_Guide_Links")
	var pins := {}
	for pin in ["Pin_Boom_Base", "Pin_Boom_Rod", "Pin_Arm_Base", "Pin_Arm_Rod",
			"Pin_Bucket_Base", "Pin_HLink_Q", "Pin_Swing_Base", "Pin_Swing_Rod",
			"Pin_Blade_Base", "Pin_Blade_Rod"]:
		pins[pin] = _find(machine_root, pin)
	var barrels := {}
	for part in ["Cyl_Boom_Barrel", "Cyl_Boom_Rod", "Cyl_Arm_Barrel", "Cyl_Arm_Rod",
			"Cyl_Bucket_Barrel", "Cyl_Bucket_Rod", "Cyl_Swing_Barrel",
			"Cyl_Swing_Rod", "Cyl_Blade_Barrel", "Cyl_Blade_Rod"]:
		barrels[part] = _find(machine_root, part)
	_build_tracks(machine_root, excavator.undercarriage)
	for body in [excavator.undercarriage, excavator.upper, excavator.boom,
			excavator.stick, excavator.bucket]:
		_hide_primitive_art(body)
	# Upper_Swing sits 0.80 m above ground on the swing bearing; every other
	# bound limb pivots exactly on its body origin.
	_bind(undercarriage, excavator.undercarriage)
	_bind(upper_swing, excavator.upper, Vector3(0.0, 0.80, 0.0))
	var post_body: Node3D = excavator.get("king_post")
	if post_body != null:
		_hide_primitive_art(post_body)
		king_post_art = _bind(bracket, post_body)
	else:
		king_post_art = _bind(bracket, excavator.boom, Vector3(0.0, -0.26, 0.30))
	_bind(boom, excavator.boom)
	_bind(arm, excavator.stick)
	_bind(bucket, excavator.bucket)
	# The modelled bucket is a plain shell: no teeth, no side cutters, no wear
	# plates. Its MESHES are hidden and a properly modelled GP bucket fitted in
	# their place. The nodes stay, because Bucket_Tip and Bucket_HLink carry the
	# geometry the bucket ram and its guide links are aimed at.
	_hide_all_meshes(bucket)
	BUCKET_FIT.fit(BUCKET_PACK, excavator.bucket, excavator.BUCKET_TIP,
		excavator.BUCKET_WIDTH)
	# Hose runs up the boom and arm. Added BEFORE the finish pass so the
	# rubber weathers with everything else rather than staying showroom
	# black on a machine that is otherwise filthy.
	# Deep louvres on the ENGINE flank, and a rounded counterweight shoulder.
	#
	# One vent, not two. Tank_Compartment spans x 0.24 to 1.06 on this model,
	# so the engine bay is the +x side and that is the side a KX080-3 breathes
	# through; the other flank is stepped, and a panel mounted there stood off
	# the body in clear air because the widest thing in the window was the
	# step rather than the skin behind the vent.
	var panels := BODYWORK.grille(excavator.upper, 1.0)
	panels += BODYWORK.counterweight(excavator.upper)
	print("MACHINE_BODYWORK parts=", panels)
	var hoses := PLUMBING.fit(excavator.boom, 1.0)
	hoses += PLUMBING.fit(excavator.stick, 1.0)
	print("MACHINE_PLUMBING hoses=", hoses)
	var blade_body: Node3D = excavator.get("dozer_blade")
	if blade_body != null:
		_hide_primitive_art(blade_body)
		blade_art = _bind(blade, blade_body)
	else:
		blade_art = _bind(blade, excavator.undercarriage, Vector3(0.0, 0.30, -0.62))
	_register_cylinder(barrels["Cyl_Boom_Barrel"], pins["Pin_Boom_Base"],
		barrels["Cyl_Boom_Rod"], pins["Pin_Boom_Rod"])
	_register_cylinder(barrels["Cyl_Arm_Barrel"], pins["Pin_Arm_Base"],
		barrels["Cyl_Arm_Rod"], pins["Pin_Arm_Rod"])
	# Aimed at the knuckle on the BUCKET, so the ram strokes as the bucket
	# turns and the rod stays pointing back at its own barrel. The rod stays
	# parented to the guide links on purpose: its ORIGIN then travels with
	# them, which is what keeps it on its pin, while _aim overrides only its
	# rotation. Lifting it out left the origin standing still and the rod
	# drifted 0.44 m off the pin.
	# The rod end rides its own pin, so it is lifted off the guide links and
	# planted on the knuckle every frame. Left parented to the links, aiming
	# those links swung its origin up to 0.64 m away from the pin it is
	# supposed to be sitting on.
	var bucket_rod: Node3D = barrels["Cyl_Bucket_Rod"]
	if guide_links != null and hlink != null and bucket_rod != null 			and bucket_rod.get_parent() == guide_links:
		var keep := bucket_rod.global_transform
		guide_links.remove_child(bucket_rod)
		guide_links.get_parent().add_child(bucket_rod)
		bucket_rod.global_transform = keep
		followers.append({"part": bucket_rod, "pin": hlink})
	_register_cylinder(barrels["Cyl_Bucket_Barrel"],
		pins["Pin_Bucket_Base"],
		bucket_rod,
		hlink if hlink != null else pins["Pin_HLink_Q"])
	# The guide links swing on the arm and hold the knuckle, so they are
	# aimed at it the same way a barrel is aimed at its rod's pin.
	if guide_links != null and hlink != null:
		linkage.append({"part": guide_links, "target": hlink,
			"sign": _axis_sign(guide_links),
			"rest": guide_links.global_position.distance_to(hlink.global_position)})
	_register_cylinder(barrels["Cyl_Swing_Barrel"], pins["Pin_Swing_Base"],
		barrels["Cyl_Swing_Rod"], pins["Pin_Swing_Rod"])
	_register_cylinder(barrels["Cyl_Blade_Barrel"], pins["Pin_Blade_Base"],
		barrels["Cyl_Blade_Rod"], pins["Pin_Blade_Rod"])
	# Seated operator station. The modelled cab interior is not split into
	# separate lever nodes, so the camera works and the levers stay static.
	cab = preload("res://landworks/scripts/detailed_cab.gd").new()
	cab.name = "DetailedOperatorStation"
	cab.EYE_OVERRIDE = Vector3(-0.58, 1.90, -0.05)
	excavator.upper.add_child(cab)
	cab.attach(upper_swing)
	bucket_fill = MeshInstance3D.new()
	bucket_fill.name = "ActualStoredSoilVisual"
	bucket_fill.visible = false
	excavator.bucket.add_child(bucket_fill)
	# Grain, colour and working dirt. Every one of the model's 28 materials is
	# a flat untextured colour, which is what makes a well-shaded machine
	# still read as a toy.
	#
	# The SPLIT matters as much as the dirt. The concept art is not one orange
	# machine: it is a bright orange upper standing against a near-black
	# undercarriage and blade, with a rust-stained bucket, and the teeth the
	# brightest metal on the whole thing. Grading the image cannot make that
	# separation — each part is tinted before its own dirt goes on.
	var finish := {}
	var dirtied := 0
	var charcoal := Color(0.16, 0.17, 0.18)
	var oxide := Color(0.33, 0.21, 0.13)
	# These levels set how far up the machine the mud reaches, and they were
	# cut for a machine that had only a flat grime lerp. Now that the dirt is
	# spatter the same numbers read far cleaner than they did, because a
	# level of 0.16 caps the mud at 20 per cent opacity and ochre at 20 per
	# cent over orange is nothing at all. The concept has flecks well up the
	# boom and across the upper, so the top of the machine comes up while
	# the undercarriage and bucket, which were already right, stay put.
	for job in [[excavator.undercarriage, 0.88, charcoal, 0.55],
			[excavator.bucket, 0.70, oxide, 0.40],
			[excavator.stick, 0.58, charcoal, 0.10],
			[excavator.boom, 0.46, charcoal, 0.06],
			[excavator.upper, 0.34, charcoal, 0.0]]:
		var body: Node3D = job[0]
		if is_instance_valid(body):
			dirtied += FINISH.apply(body, float(job[1]), finish,
				job[2], float(job[3]))
	var blade_part: Node3D = excavator.get("dozer_blade")
	if blade_part != null:
		dirtied += FINISH.apply(blade_part, 0.80, finish, charcoal, 0.50)
	print("MACHINE_FINISH surfaces=", dirtied, " materials=", finish.size())

# Carried soil drawn inside the bucket shell. The volume comes from the soil
# solver's own inventory; this only draws it.
func update_bucket_fill(volume_m3: float, soil_type: String) -> void:
	if bucket_fill == null:
		return
	var level := clampi(int(round(volume_m3 / 0.24 * 24.0)), 0, 24)
	if level == fill_step and soil_type == fill_material:
		return
	fill_step = level
	fill_material = soil_type
	bucket_fill.visible = level > 0
	if level == 0:
		return
	var fill := float(level) / 24.0
	var box := BoxMesh.new()
	box.size = Vector3(0.58, 0.30 * fill, 0.52)
	bucket_fill.mesh = box
	# Sit the load on the bucket floor, between the pin and the tooth tip.
	bucket_fill.position = Vector3(0.0, -0.26 + 0.15 * fill, -0.44)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#6b5636") if soil_type == "clay" else Color("#7d7566")
	material.roughness = 0.95
	bucket_fill.material_override = material

func attach_trailer(unit: Node3D) -> void:
	trailer = unit
	trailer_root = _instantiate(TRAILER_GLB)
	if trailer_root == null:
		return
	var chassis := _find(trailer_root, "Chassis")
	var tray := _find(trailer_root, "Tray_Pivot")
	# Taken before the chassis is reparented; these move with it, and the
	# references stay good.
	var model_wheels := [_find(trailer_root, "Wheel_L"), _find(trailer_root, "Wheel_R")]
	_hide_primitive_art(trailer)
	_bind(chassis, trailer)
	# The trailer still rolled on the procedural tyres: they were never hidden,
	# and the modelled wheels were left rigid inside the chassis so they could
	# not turn. Move each modelled wheel onto the root the trailer already
	# rolls, which is built left first at -HALF_TRACK, matching Wheel_L.
	var spinners: Array = trailer.get("wheel_visuals")
	if spinners != null:
		for index in range(mini(model_wheels.size(), spinners.size())):
			_hide_all_meshes(spinners[index])
			var fitted := _bind_spinning(model_wheels[index], spinners[index])
			if fitted != null:
				wheel_art.append(fitted)
	var tray_body: Node3D = trailer.get("tray")
	if tray_body != null:
		_hide_primitive_art(tray_body)
		tray_art = _bind(tray, tray_body)
	else:
		tray_art = _bind(tray, trailer, Vector3(0.0, 0.725, 0.84))

# Bucket tooth tip in the bucket body's own frame: the real cutting edge the
# soil solver should use, rather than a radial point on the pivot circle.
func bucket_tip_local() -> Vector3:
	if bucket_tip == null or excavator == null:
		return Vector3.ZERO
	return excavator.bucket.to_local(bucket_tip.global_position)

func advance_tracks(left_speed: float, right_speed: float, delta: float) -> void:
	track_phase[0] = fposmod(track_phase[0] + left_speed * delta, TRACK_LOOP)
	track_phase[1] = fposmod(track_phase[1] + right_speed * delta, TRACK_LOOP)
	_update_track_transforms()

func _physics_process(delta: float) -> void:
	_aim_cylinders()
	if excavator == null or track_shoes.is_empty():
		return
	if cab != null:
		cab.commands = excavator.cab_commands
	# Shoe travel comes from the measured body point velocity, including the
	# differential yaw term, so the tracks reverse and pivot with real motion.
	var under: RigidBody3D = excavator.undercarriage
	var forward: Vector3 = -under.global_basis.z.normalized()
	for index in range(2):
		var side := -1.0 if index == 0 else 1.0
		var arm: Vector3 = under.global_basis * Vector3(side * TRACK_GAUGE_HALF, 0.23, 0)
		var velocity: Vector3 = under.linear_velocity + under.angular_velocity.cross(arm)
		track_phase[index] = fposmod(track_phase[index] + velocity.dot(forward) * delta, TRACK_LOOP)
	_update_track_transforms()

# The same grain and dirt for the farm machines. Without this the excavator
# is the only thing in the yard with any surface to it, and the tractor
# beside it reads as the toy the excavator used to be.
#
# Lighter than the digger: a tractor works the same ground but does not live
# with its running gear buried in it. The trailer gets more, because it does.
func finish_farm_machines(farm_tractor: Node3D, farm_trailer: Node3D) -> int:
	var finish := {}
	var touched := 0
	var jobs := [[farm_tractor, 0.22]]
	if farm_trailer != null:
		jobs.append([farm_trailer, 0.44])
		var tray: Node3D = farm_trailer.get("tray")
		if tray != null:
			jobs.append([tray, 0.52])
	for job in jobs:
		var body: Node3D = job[0]
		if is_instance_valid(body):
			touched += FINISH.apply(body, float(job[1]), finish)
	print("FARM_FINISH surfaces=", touched, " materials=", finish.size())
	return touched

func report() -> String:
	return "RIGGED_ART parts=%d missing=%d shoes=%d cylinders=%d" % [
		bound_parts, missing_parts.size(), SHOES_PER_SIDE * 2, cylinders.size()]
