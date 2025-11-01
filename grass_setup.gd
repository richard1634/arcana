extends MultiMeshInstance3D

@export var ground_size = Vector2(100, 100)
@export var grass_density = 100
@export var min_height = 3.0
@export var max_height = 5.0
@export var random_seed = 12345

func _ready():
	print("Grass setup starting...")
	create_grass_mesh()
	randomize_positions()
	print("Grass setup complete - ", multimesh.instance_count, " blades created")

func create_grass_mesh():
	var mesh = ArrayMesh.new()
	var vertices = PackedVector3Array()
	var uvs = PackedVector2Array()
	var normals = PackedVector3Array()
	var indices = PackedInt32Array()

	var blade_width = 0.2
	var blade_height = 4.0

	vertices.append(Vector3(-blade_width/2, 0, 0))
	vertices.append(Vector3(blade_width/2, 0, 0))
	vertices.append(Vector3(blade_width/2, blade_height, 0))
	vertices.append(Vector3(-blade_width/2, blade_height, 0))

	uvs.append(Vector2(0, 0))
	uvs.append(Vector2(1, 0))
	uvs.append(Vector2(1, 1))
	uvs.append(Vector2(0, 1))

	for i in range(4):
		normals.append(Vector3(0, 0, 1))

	indices = [0, 1, 2, 2, 3, 0]

	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices

	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	print("Mesh surface created - ", vertices.size(), " vertices")

	multimesh.mesh = mesh
	print("Assigned mesh to multimesh")

func randomize_positions():
	if not multimesh:
		return

	var rng = RandomNumberGenerator.new()
	rng.seed = random_seed

	multimesh.instance_count = grass_density

	for i in range(grass_density):
		var x = rng.randf_range(-ground_size.x/2 + 2, ground_size.x/2 - 2)
		var z = rng.randf_range(-ground_size.y/2 + 2, ground_size.y/2 - 2)
		var y = 0.0

		var rotation_y = rng.randf_range(0, TAU)

		var scale_factor = rng.randf_range(min_height, max_height)
		var scale = Vector3(scale_factor, scale_factor, scale_factor)

		var transform = Transform3D()
		transform = transform.rotated(Vector3.UP, rotation_y)
		transform = transform.scaled(scale)
		transform.origin = Vector3(x, y, z)

		multimesh.set_instance_transform(i, transform)

		var custom_data = Color(
			rng.randf_range(-0.2, 0.2),
			rng.randf_range(-0.2, 0.2),
			rng.randf_range(0.8, 1.2),
			1.0
		)
		multimesh.set_instance_custom_data(i, custom_data)