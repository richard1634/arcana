extends MultiMeshInstance3D

@export var ground_size = Vector2(100, 100)
@export var grass_density = 100
@export var min_height = 3.0
@export var max_height = 5.0
@export var random_seed = 12345

func _ready():
	print("Grass generator starting...")
	setup_grass_mesh()
	setup_grass_positions()
	print("Grass generator complete - ", multimesh.instance_count, " blades")

func setup_grass_mesh():
	var mesh = ArrayMesh.new()
	var verts = PackedVector3Array()
	var uv_coords = PackedVector2Array()
	var norm_data = PackedVector3Array()
	var idx_data = PackedInt32Array()

	var width = 0.2
	var height = 4.0

	verts.push_back(Vector3(-width/2, 0, 0))
	verts.push_back(Vector3(width/2, 0, 0))
	verts.push_back(Vector3(width/2, height, 0))
	verts.push_back(Vector3(-width/2, height, 0))

	uv_coords.push_back(Vector2(0, 0))
	uv_coords.push_back(Vector2(1, 0))
	uv_coords.push_back(Vector2(1, 1))
	uv_coords.push_back(Vector2(0, 1))

	for j in range(4):
		norm_data.push_back(Vector3(0, 0, 1))

	idx_data = [0, 1, 2, 2, 3, 0]

	var mesh_data = []
	mesh_data.resize(Mesh.ARRAY_MAX)
	mesh_data[Mesh.ARRAY_VERTEX] = verts
	mesh_data[Mesh.ARRAY_TEX_UV] = uv_coords
	mesh_data[Mesh.ARRAY_NORMAL] = norm_data
	mesh_data[Mesh.ARRAY_INDEX] = idx_data

	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh_data)
	multimesh.mesh = mesh
	print("Mesh created successfully")

func setup_grass_positions():
	if not multimesh:
		return

	var rng = RandomNumberGenerator.new()
	rng.seed = random_seed
	multimesh.instance_count = grass_density

	for idx in range(grass_density):
		var pos_x = rng.randf_range(-ground_size.x/2 + 2, ground_size.x/2 - 2)
		var pos_z = rng.randf_range(-ground_size.y/2 + 2, ground_size.y/2 - 2)
		var pos_y = 0.0

		var rot = rng.randf_range(0, TAU)
		var scale_val = rng.randf_range(min_height, max_height)
		var scale_vec = Vector3(scale_val, scale_val, scale_val)

		var xform = Transform3D()
		xform = xform.rotated(Vector3.UP, rot)
		xform = xform.scaled(scale_vec)
		xform.origin = Vector3(pos_x, pos_y, pos_z)

		multimesh.set_instance_transform(idx, xform)

		var custom = Color(
			rng.randf_range(-0.2, 0.2),
			rng.randf_range(-0.2, 0.2),
			rng.randf_range(0.8, 1.2),
			1.0
		)
		multimesh.set_instance_custom_data(idx, custom)
