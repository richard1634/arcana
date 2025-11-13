extends Node3D

# Configuration
@export var building_count: int = 6
@export var min_distance_from_center: float = 60.0
@export var max_distance_from_center: float = 120.0
@export var placement_seed: int = 98765

# Building size ranges (larger for walkable platforms)
@export var min_width: float = 15.0
@export var max_width: float = 25.0
@export var min_depth: float = 15.0
@export var max_depth: float = 25.0
@export var min_height: float = 6.0
@export var max_height: float = 12.0

# Ramp configuration
@export var enable_ramps: bool = true
@export var ramp_angle_degrees: float = 20.0
@export var ramp_width: float = 6.0

# References
var terrain_generator = null
var buildings: Array[StaticBody3D] = []

func _ready():
	print("=== BUILDING SPAWNER ===")
	
	# Find terrain generator
	terrain_generator = get_parent().get_node_or_null("Terrain/MeshInstance3D")
	if not terrain_generator:
		print("WARNING: No terrain generator found, buildings will be placed at Y=0")
	
	# Wait for terrain to be ready
	await get_tree().process_frame
	await get_tree().process_frame
	
	# Generate and place buildings
	_generate_buildings()
	
	print("Buildings generated: ", buildings.size())

func _generate_buildings():
	var rng = RandomNumberGenerator.new()
	rng.seed = placement_seed
	
	var map_center = Vector2(125.0, 125.0)  # Center of 250x250 map
	var placed_positions: Array[Vector2] = []
	
	var attempts = 0
	var max_attempts = building_count * 30
	
	while buildings.size() < building_count and attempts < max_attempts:
		attempts += 1
		
		# Generate random position on outskirts
		var angle = rng.randf_range(0.0, TAU)
		var distance = rng.randf_range(min_distance_from_center, max_distance_from_center)
		var pos_x = map_center.x + cos(angle) * distance
		var pos_z = map_center.y + sin(angle) * distance
		
		# Ensure within map bounds (with some margin for building size)
		if pos_x < 10 or pos_x > 240 or pos_z < 10 or pos_z > 240:
			continue
		
		# Random building dimensions
		var width = rng.randf_range(min_width, max_width)
		var depth = rng.randf_range(min_depth, max_depth)
		var height = rng.randf_range(min_height, max_height)
		
		# Check if too close to other buildings (based on building size)
		var min_spacing = max(width, depth) * 1.5
		var too_close = false
		for placed_pos in placed_positions:
			if Vector2(pos_x, pos_z).distance_to(placed_pos) < min_spacing:
				too_close = true
				break
		
		if too_close:
			continue
		
		# Get terrain height at this position
		var terrain_height = 0.0
		if terrain_generator and terrain_generator.has_method("get_height_at"):
			terrain_height = terrain_generator.get_height_at(pos_x, pos_z)
		
		# Create building
		var building = _create_building(Vector3(pos_x, terrain_height, pos_z), width, depth, height, rng)
		if building:
			add_child(building)
			buildings.append(building)
			placed_positions.append(Vector2(pos_x, pos_z))
			print("  - Placed building at (", pos_x, ", ", terrain_height, ", ", pos_z, ") size: ", width, "x", depth, "x", height)
			if enable_ramps:
				_add_ramp(building, width, depth, height)

func _create_building(position: Vector3, width: float, depth: float, height: float, rng: RandomNumberGenerator) -> StaticBody3D:
	var building_body = StaticBody3D.new()
	building_body.name = "Building_" + str(buildings.size())
	
	# Create building mesh (rectangular box)
	var building_mesh = _generate_building_mesh(width, depth, height)
	var mesh_instance = MeshInstance3D.new()
	mesh_instance.mesh = building_mesh
	mesh_instance.material_override = _create_building_material()
	building_body.add_child(mesh_instance)
	
	# Create collision shape
	var collision_shape = CollisionShape3D.new()
	var box_shape = BoxShape3D.new()
	box_shape.size = Vector3(width, height, depth)
	collision_shape.shape = box_shape
	building_body.add_child(collision_shape)
	
	# Position building (axis-aligned, no rotation)
	building_body.position = position
	
	return building_body

func _add_ramp(building: StaticBody3D, width: float, depth: float, height: float) -> void:
	var roof_y = building.position.y + height
	var angle_rad = deg_to_rad(ramp_angle_degrees)
	var min_length = 2.0
	var length = max(height / tan(angle_rad), min_length)
	var face_z = building.position.z + depth * 0.5
	var base_height = building.position.y
	for _i in range(2):
		var base_pos = Vector3(building.position.x, roof_y - height, face_z + length)
		if terrain_generator and terrain_generator.has_method("get_height_at"):
			base_height = terrain_generator.get_height_at(base_pos.x, base_pos.z)
		else:
			base_height = building.position.y
		height = max(roof_y - base_height, 0.5)
		length = max(height / tan(angle_rad), min_length)
	var ramp_mesh = _create_ramp_mesh(length, ramp_width, height)
	var ramp_body = StaticBody3D.new()
	ramp_body.name = building.name + "_Ramp"
	var mesh_instance = MeshInstance3D.new()
	mesh_instance.mesh = ramp_mesh
	ramp_body.add_child(mesh_instance)
	var collision_shape = CollisionShape3D.new()
	collision_shape.shape = ramp_mesh.create_trimesh_shape()
	ramp_body.add_child(collision_shape)
	ramp_body.position = Vector3(building.position.x, roof_y, face_z)
	var base_world = ramp_body.to_global(Vector3(0, -height, length))
	var base_delta = base_world.y - base_height
	if abs(base_delta) > 0.01:
		ramp_body.position.y -= base_delta
		base_world = ramp_body.to_global(Vector3(0, -height, length))
		var roof_world = ramp_body.to_global(Vector3(0, 0, 0))
		ramp_body.position.y += roof_y - roof_world.y
	var ramp_material = _create_ramp_material()
	mesh_instance.material_override = ramp_material
	add_child(ramp_body)

func _generate_building_mesh(width: float, depth: float, height: float) -> ArrayMesh:
	var mesh = ArrayMesh.new()
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	
	var vertices = PackedVector3Array()
	var normals = PackedVector3Array()
	var uvs = PackedVector2Array()
	var indices = PackedInt32Array()
	
	var half_width = width * 0.5
	var half_depth = depth * 0.5
	
	# Create a rectangular box (8 vertices)
	# Bottom face vertices
	vertices.append(Vector3(-half_width, 0, -half_depth))  # 0
	vertices.append(Vector3(half_width, 0, -half_depth))     # 1
	vertices.append(Vector3(half_width, 0, half_depth))      # 2
	vertices.append(Vector3(-half_width, 0, half_depth))      # 3
	
	# Top face vertices
	vertices.append(Vector3(-half_width, height, -half_depth))  # 4
	vertices.append(Vector3(half_width, height, -half_depth))   # 5
	vertices.append(Vector3(half_width, height, half_depth))   # 6
	vertices.append(Vector3(-half_width, height, half_depth))   # 7
	
	# Generate normals and UVs for each vertex
	for i in range(vertices.size()):
		normals.append(Vector3(0, 1, 0))  # Default
		uvs.append(Vector2(0.5, 0.5))  # Default
	
	# Calculate face normals
	var up_normal = Vector3(0, 1, 0)
	var down_normal = Vector3(0, -1, 0)
	var front_normal = Vector3(0, 0, 1)
	var back_normal = Vector3(0, 0, -1)
	var left_normal = Vector3(-1, 0, 0)
	var right_normal = Vector3(1, 0, 0)
	
	# Set normals for each face
	# Bottom face (0, 1, 2, 3)
	normals[0] = (down_normal + back_normal + left_normal).normalized()
	normals[1] = (down_normal + back_normal + right_normal).normalized()
	normals[2] = (down_normal + front_normal + right_normal).normalized()
	normals[3] = (down_normal + front_normal + left_normal).normalized()
	
	# Top face (4, 5, 6, 7)
	normals[4] = (up_normal + back_normal + left_normal).normalized()
	normals[5] = (up_normal + back_normal + right_normal).normalized()
	normals[6] = (up_normal + front_normal + right_normal).normalized()
	normals[7] = (up_normal + front_normal + left_normal).normalized()
	
	# Set UVs (simple mapping)
	uvs[0] = Vector2(0, 0)
	uvs[1] = Vector2(1, 0)
	uvs[2] = Vector2(1, 1)
	uvs[3] = Vector2(0, 1)
	uvs[4] = Vector2(0, 0)
	uvs[5] = Vector2(1, 0)
	uvs[6] = Vector2(1, 1)
	uvs[7] = Vector2(0, 1)
	
	# Create indices for all faces
	# Bottom face
	indices.append_array([0, 2, 1])
	indices.append_array([0, 3, 2])
	# Top face
	indices.append_array([4, 5, 6])
	indices.append_array([4, 6, 7])
	# Front face
	indices.append_array([3, 6, 2])
	indices.append_array([3, 7, 6])
	# Back face
	indices.append_array([0, 1, 5])
	indices.append_array([0, 5, 4])
	# Left face
	indices.append_array([0, 4, 7])
	indices.append_array([0, 7, 3])
	# Right face
	indices.append_array([1, 2, 6])
	indices.append_array([1, 6, 5])
	
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func _create_ramp_mesh(length: float, width: float, height: float) -> ArrayMesh:
	var mesh = ArrayMesh.new()
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	var half_width = width * 0.5
	var vertices = PackedVector3Array([
		Vector3(-half_width, 0, 0),
		Vector3(half_width, 0, 0),
		Vector3(-half_width, -height, length),
		Vector3(half_width, -height, length),
		Vector3(-half_width, -height, 0),
		Vector3(half_width, -height, 0)
	])
	var indices = PackedInt32Array([
		0, 2, 1, 1, 2, 3,
		2, 3, 5, 2, 5, 4,
		0, 1, 5, 0, 5, 4,
		0, 2, 4, 1, 3, 5
	])
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func _create_building_material() -> StandardMaterial3D:
	var material = StandardMaterial3D.new()
	# Building color (stone/concrete gray)
	material.albedo_color = Color(0.6, 0.6, 0.58)  # Light gray
	material.roughness = 0.9
	material.metallic = 0.1
	return material

func _create_ramp_material() -> StandardMaterial3D:
	var material = StandardMaterial3D.new()
	material.albedo_color = Color(0.2, 0.4, 1.0)
	material.roughness = 0.8
	material.metallic = 0.1
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material
