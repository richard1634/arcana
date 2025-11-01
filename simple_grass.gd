extends Node3D

func _ready():
	print("=== SIMPLE GRASS TEST ===")
	
	# Remove test cube - we know rendering works now
	print("Starting grass generation...")
	
	# Create grass material - Ghibli style
	var grass_mat = StandardMaterial3D.new()
	grass_mat.albedo_color = Color(0.3, 0.6, 0.2)  # Natural grass green
	grass_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	grass_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	
	# Create grass blade mesh (quad)
	var grass_mesh = ArrayMesh.new()
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	
	var vertices = PackedVector3Array([
		Vector3(-0.05, 0, 0),
		Vector3(0.05, 0, 0),
		Vector3(0.05, 1.5, 0),
		Vector3(-0.05, 1.5, 0)
	])
	
	var normals = PackedVector3Array([
		Vector3(0, 0, 1),
		Vector3(0, 0, 1),
		Vector3(0, 0, 1),
		Vector3(0, 0, 1)
	])
	
	var uvs = PackedVector2Array([
		Vector2(0, 0),
		Vector2(1, 0),
		Vector2(1, 1),
		Vector2(0, 1)
	])
	
	var indices = PackedInt32Array([0, 1, 2, 2, 3, 0])
	
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	
	grass_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	
	print("Creating ", 500, " grass blades...")
	
	# Create many grass blades
	for i in range(500):
		var grass_blade = MeshInstance3D.new()
		grass_blade.mesh = grass_mesh
		grass_blade.material_override = grass_mat
		
		# Random position across the platform
		var x = randf_range(-45, 45)
		var z = randf_range(-45, 45)
		grass_blade.position = Vector3(x, 0, z)
		
		# Random rotation and scale
		grass_blade.rotation.y = randf_range(0, TAU)
		var scale = randf_range(0.8, 1.5)
		grass_blade.scale = Vector3(scale, scale, scale)
		
		add_child(grass_blade)
	
	print("Created 500 grass blades across the platform")
	print("=== GRASS SETUP COMPLETE ===")
