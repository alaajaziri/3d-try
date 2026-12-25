extends RefCounted
# A football shirt for the cartoon skeleton, built in code and skinned to its bones,
# so it bends with every pose in skeleton_anim.gd.
# Skeleton space is in centimetres: +X = the model's left, +Y = front, -Z = up.

const SIDES := 32

# torso rings, bottom to top: [height, half width, front, back, is trim from the ring below]
const TORSO := [
	[90.0, 47.0, 31.0, -42.0, false],
	[96.0, 46.0, 31.0, -42.0, true],
	[105.0, 44.0, 34.0, -43.0, false],
	[120.0, 49.0, 38.0, -44.0, false],
	[135.0, 49.0, 38.0, -45.0, false],
	[148.0, 50.0, 36.0, -47.0, false],
	[160.0, 52.0, 34.0, -47.0, false],
	[170.0, 52.0, 31.0, -51.0, false],
	[176.0, 44.0, 18.0, -47.0, false],
	[179.0, 22.0, 4.0, -39.0, false],
	[182.0, 17.0, 2.0, -34.0, true],
]

# sleeve rings, bottom to top: [height, centre x, radius, is trim from the ring below]
const SLEEVE := [
	[132.0, 53.0, 14.0, false],
	[137.0, 53.0, 14.0, true],
	[150.0, 53.0, 15.0, false],
	[162.0, 52.0, 16.5, false],
	[170.0, 49.0, 15.0, false],
	[176.0, 43.0, 9.0, false],
	[178.0, 38.0, 1.0, false],
]


# Adds the shirt to a player model and returns it (null if the model has no skeleton).
static func dress(model: Node3D) -> MeshInstance3D:
	var found := model.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		return null
	var skel: Skeleton3D = found[0]
	var cloth := SurfaceTool.new()
	var trim := SurfaceTool.new()
	for st in [cloth, trim]:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for i in range(1, TORSO.size()):
		var st: SurfaceTool = trim if TORSO[i][4] else cloth
		_band(st, _torso_ring(TORSO[i - 1]), _torso_ring(TORSO[i]),
			_torso_weights(skel, TORSO[i - 1][0]), _torso_weights(skel, TORSO[i][0]))

	for side in [["Left", 1.0], ["Right", -1.0]]:
		for i in range(1, SLEEVE.size()):
			var st: SurfaceTool = trim if SLEEVE[i][3] else cloth
			_band(st, _sleeve_ring(SLEEVE[i - 1], side[1]), _sleeve_ring(SLEEVE[i], side[1]),
				_sleeve_weights(skel, side[0], SLEEVE[i - 1][0]), _sleeve_weights(skel, side[0], SLEEVE[i][0]))

	var mesh := ArrayMesh.new()
	for st in [cloth, trim]:
		st.generate_normals()
		st.commit(mesh)

	var shirt := MeshInstance3D.new()
	shirt.name = "Shirt"
	shirt.mesh = mesh
	shirt.skin = skel.create_skin_from_rest_transforms()
	skel.add_child(shirt)
	shirt.set_surface_override_material(0, _material(Color.WHITE))
	shirt.set_surface_override_material(1, _material(Color(0.95, 0.95, 0.95)))
	return shirt


static func paint(shirt: MeshInstance3D, color: Color) -> void:
	(shirt.get_surface_override_material(0) as StandardMaterial3D).albedo_color = color


static func _material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.85
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED   # the inside shows at the hem and cuffs
	return mat


static func _torso_ring(r: Array) -> PackedVector3Array:
	var ring := PackedVector3Array()
	var cy: float = (r[2] + r[3]) * 0.5
	var depth: float = (r[2] - r[3]) * 0.5
	for s in SIDES:
		var a := TAU * s / SIDES
		# slightly squared-off ellipse, like a chest
		var c := signf(cos(a)) * pow(absf(cos(a)), 0.8)
		var n := signf(sin(a)) * pow(absf(sin(a)), 0.8)
		ring.append(Vector3(c * r[1], cy + n * depth, -r[0]))
	return ring


static func _sleeve_ring(r: Array, side: float) -> PackedVector3Array:
	var ring := PackedVector3Array()
	for s in SIDES:
		var a := TAU * s / SIDES
		ring.append(Vector3(side * r[1] + cos(a) * r[2], -7.0 + sin(a) * r[2], -r[0]))
	return ring


# weights are [bone a, bone b, share of bone b]
static func _torso_weights(skel: Skeleton3D, h: float) -> Array:
	if h < 128.0:
		return [skel.find_bone("Joint_Hips"), skel.find_bone("Joint_Spine"), clampf((h - 100.0) / 20.0, 0.0, 1.0)]
	return [skel.find_bone("Joint_Spine"), skel.find_bone("Joint_Spine1"), clampf((h - 135.0) / 20.0, 0.0, 1.0)]


static func _sleeve_weights(skel: Skeleton3D, side: String, h: float) -> Array:
	return [skel.find_bone("Joint_%sArm" % side), skel.find_bone("Joint_%sShoulder" % side),
		clampf((h - 155.0) / 20.0, 0.0, 0.7)]


# one strip of triangles between a lower and an upper ring (clockwise seen from outside)
static func _band(st: SurfaceTool, low: PackedVector3Array, high: PackedVector3Array, w_low: Array, w_high: Array) -> void:
	for s in SIDES:
		var t := (s + 1) % SIDES
		for v in [[low[t], w_low], [high[t], w_high], [high[s], w_high],
				[low[t], w_low], [high[s], w_high], [low[s], w_low]]:
			var w: Array = v[1]
			st.set_bones(PackedInt32Array([w[0], w[1], 0, 0]))
			st.set_weights(PackedFloat32Array([1.0 - w[2], w[2], 0.0, 0.0]))
			st.add_vertex(v[0])
