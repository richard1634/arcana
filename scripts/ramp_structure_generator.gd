extends Node3D

# Configuration - All scaled up 2x
@export var structure_count: int = 7  # 5-10 structures
@export var ramp_width: float = 6.0  # Scaled up 2x
@export var ramp_length: float = 24.0  # Scaled up 2x
@export var platform_height: float = 12.0  # Scaled up 2x
@export var min_distance_from_center: float = 150.0  # Scaled up 2x
@export var max_distance_from_center: float = 240.0  # Scaled up 2x
@export var placement_seed: int = 54321

# References
var terrain_generator = null
var structures: Array[StaticBody3D] = []

func _ready():
	print("=== RAMP STRUCTURE GENERATOR ===")

	# Clear any existing structures first
	_clear_existing_structures()

	# Find terrain generator
	terrain_generator = get_parent().get_node_or_null("Terrain/MeshInstance3D")
	if not terrain_generator:
		print("WARNING: No terrain generator found, structures will be placed at Y=0")

	# Wait for terrain to be ready
	await get_tree().process_frame
	await get_tree().process_frame

	# RAMP STRUCTURES DISABLED - Uncomment below to re-enable
	# _generate_structures()

	print("Ramp structures generated: ", structures.size(), " (DISABLED)")

func _clear_existing_structures():
	# Remove all existing structure children
	var children_to_remove = []
	for child in get_children():
		if child.name.begins_with("RampStructure_") or child is StaticBody3D:
			children_to_remove.append(child)

	# Remove children
	for child in children_to_remove:
		remove_child(child)
		child.queue_free()

	# Clear the structures array
	structures.clear()
	print("Cleared ", children_to_remove.size(), " existing ramp structures")

func _generate_structures():
	var rng = RandomNumberGenerator.new()
	rng.seed = placement_seed
	
	var map_center = Vector2(250.0, 250.0)  # Center of 500x500 map (scaled up 2x)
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
		
		# Ensure within map bounds (scaled up 2x)
		if pos_x < 0 or pos_x > 500 or pos_z < 0 or pos_z > 500:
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
	# Position ramp at base level
	ramp_instance.position = Vector3(0, (platform_height * 0.5) * 0.5, -ramp_length * 0.5)
	structure_body.add_child(ramp_instance)

	# Create platform mesh
	var platform_mesh = _generate_platform_mesh()
	var platform_instance = MeshInstance3D.new()
	platform_instance.mesh = platform_mesh
	platform_instance.material_override = _create_structure_material()
	# Position platform at top of ramp (at the tip of the triangle)
	# Platform bottom should connect to ramp top surface
	platform_instance.position = Vector3(0, platform_height, -ramp_length)
	structure_body.add_child(platform_instance)
	
	# Create collision shape - disabled to match working debug approach
	# var ramp_collision = CollisionShape3D.new()
	# var ramp_box = BoxShape3D.new()
	# ramp_box.size = Vector3(ramp_width, platform_height * 0.5, ramp_length)
	# ramp_collision.shape = ramp_box
	# ramp_collision.position = Vector3(0, (platform_height * 0.5) * 0.5, -ramp_length * 0.5)
	# structure_body.add_child(ramp_collision)

	# var platform_collision = CollisionShape3D.new()
	# var platform_box = BoxShape3D.new()
	# platform_box.size = Vector3(ramp_width, platform_height, ramp_width)
	# platform_collision.shape = platform_box
	# platform_collision.position = Vector3(0, platform_height * 0.5, -ramp_length)
	# structure_body.add_child(platform_collision)
	
	# Set position and rotation
	structure_body.position = position
	structure_body.rotation.y = final_angle
	
	return structure_body


func _generate_ramp_mesh() -> BoxMesh:
	# Simple box mesh using the working construction method
	var box_mesh = BoxMesh.new()
	box_mesh.size = Vector3(ramp_width, platform_height * 0.5, ramp_length)
	return box_mesh

func _generate_platform_mesh() -> BoxMesh:
	# Use Godot's built-in BoxMesh for guaranteed correct geometry
	var box_mesh = BoxMesh.new()
	box_mesh.size = Vector3(ramp_width, platform_height, ramp_width)
	# Don't set material here, use material_override on MeshInstance

	return box_mesh

func _create_structure_material() -> StandardMaterial3D:
	var material = StandardMaterial3D.new()
	# Distinct color from terrain (bright red for visibility)
	material.albedo_color = Color(1.0, 0.2, 0.2)  # Bright red
	material.roughness = 0.8
	material.metallic = 0.1
	# Enable double-sided rendering to prevent face culling issues
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material

