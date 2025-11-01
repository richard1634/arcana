extends Node3D

@export var grass_count = 5000
@export var spread_area = Vector2(90, 90)
@export var min_height = 0.8
@export var max_height = 1.8

func _ready():
	print("=== WORKING MULTIMESH GRASS ===")
	
	# Create MultiMeshInstance3D
	var mmi = MultiMeshInstance3D.new()
	add_child(mmi)
	
	# Create MultiMesh
	var mm = MultiMesh.new()
	
	# Create grass blade mesh - simple quad
	var grass_mesh = create_grass_blade_mesh()
	
	# Setup MultiMesh
	mm.mesh = grass_mesh
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = grass_count
	
	print("Creating ", grass_count, " grass blades...")
	
	# Position each grass blade
	for i in range(grass_count):
		var t = Transform3D()
		
		# Random position
		var x = randf_range(-spread_area.x/2, spread_area.x/2)
		var z = randf_range(-spread_area.y/2, spread_area.y/2)
		t.origin = Vector3(x, 0, z)
		
		# Random rotation
		t = t.rotated(Vector3.UP, randf_range(0, TAU))
		
		# Random scale (height variation)
		var scale = randf_range(min_height, max_height)
		t = t.scaled(Vector3(1, scale, 1))
		
		mm.set_instance_transform(i, t)
	
	# Assign to instance
	mmi.multimesh = mm
	
	# Create material
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(0.25, 0.55, 0.15)  # Natural grass green
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED  # Render both sides
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	mat.roughness = 0.9
	mmi.material_override = mat
	
	print("Grass MultiMesh created successfully!")
	print("  - Instance count: ", mm.instance_count)
	print("  - Visible: ", mmi.visible)
	print("=== GRASS COMPLETE ===")

func create_grass_blade_mesh() -> ArrayMesh:
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	
	# Grass blade dimensions
	var width = 0.1
	var height = 2.0
	
	# Create a simple quad (4 vertices)
	var vertices = PackedVector3Array([
		Vector3(-width/2, 0, 0),      # Bottom left
		Vector3(width/2, 0, 0),       # Bottom right
		Vector3(width/2, height, 0),  # Top right
		Vector3(-width/2, height, 0)  # Top left
	])
	
	# Normals pointing forward
	var normals = PackedVector3Array([
		Vector3(0, 0, 1),
		Vector3(0, 0, 1),
		Vector3(0, 0, 1),
		Vector3(0, 0, 1)
	])
	
	# UV coordinates
	var uvs = PackedVector2Array([
		Vector2(0, 0),
		Vector2(1, 0),
		Vector2(1, 1),
		Vector2(0, 1)
	])
	
	# Indices for two triangles forming a quad
	var indices = PackedInt32Array([
		0, 1, 2,  # First triangle
		2, 3, 0   # Second triangle
	])
	
	# Assign arrays
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	
	# Create mesh
	var mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	
	return mesh
