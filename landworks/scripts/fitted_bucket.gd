# Fits the downloaded GP bucket onto the machine's own bucket body.
#
# The rigged machine's modelled bucket is a plain shell with no teeth, no
# side cutters and no wear plates. This drops a properly modelled bucket in
# its place — dark steel shell, four bolt-on teeth, side cutters, pin bosses
# — and lines it up with the geometry the digging code already uses, so what
# you see cutting is where the machine actually cuts.
#
# "Buckets excavator" by Alloyzy, CC-BY-4.0. Full credit in
# vendor/licenses/buckets_alloyzy.txt, which has to travel with the game.
#
# Nothing here is collision geometry. The bucket's collision shell and its
# cutting edge are untouched, so every dig measurement still refers to the
# same physical bucket.
extends RefCounted

# Landmarks measured off the downloaded model in its own space, by material:
# the teeth and side cutters are the one yellow material, which gives the
# cutting end, and the mount ears are the grey group at the far end. The
# model is CAD output in centimetre-ish units, hence the numbers.
const MODEL_PIN := Vector3(-1.09, 23.47, 0.0)
const MODEL_TOOTH := Vector3(-24.68, -27.83, 0.0)
const MODEL_WIDTH := 32.126

# Fits `pack` onto `body` so that the model's pin sits on the body's origin —
# which IS the bucket pin — and its teeth reach the body's tooth point.
#
# The scale is deliberately NOT uniform. Matched on width alone the bucket
# comes out 1.14 m from pin to tooth against the machine's 0.94 m, so the
# teeth would sit 200 mm beyond where the game digs; matched on length alone
# it comes out 0.54 m wide against a 0.65 m cut. Width and length are
# therefore scaled separately — 1.21:1, which on a bucket reads as slightly
# stubbier and nothing more — so that both the cutting width and the tooth
# position are honest.
static func fit(pack: PackedScene, body: Node3D, tooth: Vector3,
		width: float) -> Node3D:
	var instance: Node3D = pack.instantiate()
	var along: Vector3 = MODEL_TOOTH - MODEL_PIN
	var length_scale: float = tooth.length() / along.length()
	var width_scale: float = width / MODEL_WIDTH
	# The model's width lies on its Z and its length in its XY plane, so the
	# two scales are axis-aligned in model space and introduce no shear.
	var scaling := Basis(Vector3(length_scale, 0.0, 0.0),
		Vector3(0.0, length_scale, 0.0), Vector3(0.0, 0.0, width_scale))
	# Build the rotation from the two frames rather than hard-coding angles,
	# so refining a landmark above carries straight through to the fit.
	var from_length: Vector3 = (scaling * along).normalized()
	var from_width: Vector3 = (scaling * Vector3.BACK).normalized()
	var from_frame := Basis(from_length, from_width,
		from_length.cross(from_width).normalized())
	var to_length: Vector3 = tooth.normalized()
	var to_width := Vector3.RIGHT
	var to_frame := Basis(to_length, to_width,
		to_length.cross(to_width).normalized())
	var placing: Basis = to_frame * from_frame.inverse() * scaling
	instance.transform = Transform3D(placing, -(placing * MODEL_PIN))
	body.add_child(instance)
	return instance
