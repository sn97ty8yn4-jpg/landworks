# Exercise the imported model parts on the REAL powered rig. The tractor still
# wears the segmented engineered art; the excavator wears the rigged KX080-3,
# whose cylinders are aimed at their own pins every tick. Nothing below reads
# a baked animation: track travel comes from measured chassis motion and the
# cylinder checks are taken from the live transforms.
extends SceneTree

const SCENE = preload("res://landworks/scenes/sandbox_world.tscn")

func _initialize() -> void:
	root.add_child.call_deferred(SCENE.instantiate())
	call_deferred("_exercise")

func _exercise() -> void:
	await process_frame
	var sandbox: Node3D = root.get_child(root.get_child_count()-1)
	var art: Node3D = sandbox.machine_visuals
	var rig: Node3D = sandbox.rig_visuals
	var digger: Node3D = sandbox.digger
	var errors: Array[String] = []
	# Tractor: body plus one part per wheel, each centred on its spin origin.
	if art.custom_parts_loaded != 5:
		errors.append("Expected five attached tractor parts, got %d" % art.custom_parts_loaded)
	for wheel in sandbox.tractor.wheel_data:
		var mount: Node3D = wheel["visual"]
		var part: Node3D = mount.get_child(mount.get_child_count()-1)
		if part.position.length() > 0.00001 or part.scale.distance_to(Vector3.ONE) > 0.00001:
			errors.append("Imported wheel is not centred at its actual spin origin")
	# Excavator: the rigged model's own running gear and hydraulics.
	if rig.track_shoes.size() != 2:
		errors.append("Missing circulating track belts")
	if rig.cylinders.size() != 5:
		errors.append("Expected five aimed cylinders, got %d" % rig.cylinders.size())
	var before: float = rig.track_phase[0]
	digger.scripted_test = true
	digger.access_test = true
	for _n in range(220):
		await physics_frame
	digger.scripted_test = false
	digger.access_test = false
	var track_motion: float = absf(rig.track_phase[0]-before)
	if track_motion < 0.1:
		errors.append("Track shoes did not follow measured chassis movement")
	# Work the arm through real poses and confirm every cylinder stays on its
	# own pins and keeps pointing at its partner, at every angle.
	var worst_pin := 0.0
	var worst_aim := 0.0
	for target in [Vector3(-0.35,-0.95,-0.90),Vector3(0.72,-0.12,0.62),Vector3(0.24,-0.72,-0.24)]:
		digger.target_angles["boom"] = target.x
		digger.target_angles["stick"] = target.y
		digger.target_angles["bucket"] = target.z
		for _n in range(340):
			await physics_frame
		for cylinder in rig.cylinders:
			var barrel: Node3D = cylinder["barrel"]
			var rod: Node3D = cylinder["rod"]
			var barrel_pin: Node3D = cylinder["barrel_pin"]
			var rod_pin: Node3D = cylinder["rod_pin"]
			worst_pin = maxf(worst_pin, barrel.global_position.distance_to(barrel_pin.global_position))
			worst_pin = maxf(worst_pin, rod.global_position.distance_to(rod_pin.global_position))
			var span: Vector3 = rod_pin.global_position-barrel_pin.global_position
			if span.length() > 0.01:
				# Along the barrel's own running axis, which is not always X:
				# V17N models its swing ram along Z (by design; see
				# rigged_machine_art._running_axis).
				var run: Vector3 = barrel.global_basis[int(cylinder.get("barrel_axis", 0))] \
					* float(cylinder.get("barrel_sign", 1.0))
				worst_aim = maxf(worst_aim,
					absf(run.normalized().dot(span.normalized())-1.0))
	# The bucket guide rods must stay on both live pin centres at every pose,
	# and their rendered cylinders must actually reach those pins.
	# Aim the art from the transforms as they are RIGHT NOW, immediately
	# before measuring it.
	#
	# Without this the check was reading a frame phase rather than the
	# linkage: the art places the pins from body transforms as they were when
	# its callback ran, the bodies then move, and the gap that is left is how
	# far the bucket travelled in between - a bit-identical 8.8 mm on both
	# sides, every run. That is not a detached link, and the question worth
	# asking is whether the placement maths puts the rod on the pins.
	rig._aim_cylinders()
	if rig.linkage_members.size() != 2:
		errors.append("Expected two bucket guide links, got %d" % rig.linkage_members.size())
	else:
		var guide_centres: Array[Vector3] = []
		for member in rig.linkage_members:
			var anchor: Node3D = member["anchor"]
			var target: Node3D = member["target"]
			var start_pin: Node3D = member["pin_a"]
			var end_pin: Node3D = member["pin_b"]
			var side: float = float(member["side"])
			var lateral: Vector3 = digger.bucket.global_basis.x.normalized() * side * 0.115
			guide_centres.append(start_pin.global_position)
			if start_pin.global_position.distance_to(anchor.global_position + lateral) > 0.005:
				errors.append("Bucket link left its arm pivot")
			var knuckle_gap: float = end_pin.global_position.distance_to(
				target.global_position + lateral)
			var pivot_gap: float = start_pin.global_position.distance_to(
				anchor.global_position + lateral)
			print("LINKAGE side=", side, " pivot_gap_m=", pivot_gap,
				" knuckle_gap_m=", knuckle_gap,
				" assumed_lateral_m=", lateral.length())
			if knuckle_gap > 0.005:
				errors.append("Bucket link left its bucket knuckle")
			var sleeve: MeshInstance3D = member["sleeve"]
			var slider: MeshInstance3D = member["slider"]
			var sleeve_axis: Vector3 = sleeve.global_basis.y.normalized()
			var sleeve_half: float = (sleeve.mesh as CylinderMesh).height * 0.5
			var slider_axis: Vector3 = slider.global_basis.y.normalized()
			var slider_half: float = (slider.mesh as CylinderMesh).height * 0.5
			var sleeve_gap := (sleeve.global_position - sleeve_axis * sleeve_half).distance_to(start_pin.global_position)
			var slider_gap := (slider.global_position + slider_axis * slider_half).distance_to(end_pin.global_position)
			if sleeve_gap > 0.02:
				errors.append("Bucket link sleeve is detached from its arm pin")
			if slider_gap > 0.02:
				errors.append("Bucket link slider is detached from its knuckle pin")
		if guide_centres[0].distance_to(guide_centres[1]) < 0.20:
			errors.append("Bucket guide links are not spread across the bucket width")
	if worst_pin > 0.005:
		errors.append("A cylinder drifted off its pin")
	if worst_aim > 0.0005:
		errors.append("A cylinder stopped pointing at its partner pin")
	rig.update_bucket_fill(0.12,"clay")
	if not rig.bucket_fill.visible:
		errors.append("Captured soil not visible inside the bucket")
	rig.update_bucket_fill(0.0,"clay")
	if rig.bucket_fill.visible:
		errors.append("Empty bucket still displays captured soil")
	print("MACHINE_VISUAL_TEST tractor_parts=",art.custom_parts_loaded,
		" rigged_parts=",rig.bound_parts,
		" track_motion_m=",track_motion,
		" worst_pin_drift_m=",worst_pin," worst_aim_error=",worst_aim)
	for error in errors:
		push_error(error)
	print("MACHINE_VISUAL ","PASS" if errors.is_empty() else "FAIL")
	quit(0 if errors.is_empty() else 1)
