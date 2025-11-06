extends Node3D

# Configuration
@export var structure_count: int = 7  # 5-10 structures
@export var ramp_width: float = 3.0  # 10 feet ≈ 3.0 units
@export var ramp_length: float = 12.0  # 40 feet ≈ 12.0 units
@export var platform_height: float = 0.6  # 2 feet ≈ 0.6 units
@export var min_distance_from_center: float = 75.0  # Outside center flat area
@export var max_distance_from_center: float = 120.0  # Map edge area
@export var placement_seed: int = 54321

# References
var terrain_generator = null
var structures: Array[StaticBody3D] = []

func _ready():
	print("=== RAMP STRUCTURE GENERATOR ===")
	
	# Find terrain generator
	terrain_generator = get_parent().get_node_or_null("Terrain/MeshInstance3D")
	if not terrain_generator:
		print("WARNING: No terrain generator found, structures will be placed at Y=0")
	
	# Wait for terrain to be ready
	await get_tree().process_frame
	await get_tree().process_frame
	
	# Generate and place structures
	_generate_structures()
	
	print("Ramp structures generated: ", structures.size())

func _generate_structures():
	var rng = RandomNumberGenerator.new()
	rng.seed = placement_seed
	
	var map_center = Vector2(125.0, 125.0)  # Center of 250x250 map
	var placed_positions: Array[Vector2] = []
	var min_spacing = ramp_length * 1.5  # Minimum spacing between structures
	
	var attempts = 0
	var max_attempts = structure_count * 20
	
	while structures.size() < structure_count and attempts < max_attempts:
		attempts += 1
		
		# Generate random position on outskirts
		var angle = rng.randf_range(0.0, TAU)
		var distance = rng.randf_range(min_distance_from_center, max_distance_from_center)
		var pos_x = map_center.x + cos(angle) * distance
		var pos_z = map_center.y + sin(angle) * distance
		
		# Ensure within map bounds
		if pos_x < 0 or pos_x > 250 or pos_z < 0 or pos_z > 250:
			continue
		
		# Check if too close to other structures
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
		
		# Create structure
		var structure = _create_structure(Vector3(pos_x, terrain_height, pos_z), map_center, rng)
		if structure:
			add_child(structure)
			structures.append(structure)
			placed_positions.append(Vector2(pos_x, pos_z))
			print("  - Placed structure at (", pos_x, ", ", terrain_height, ", ", pos_z, ")")

func _create_structure(position: Vector3, map_center: Vector2, rng: RandomNumberGenerator) -> StaticBody3D:
	var structure_body = StaticBody3D.new()
	structure_body.name = "RampStructure_" + str(structures.size())
	
	# Calculate orientation (point toward or away from center)
	var dir_to_center = (map_center - Vector2(position.x, position.z)).normalized()
	var base_angle = atan2(dir_to_center.y, dir_to_center.x)
	
	# Random rotation variation (±45 degrees)
	var angle_variation = rng.randf_range(-PI/4, PI/4)
	var final_angle = base_angle + angle_variation
	
	# Create ramp mesh
	var ramp_mesh = _generate_ramp_mesh()
	var ramp_instance = MeshInstance3D.new()
	ramp_instance.mesh = ramp_mesh
	ramp_instance.material_override = _create_structure_material()
	structure_body.add_child(ramp_instance)
	
	# Create platform mesh
	var platform_mesh = _generate_platform_mesh()
	var platform_instance = MeshInstance3D.new()
	platform_instance.mesh = platform_mesh
	platform_instance.material_override = _create_structure_material()
	# Position platform at top of ramp (at the tip of the triangle)
	platform_instance.position = Vector3(0, platform_height, -ramp_length)
	structure_body.add_child(platform_instance)
	
	# Create collision shape - combine ramp and platform meshes
	var collision_shape = CollisionShape3D.new()
	
	# Create combined collision mesh
	var collision_mesh = ArrayMesh.new()
	var collision_arrays = []
	collision_arrays.resize(Mesh.ARRAY_MAX)
	
	var collision_vertices = PackedVector3Array()
	var collision_indices = PackedInt32Array()
	
	# Add ramp mesh vertices and indices
	var ramp_arrays = ramp_mesh.surface_get_arrays(0)
	var ramp_vertices = ramp_arrays[Mesh.ARRAY_VERTEX]
	var ramp_indices = ramp_arrays[Mesh.ARRAY_INDEX]
	
	var vertex_offset = collision_vertices.size()
	collision_vertices.append_array(ramp_vertices)
	for idx in ramp_indices:
		collision_indices.append(vertex_offset + idx)
	
	# Add platform mesh vertices and indices (offset by platform position)
	var platform_arrays = platform_mesh.surface_get_arrays(0)
	var platform_vertices = platform_arrays[Mesh.ARRAY_VERTEX]
	var platform_indices = platform_arrays[Mesh.ARRAY_INDEX]
	
	# Transform platform vertices to their world position
	var platform_world_vertices = PackedVector3Array()
	var platform_pos = Vector3(0, platform_height, -ramp_length)
	for v in platform_vertices:
		platform_world_vertices.append(v + platform_pos)
	
	vertex_offset = collision_vertices.size()
	collision_vertices.append_array(platform_world_vertices)
	for idx in platform_indices:
		collision_indices.append(vertex_offset + idx)
	
	# Create collision mesh
	collision_arrays[Mesh.ARRAY_VERTEX] = collision_vertices
	collision_arrays[Mesh.ARRAY_INDEX] = collision_indices
	collision_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, collision_arrays)
	
	# Create TrimeshShape3D from mesh (same approach as terrain generator)
	var trimesh_shape = collision_mesh.create_trimesh_shape()
	collision_shape.shape = trimesh_shape
	structure_body.add_child(collision_shape)
	
	# Set position and rotation
	structure_body.position = position
	structure_body.rotation.y = final_angle
	
	return structure_body

func _generate_ramp_mesh() -> ArrayMesh:
	var mesh = ArrayMesh.new()
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	
	var vertices = PackedVector3Array()
	var normals = PackedVector3Array()
	var uvs = PackedVector2Array()
	var indices = PackedInt32Array()
	
	var half_width = ramp_width * 0.5
	
	# Ramp is a triangular prism (wedge)
	# Base triangle vertices (bottom)
	vertices.append(Vector3(-half_width, 0, 0))  # 0
	vertices.append(Vector3(half_width, 0, 0))    # 1
	vertices.append(Vector3(0, 0, -ramp_length)) # 2
	
	# Top triangle vertices (at platform height)
	vertices.append(Vector3(-half_width, platform_height, 0))  # 3
	vertices.append(Vector3(half_width, platform_height, 0))    # 4
	vertices.append(Vector3(0, platform_height, -ramp_length)) # 5
	
	# Generate normals and UVs for each vertex
	# Each vertex needs its own normal and UV
	for i in range(vertices.size()):
		normals.append(Vector3(0, 1, 0))  # Default up normal
		uvs.append(Vector2(0.5, 0.5))  # Default UV
	
	# Calculate proper normals for each face
	# Bottom face (0, 2, 1)
	var bottom_normal = Vector3(0, -1, 0)
	normals[0] = bottom_normal
	normals[1] = bottom_normal
	normals[2] = bottom_normal
	
	# Top face (3, 4, 5)
	var top_normal = Vector3(0, 1, 0)
	normals[3] = top_normal
	normals[4] = top_normal
	normals[5] = top_normal
	
	# Calculate side normals
	var left_edge = (vertices[0] - vertices[2]).normalized()
	var left_up = (vertices[3] - vertices[0]).normalized()
	var left_normal = left_edge.cross(left_up).normalized()
	
	var right_edge = (vertices[1] - vertices[2]).normalized()
	var right_up = (vertices[4] - vertices[1]).normalized()
	var right_normal = right_up.cross(right_edge).normalized()
	
	var front_normal = Vector3(0, 0, 1)
	
	# Update side normals
	normals[0] = (normals[0] + left_normal + front_normal).normalized()
	normals[1] = (normals[1] + right_normal + front_normal).normalized()
	normals[2] = (normals[2] + left_normal + right_normal).normalized()
	normals[3] = (normals[3] + left_normal + front_normal).normalized()
	normals[4] = (normals[4] + right_normal + front_normal).normalized()
	normals[5] = (normals[5] + left_normal + right_normal).normalized()
	
	# Set UVs
	uvs[0] = Vector2(0, 0)
	uvs[1] = Vector2(1, 0)
	uvs[2] = Vector2(0.5, 1)
	uvs[3] = Vector2(0, 0)
	uvs[4] = Vector2(1, 0)
	uvs[5] = Vector2(0.5, 1)
	
	# Create indices for all faces
	# Bottom face
	indices.append_array([0, 2, 1])
	# Top face
	indices.append_array([3, 4, 5])
	# Left side
	indices.append_array([0, 3, 2])
	indices.append_array([2, 3, 5])
	# Right side
	indices.append_array([1, 4, 0])
	indices.append_array([0, 4, 3])
	# Front face (base)
	indices.append_array([0, 1, 3])
	indices.append_array([1, 4, 3])
	
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func _generate_platform_mesh() -> ArrayMesh:
	var mesh = ArrayMesh.new()
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	
	var vertices = PackedVector3Array()
	var normals = PackedVector3Array()
	var uvs = PackedVector2Array()
	var indices = PackedInt32Array()
	
	var half_size = ramp_width * 0.5
	
	# Platform is a rectangular box
	# Bottom face vertices
	vertices.append(Vector3(-half_size, 0, 0))  # 0
	vertices.append(Vector3(half_size, 0, 0))   # 1
	vertices.append(Vector3(half_size, 0, -ramp_width))  # 2
	vertices.append(Vector3(-half_size, 0, -ramp_width)) # 3
	
	# Top face vertices
	vertices.append(Vector3(-half_size, platform_height, 0))  # 4
	vertices.append(Vector3(half_size, platform_height, 0))  # 5
	vertices.append(Vector3(half_size, platform_height, -ramp_width))  # 6
	vertices.append(Vector3(-half_size, platform_height, -ramp_width))  # 7
	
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
	
	# Set normals for each face (vertices can have multiple normals, use average)
	# Bottom face (0, 1, 2, 3)
	normals[0] = down_normal
	normals[1] = down_normal
	normals[2] = down_normal
	normals[3] = down_normal
	
	# Top face (4, 5, 6, 7)
	normals[4] = up_normal
	normals[5] = up_normal
	normals[6] = up_normal
	normals[7] = up_normal
	
	# Combine normals for vertices on edges
	normals[0] = (down_normal + front_normal + left_normal).normalized()
	normals[1] = (down_normal + front_normal + right_normal).normalized()
	normals[2] = (down_normal + back_normal + right_normal).normalized()
	normals[3] = (down_normal + back_normal + left_normal).normalized()
	normals[4] = (up_normal + front_normal + left_normal).normalized()
	normals[5] = (up_normal + front_normal + right_normal).normalized()
	normals[6] = (up_normal + back_normal + right_normal).normalized()
	normals[7] = (up_normal + back_normal + left_normal).normalized()
	
	# Set UVs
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
	indices.append_array([0, 1, 5])
	indices.append_array([0, 5, 4])
	# Back face
	indices.append_array([3, 7, 6])
	indices.append_array([3, 6, 2])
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

func _create_structure_material() -> StandardMaterial3D:
	var material = StandardMaterial3D.new()
	# Distinct color from terrain (stone/brown-gray)
	material.albedo_color = Color(0.5, 0.45, 0.4)  # Brown-gray stone color
	material.roughness = 0.8
	material.metallic = 0.1
	return material

