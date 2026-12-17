extends Node3D
## V2L 60-inch deck VFX. From the B7100 mowing effects pack 1.0; the one
## change is a local renamed from `load`, which shadowed the global function.
## V2L 60-inch deck VFX. Attach to a stable scene node, not a blade.
## State comes from gameplay; this never changes vehicle physics or terrain.
class_name B7100MowingFX

signal cut_swept(from_world: Vector3, to_world: Vector3, width_m: float, height_m: float)
@export var max_clippings := 384
@export var max_dust := 96
@export var max_litter := 160
@export var quality := 1.0
@export var wind_world := Vector3(0.35, 0.0, 0.12)
@export var animate_rotors := true

var deck: Node3D
var ground_height: Callable # optional: (x: float,z: float) -> float (world Y)
var pto_on := false
var deck_down := false
var grass_load := 0.0 # fresh, uncut material at current cutting strip, 0..1
var dryness := 0.0 # 0 wet, 1 dry/bare soil
var travel_velocity := Vector3.ZERO
var cut_height := 0.055
var _rpm := 0.0
var _rotors: Array[Node3D] = []
var _chute: Node3D
var _last_cut := Vector3.ZERO
var _has_last := false
var _rng := RandomNumberGenerator.new()
var _grass: Array[Dictionary] = []
var _dust: Array[Dictionary] = []
var _litter: Array[Dictionary] = []
var _batches: Array[MultiMeshInstance3D] = []
var _carry := [0.0, 0.0, 0.0]
var _clock := 0.0

func _ready() -> void:
	_rng.seed = 710060
	var blade := QuadMesh.new()
	blade.size = Vector2(1.0, 1.0)
	blade.material = _material(false)
	var cloud := QuadMesh.new()
	cloud.size = Vector2(1.0, 1.0)
	cloud.material = _material(true)
	_batches.append(_batch(blade, maxi(1, max_clippings)))
	_batches.append(_batch(cloud, maxi(1, max_dust)))
	_batches.append(_batch(blade, maxi(1, max_litter)))

func _material(dust: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = preload("dust_soft.png") if dust else preload("grass_chip.png")
	return mat

func _batch(mesh: Mesh, capacity: int) -> MultiMeshInstance3D:
	var batch := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = capacity
	mm.visible_instance_count = 0
	batch.multimesh = mm
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(batch)
	batch.top_level = true
	batch.global_transform = Transform3D.IDENTITY
	return batch

## Pass the instance of b7100_mower_60in.glb, body-relative origin as in V2L.
func bind_deck(new_deck: Node3D) -> void:
	deck = new_deck
	_rotors.clear()
	_chute = null
	_has_last = false
	_carry = [0.0, 0.0, 0.0]
	if not is_instance_valid(deck):
		pto_on = false
		return
	_chute = deck.find_child("deck_chute", true, false) as Node3D
	for name_ in ["deck_blade_1", "deck_blade_2", "deck_blade_3", "deck_pulley_1", "deck_pulley_2", "deck_pulley_3"]:
		var node := deck.find_child(name_, true, false) as Node3D
		if is_instance_valid(node):
			_rotors.append(node)

func set_work_state(enabled: bool, lowered: bool, velocity_world: Vector3, fresh_grass: float, dry_soil: float, height_m: float = 0.055) -> void:
	pto_on = enabled
	deck_down = lowered
	travel_velocity = velocity_world
	grass_load = clampf(fresh_grass, 0.0, 1.0)
	dryness = clampf(dry_soil, 0.0, 1.0)
	cut_height = maxf(0.01, height_m)

func clear_for_teleport() -> void:
	_grass.clear()
	_dust.clear()
	_litter.clear()
	_has_last = false
	_carry = [0.0, 0.0, 0.0]
	for b in _batches:
		b.multimesh.visible_instance_count = 0

func _ground(p: Vector3, fallback: float) -> float:
	if ground_height.is_valid():
		return float(ground_height.call(p.x, p.z))
	return fallback

func _count(rate: float, dt: float, idx: int) -> int:
	_carry[idx] += maxf(0.0, rate) * clampf(quality, 0.0, 1.0) * dt
	var n := mini(64, int(_carry[idx]))
	_carry[idx] -= n
	return n

func _process(delta: float) -> void:
	var dt := minf(delta, 0.05)
	_clock += dt
	var valid := is_instance_valid(deck)
	_rpm = move_toward(_rpm, 2600.0 if valid and pto_on else 0.0, dt * (2000.0 if pto_on else 1300.0))
	if animate_rotors and valid:
		for rotor in _rotors:
			if is_instance_valid(rotor):
				rotor.rotate_object_local(Vector3.UP, fposmod(_rpm * TAU / 60.0 * dt, TAU))
	var speed := Vector2(travel_velocity.x, travel_velocity.z).length()
	var cutting := valid and pto_on and deck_down and _rpm > 850.0 and speed > 0.06
	if valid:
		var centre := deck.to_global(Vector3(0.0, -0.4533, 0.0))
		if cutting:
			if _has_last and centre.distance_to(_last_cut) > 0.01 and centre.distance_to(_last_cut) < 1.0:
				cut_swept.emit(_last_cut, centre, 1.524, cut_height)
				_last_cut = centre
			elif not _has_last or centre.distance_to(_last_cut) >= 1.0:
				_last_cut = centre
			_has_last = true
		else:
			_has_last = false
			_carry = [0.0, 0.0, 0.0]
		if cutting:
			_emit(dt, speed, centre)
	# Existing airborne particles finish their flight even when the deck is removed.
	_step(_grass, dt, 0)
	_step(_dust, dt, 1)
	_step(_litter, dt, 2)
	if _batches.size() == 3:
		_draw(_grass, _batches[0], 0)
		_draw(_dust, _batches[1], 1)
		_draw(_litter, _batches[2], 2)

func _emit(dt: float, speed: float, centre: Vector3) -> void:
	var spin := _rpm / 2600.0
	var feed := grass_load * minf(speed / 1.4, 1.6)
	var outlet := deck.to_global(Vector3(1.035, -0.4253, 0.0))
	var direction := deck.global_basis.x.normalized()
	var rear := deck.global_basis.z.normalized()
	if is_instance_valid(_chute):
		outlet = _chute.to_global(Vector3(0.22, -0.059, 0.0))
		direction = _chute.global_basis.x.normalized()
		rear = _chute.global_basis.z.normalized()
	var fallback := centre.y - cut_height
	var burst := 0.90 + 0.10 * sin(_clock * 18.0)
	for i in _count(210.0 * feed * spin * burst, dt, 0):
		if _grass.size() >= max_clippings:
			break
		var p := outlet + rear * _rng.randf_range(-0.16, 0.16)
		var v := direction * _rng.randf_range(2.4, 5.5) * spin + rear * _rng.randf_range(-0.6, 1.25) + Vector3.UP * _rng.randf_range(0.8, 2.1) + travel_velocity
		var wet := 1.0 - dryness
		var tint := Color(0.33 + dryness * 0.39, 0.53 + wet * 0.12, 0.14 + dryness * 0.24, 1.0).lerp(Color(0.76, 0.79, 0.34), _rng.randf() * 0.5)
		_grass.append(_particle(p, v, _rng.randf_range(0.40, 0.95), _rng.randf_range(0.045, 0.105) * (1.0 + wet * 0.3), tint, fallback))
	# Fine soil lofts from the skirt and chute; no thick black exhaust-like plume.
	for i in _count(68.0 * dryness * (0.35 + 0.65 * minf(speed / 1.4, 1.0)) * spin, dt, 1):
		if _dust.size() >= max_dust:
			break
		var p := centre + direction * _rng.randf_range(-0.65, 0.85) + rear * _rng.randf_range(0.18, 0.40)
		p.y = _ground(p, fallback) + _rng.randf_range(0.025, 0.085)
		var v := direction * _rng.randf_range(0.15, 0.9) + rear * _rng.randf_range(0.2, 1.0) + Vector3.UP * _rng.randf_range(0.18, 0.48) + travel_velocity * 0.45
		_dust.append(_particle(p, v, _rng.randf_range(0.9, 1.8), _rng.randf_range(0.25, 0.48), Color(0.85, 0.72, 0.52, 0.42), fallback))

func _particle(p: Vector3, v: Vector3, life: float, size: float, tint: Color, floor_: float) -> Dictionary:
	return {"p":p, "v":v, "age":0.0, "life":life, "s":size, "c":tint, "floor":floor_, "rot":_rng.randf_range(-PI, PI), "turn":_rng.randf_range(-12.0, 12.0)}

func _step(pool: Array[Dictionary], dt: float, kind: int) -> void:
	for i in range(pool.size() - 1, -1, -1):
		var a := pool[i]
		a.age += dt
		if a.age >= a.life:
			pool.remove_at(i)
			continue
		if kind != 2:
			var drag := 1.7 if kind == 0 else 0.95
			var gravity := -6.8 if kind == 0 else 0.10
			var v: Vector3 = a.v
			v += (Vector3.UP * gravity + (wind_world - v) * drag) * dt
			var p: Vector3 = a.p + v * dt
			var floor_ := _ground(p, a.floor)
			if kind == 0 and p.y <= floor_ + 0.012 and v.y < 0.0:
				if _litter.size() < max_litter and _rng.randf() < 0.45:
					p.y = floor_ + 0.014
					var c: Color = a.c
					_litter.append(_particle(p, Vector3.ZERO, _rng.randf_range(3.0, 5.0), a.s, c.darkened(0.10), floor_))
				pool.remove_at(i)
				continue
			p.y = maxf(p.y, floor_ + 0.014)
			a.p = p
			a.v = v
			a.rot += a.turn * dt

func _draw(pool: Array[Dictionary], batch: MultiMeshInstance3D, kind: int) -> void:
	var mm := batch.multimesh
	var n := mini(pool.size(), mm.instance_count)
	var cam := get_viewport().get_camera_3d()
	var view_basis := cam.global_basis.orthonormalized() if is_instance_valid(cam) else Basis.IDENTITY
	for i in n:
		var a := pool[i]
		var t: float = a.age / a.life
		var c: Color = a.c
		var s: float = a.s
		var b := Basis.IDENTITY
		if kind == 1:
			s *= 1.0 + 2.4 * t
			c.a *= smoothstep(0.0, 0.12, t) * pow(1.0 - t, 1.45)
			b = view_basis.rotated(view_basis.z, a.rot).scaled(Vector3(s, s, s))
		elif kind == 2:
			c.a *= 1.0 - smoothstep(0.65, 1.0, t)
			b = Basis(Vector3.UP, a.rot) * Basis(Vector3.RIGHT, -PI * 0.5)
			b = b.scaled(Vector3(s, s, s))
		else:
			c.a *= 1.0 - smoothstep(0.78, 1.0, t)
			b = view_basis.rotated(view_basis.z, a.rot).scaled(Vector3(s, s, s))
		mm.set_instance_transform(i, Transform3D(b, a.p))
		mm.set_instance_color(i, c)
	mm.visible_instance_count = n
