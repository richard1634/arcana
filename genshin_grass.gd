extends Node3D

@export var grass_count = 200000  # Very dense for lush natural coverage
@export var spread_area = Vector2(250, 250)
@export var min_height = 0.4
@export var max_height = 0.9
@export var grass_seed = 12345
@export var use_lod = true  # Distance-based LOD
@export var lod_distances = [20.0, 50.0, 100.0]  # LOD distance thresholds (close, mid, far)
@export var lod_strand_counts = [3, 2, 1]  # Strands per tuft for each LOD level
@export var show_performance_stats = true  # Show FPS and grass count on screen
@export var enable_performance_testing = true  # Allow keyboard controls to adjust grass count
@export var use_repo_mesh = true  # Use the grass_triangle.obj mesh from repository
@export var grass_mesh_path = "res://Assets/grass_triangle.obj"  # Path to grass mesh

# Terrain height sampling
var terrain_generator = null

# Performance monitoring
var fps_label = null
var performance_stats = {
	"current_fps": 60.0,
	"min_fps": 60.0,
	"max_fps": 60.0,
	"avg_fps": 60.0,
	"fps_samples": [],
	"frame_count": 0
}
var lod_mmi_nodes = []  # Store for potential regeneration
var grass_material = null  # Store material reference for updating character position
var player_node = null  # Reference to player for character position

func _ready():
	print("========================================")
	print("=== GENSHIN-STYLE GRASS GENERATION ===")
	print("========================================")
	
	# Setup performance monitoring UI
	if show_performance_stats:
		setup_performance_ui()
	
	# Find the terrain generator node first
	var terrain_node = get_parent().get_node_or_null("Terrain/MeshInstance3D")
	if terrain_node:
		terrain_generator = terrain_node
	
	# Find the player node for character position updates
	player_node = get_parent().get_node_or_null("Player")
	if player_node:
		print("Found player node, will update character position in shader")
	else:
		print("No player node found, character position will be Vector3.ZERO")
	
	# Wait for terrain to be ready before sampling heights
	await get_tree().process_frame
	await get_tree().process_frame  # Extra frame to ensure terrain is fully initialized
	
	if terrain_generator:
		print("Found terrain generator, will sample heights")
		if terrain_generator.heightmap.size() > 0:
			print("  Heightmap has ", terrain_generator.heightmap.size(), " entries")
		else:
			print("  WARNING: Heightmap is empty!")
	else:
		print("No terrain generator found, using flat Y=0")
	
	# Generate initial grass
	generate_grass()

func generate_grass():
	print("=== GENERATE_GRASS CALLED ===")
	print("  - use_repo_mesh: ", use_repo_mesh)
	print("  - grass_mesh_path: ", grass_mesh_path)
	
	# Clear existing grass if regenerating
	if lod_mmi_nodes.size() > 0:
		print("  - Clearing ", lod_mmi_nodes.size(), " existing LOD nodes")
		for lod_mmi in lod_mmi_nodes:
			if is_instance_valid(lod_mmi):
				lod_mmi.queue_free()
		lod_mmi_nodes.clear()
	
	# Create LOD system with multiple mesh quality levels
	# Each LOD level has different strand count and visibility range
	var lod_meshes = []
	
	if use_lod:
		# Create meshes for each LOD level
		for lod_idx in range(lod_strand_counts.size()):
			var lod_mesh: ArrayMesh
			if use_repo_mesh:
				print("=== ATTEMPTING TO LOAD REPOSITORY MESH ===")
				print("  - Path: ", grass_mesh_path)
				
				# Try loading the OBJ - in Godot 4, OBJ files are imported as Mesh resources
				var loaded_resource = load(grass_mesh_path)
				print("  - Loaded resource type: ", loaded_resource.get_class() if loaded_resource else "null")
				
				if loaded_resource:
					print("  - Resource loaded successfully!")
					print("  - Resource class: ", loaded_resource.get_class())
					print("  - Resource path: ", loaded_resource.resource_path if loaded_resource.has_method("get") and "resource_path" in loaded_resource else "N/A")
					
					# In Godot 4, OBJ files load as Mesh (which can be ArrayMesh or PrimitiveMesh)
					if loaded_resource is ArrayMesh:
						lod_mesh = loaded_resource as ArrayMesh
						print("  - SUCCESS: Using repository ArrayMesh")
						if lod_mesh.get_surface_count() > 0:
							var arrays = lod_mesh.surface_get_arrays(0)
							if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX]:
								var vertices = arrays[Mesh.ARRAY_VERTEX]
								print("  - Mesh vertices: ", vertices.size())
								print("  - First vertex: ", vertices[0] if vertices.size() > 0 else "N/A")
							else:
								print("  - WARNING: No vertex array found")
						else:
							print("  - WARNING: No surfaces in mesh")
					elif loaded_resource is Mesh:
						print("  - Loaded as Mesh, converting to ArrayMesh...")
						# Try to get the mesh data
						var mesh_resource = loaded_resource as Mesh
						print("  - Mesh surface count: ", mesh_resource.get_surface_count())
						if mesh_resource.get_surface_count() > 0:
							# Create ArrayMesh from the loaded mesh
							var arrays = mesh_resource.surface_get_arrays(0)
							print("  - Got arrays, size: ", arrays.size())
							if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX]:
								var vertices = arrays[Mesh.ARRAY_VERTEX]
								print("  - Source vertices: ", vertices.size())
								print("  - First vertex: ", vertices[0] if vertices.size() > 0 else "N/A")
							var new_mesh = ArrayMesh.new()
							new_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
							lod_mesh = new_mesh
							print("  - SUCCESS: Converted Mesh to ArrayMesh")
							print("  - New mesh vertices: ", arrays[Mesh.ARRAY_VERTEX].size() if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX] else 0)
						else:
							print("  - WARNING: Loaded mesh has no surfaces")
							var strands = lod_strand_counts[lod_idx]
							lod_mesh = create_grass_blade_mesh_lod(strands)
					else:
						print("  - WARNING: Unexpected resource type: ", loaded_resource.get_class())
						print("  - Using generated mesh instead")
						var strands = lod_strand_counts[lod_idx]
						lod_mesh = create_grass_blade_mesh_lod(strands)
				else:
					print("  - ERROR: Failed to load mesh file!")
					print("  - Using generated mesh instead")
					var strands = lod_strand_counts[lod_idx]
					lod_mesh = create_grass_blade_mesh_lod(strands)
			else:
				var strands = lod_strand_counts[lod_idx]
				lod_mesh = create_grass_blade_mesh_lod(strands)
			lod_meshes.append(lod_mesh)
			
			var lod_mmi = MultiMeshInstance3D.new()
			lod_mmi.name = "GrassLOD" + str(lod_idx)
			add_child(lod_mmi)
			lod_mmi_nodes.append(lod_mmi)
			
			var lod_mm = MultiMesh.new()
			lod_mm.mesh = lod_mesh
			lod_mm.transform_format = MultiMesh.TRANSFORM_3D
			lod_mm.instance_count = grass_count
			lod_mm.use_custom_data = true
			
			# Set visibility range for LOD
			var close_dist = 0.0 if lod_idx == 0 else lod_distances[lod_idx - 1]
			var far_dist = lod_distances[lod_idx] if lod_idx < lod_distances.size() else 200.0
			
			lod_mmi.visibility_range_begin = close_dist
			lod_mmi.visibility_range_end = far_dist
			lod_mmi.visibility_range_begin_margin = 5.0
			lod_mmi.visibility_range_end_margin = 10.0
			lod_mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			lod_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			lod_mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			
			lod_mmi.multimesh = lod_mm
			
			# Debug: Verify mesh is actually assigned
			if lod_mm.mesh:
				print("  - LOD ", lod_idx, " mesh assigned: ", lod_mm.mesh.get_class())
				print("  - Mesh resource path: ", lod_mm.mesh.resource_path if lod_mm.mesh.resource_path else "No path (generated)")
				print("  - Mesh surface count: ", lod_mm.mesh.get_surface_count())
				if lod_mm.mesh.get_surface_count() > 0:
					var test_arrays = lod_mm.mesh.surface_get_arrays(0)
					if test_arrays.size() > Mesh.ARRAY_VERTEX:
						var vertices = test_arrays[Mesh.ARRAY_VERTEX]
						print("  - Mesh vertex count: ", vertices.size())
			else:
				print("  - ERROR: LOD ", lod_idx, " mesh is NULL!")
			
			print("  - Created LOD ", lod_idx, " range=", close_dist, "-", far_dist)
	else:
		# Single mesh without LOD
		var mmi = MultiMeshInstance3D.new()
		add_child(mmi)
		lod_mmi_nodes.append(mmi)
		
		var mm = MultiMesh.new()
		var grass_mesh: ArrayMesh
		if use_repo_mesh:
			print("=== ATTEMPTING TO LOAD REPOSITORY MESH (NON-LOD) ===")
			print("  - Path: ", grass_mesh_path)
			
			var loaded_resource = load(grass_mesh_path)
			print("  - Loaded resource type: ", loaded_resource.get_class() if loaded_resource else "null")
			
			if loaded_resource:
				print("  - Resource loaded successfully!")
				print("  - Resource class: ", loaded_resource.get_class())
				
				if loaded_resource is ArrayMesh:
					grass_mesh = loaded_resource as ArrayMesh
					print("  - SUCCESS: Using repository ArrayMesh")
					if grass_mesh.get_surface_count() > 0:
						var arrays = grass_mesh.surface_get_arrays(0)
						if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX]:
							var vertices = arrays[Mesh.ARRAY_VERTEX]
							print("  - Mesh vertices: ", vertices.size())
							print("  - First vertex: ", vertices[0] if vertices.size() > 0 else "N/A")
				elif loaded_resource is Mesh:
					print("  - Loaded as Mesh, converting to ArrayMesh...")
					var mesh_resource = loaded_resource as Mesh
					print("  - Mesh surface count: ", mesh_resource.get_surface_count())
					if mesh_resource.get_surface_count() > 0:
						var arrays = mesh_resource.surface_get_arrays(0)
						print("  - Got arrays, size: ", arrays.size())
						if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX]:
							var vertices = arrays[Mesh.ARRAY_VERTEX]
							print("  - Source vertices: ", vertices.size())
							print("  - First vertex: ", vertices[0] if vertices.size() > 0 else "N/A")
						var new_mesh = ArrayMesh.new()
						new_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
						grass_mesh = new_mesh
						print("  - SUCCESS: Converted Mesh to ArrayMesh")
						print("  - New mesh vertices: ", arrays[Mesh.ARRAY_VERTEX].size() if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX] else 0)
					else:
						print("  - WARNING: Loaded mesh has no surfaces, using generated mesh")
						grass_mesh = create_grass_blade_mesh()
				else:
					print("  - WARNING: Unexpected resource type: ", loaded_resource.get_class())
					print("  - Using generated mesh instead")
					grass_mesh = create_grass_blade_mesh()
			else:
				print("  - ERROR: Failed to load mesh file!")
				print("  - Using generated mesh instead")
				grass_mesh = create_grass_blade_mesh()
		else:
			grass_mesh = create_grass_blade_mesh()
		mm.mesh = grass_mesh
		
		# Debug: Verify mesh is actually assigned
		if mm.mesh:
			print("  - Non-LOD mesh assigned: ", mm.mesh.get_class())
			print("  - Mesh resource path: ", mm.mesh.resource_path if mm.mesh.resource_path else "No path (generated)")
			print("  - Mesh surface count: ", mm.mesh.get_surface_count())
			if mm.mesh.get_surface_count() > 0:
				var test_arrays = mm.mesh.surface_get_arrays(0)
				if test_arrays.size() > Mesh.ARRAY_VERTEX:
					var vertices = test_arrays[Mesh.ARRAY_VERTEX]
					print("  - Mesh vertex count: ", vertices.size())
		else:
			print("  - ERROR: Non-LOD mesh is NULL!")
		
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.instance_count = grass_count
		mm.use_custom_data = true
		mmi.multimesh = mm
		
		print("  - MultiMesh assigned to MultiMeshInstance3D")
		print("  - MultiMeshInstance3D visible: ", mmi.visible)
	
	print("Creating ", grass_count, " grass blades with variations...")
	
	seed(grass_seed)
	
	var spawned_count = 0
	
	# Position each grass blade with natural dense distribution
	var grid_size = 0.25  # Much smaller grid for very dense coverage (was 0.35)
	var cells_per_dim = int(spread_area.x / grid_size)
	
	for i in range(grass_count):
		var t = Transform3D()
		
		# Use grid-based distribution with jitter for natural dense coverage
		# This ensures even distribution while maintaining natural randomness
		var cell_x = i % cells_per_dim
		var cell_z = (i / cells_per_dim) % cells_per_dim
		
		# Add jitter within cell for natural variation
		var jitter_x = randf_range(-grid_size * 0.4, grid_size * 0.4)
		var jitter_z = randf_range(-grid_size * 0.4, grid_size * 0.4)
		
		var x = cell_x * grid_size + grid_size * 0.5 + jitter_x
		var z = cell_z * grid_size + grid_size * 0.5 + jitter_z
		
		# Clamp to spread area
		x = clamp(x, 0, spread_area.x)
		z = clamp(z, 0, spread_area.y)
		
		# Get terrain height at this position
		var terrain_y = 0.0
		if terrain_generator:
			terrain_y = terrain_generator.get_height_at(x, z)
		var grass_pos = Vector3(x, terrain_y, z)
		
		spawned_count += 1
		t.origin = grass_pos
		
		# Random rotation around Y axis
		var rotation_y = randf_range(0, TAU)
		t = t.rotated(Vector3.UP, rotation_y)
		
		# Random scale with natural variation
		var scale_x = randf_range(0.8, 1.2)
		var scale_y = randf_range(min_height, max_height)
		var scale_z = randf_range(0.8, 1.2)
		t = t.scaled(Vector3(scale_x, scale_y, scale_z))
		
		# Set transform and custom data for all LOD levels
		for lod_mmi in lod_mmi_nodes:
			var lod_mm = lod_mmi.multimesh
			lod_mm.set_instance_transform(i, t)
			
			# Custom data: (wind_offset_x, wind_offset_z, color_variation, bend_factor)
			var custom_data = Color(
				randf_range(-1.0, 1.0),  # Wind phase offset X
				randf_range(-1.0, 1.0),  # Wind phase offset Z
				randf_range(0.7, 1.3),   # Color brightness variation
				randf_range(0.8, 1.2)    # Wind bend strength variation
			)
			lod_mm.set_instance_custom_data(i, custom_data)
	
	# Apply shader material to all LOD levels
	grass_material = create_genshin_grass_material()
	print("=== APPLYING MATERIAL ===")
	print("  - Material created: ", grass_material != null)
	print("  - LOD nodes count: ", lod_mmi_nodes.size())
	for lod_idx in range(lod_mmi_nodes.size()):
		var lod_mmi = lod_mmi_nodes[lod_idx]
		lod_mmi.material_override = grass_material
		lod_mmi.extra_cull_margin = 0.0  # Tight culling for grass
		
		# Debug: Verify material and mesh
		print("  - LOD ", lod_idx, ":", lod_mmi.name)
		if lod_mmi.multimesh:
			print("    - MultiMesh exists")
			if lod_mmi.multimesh.mesh:
				var mesh = lod_mmi.multimesh.mesh
				print("    - Mesh: ", mesh.get_class())
				print("    - Mesh resource path: ", mesh.resource_path if mesh.resource_path else "No path (generated)")
				print("    - Mesh surface count: ", mesh.get_surface_count())
				if mesh.get_surface_count() > 0:
					var arrays = mesh.surface_get_arrays(0)
					if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX]:
						var vertices = arrays[Mesh.ARRAY_VERTEX]
						print("    - Mesh vertex count: ", vertices.size())
						if vertices.size() > 0:
							print("    - First vertex: ", vertices[0])
							print("    - Last vertex: ", vertices[vertices.size() - 1])
						# Check if this is the triangular mesh (should have 6 vertices)
						if vertices.size() == 6:
							print("    - *** CONFIRMED: Using triangular mesh (6 vertices) ***")
						else:
							print("    - WARNING: Vertex count is ", vertices.size(), " (expected 6 for triangular mesh)")
			else:
				print("    - ERROR: Mesh is NULL!")
		else:
			print("    - ERROR: MultiMesh is NULL!")
	
	print("Grass MultiMesh created successfully!")
	print("  - Instance count: ", grass_count)
	print("  - Actually spawned: ", spawned_count)
	if use_lod:
		print("  - LOD enabled: ", lod_strand_counts.size(), " levels")
		for lod_idx in range(lod_strand_counts.size()):
			print("    LOD ", lod_idx, ": ", lod_strand_counts[lod_idx], " strands, range ", 
			      (0.0 if lod_idx == 0 else lod_distances[lod_idx - 1]), "-", 
			      (lod_distances[lod_idx] if lod_idx < lod_distances.size() else 200.0))
	else:
		print("  - LOD disabled: single quality level")
	print("  - Material: Genshin-style shader applied")
	print("  - Shadows: OFF, GI: OFF")
	print("=== GRASS COMPLETE ===")
	
	if enable_performance_testing:
		print("\n=== PERFORMANCE TESTING CONTROLS ===")
		print("  Press [UP] or [=] to increase grass count by 10,000")
		print("  Press [DOWN] or [-] to decrease grass count by 10,000")
		print("  Press [R] to regenerate grass with current count")
		print("  Current count: ", grass_count)

func create_grass_blade_mesh_lod(strands_per_tuft: int) -> ArrayMesh:
	# Create grass mesh with specified strand count for LOD
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	
	var vertices = PackedVector3Array()
	var normals = PackedVector3Array()
	var uvs = PackedVector2Array()
	var indices = PackedInt32Array()
	
	var base_height = 0.7
	var base_width = 0.03
	var tip_width = 0.002
	
	var rng = RandomNumberGenerator.new()
	rng.seed = 12345
	
	for strand_idx in range(strands_per_tuft):
		var strand_height = base_height * rng.randf_range(0.75, 1.25)
		var strand_angle = rng.randf_range(0, TAU)
		var strand_distance = rng.randf_range(0.08, 0.15)
		
		# Natural branching
		var branch_direction = strand_angle + rng.randf_range(-0.5, 0.5)
		var branch_amount = rng.randf_range(0.15, 0.3)
		
		var curve_control_1_x = cos(branch_direction) * rng.randf_range(0.05, 0.15)
		var curve_control_1_z = sin(branch_direction) * rng.randf_range(0.05, 0.15)
		var curve_control_2_x = cos(branch_direction) * rng.randf_range(0.15, 0.25)
		var curve_control_2_z = sin(branch_direction) * rng.randf_range(0.15, 0.25)
		
		var perp_variation = rng.randf_range(-0.08, 0.08)
		curve_control_1_x += cos(branch_direction + PI/2) * perp_variation
		curve_control_1_z += sin(branch_direction + PI/2) * perp_variation
		curve_control_2_x += cos(branch_direction + PI/2) * perp_variation * 1.5
		curve_control_2_z += sin(branch_direction + PI/2) * perp_variation * 1.5
		
		var tip_branch_x = cos(branch_direction) * branch_amount
		var tip_branch_z = sin(branch_direction) * branch_amount
		
		var lean_direction = branch_direction + rng.randf_range(-0.3, 0.3)
		var lean_amount = rng.randf_range(0.08, 0.2)
		var tip_droop = rng.randf_range(0.1, 0.2)
		
		var base_offset_x = cos(strand_angle) * strand_distance
		var base_offset_z = sin(strand_angle) * strand_distance
		
		# Use fewer segments for lower LOD
		var segments = 6 if strands_per_tuft <= 2 else 8
		var strand_points = PackedVector3Array()
		var strand_widths = PackedFloat32Array()
		
		for seg in range(segments + 1):
			var t = float(seg) / float(segments)
			
			var pos_x = base_offset_x
			var pos_y = strand_height * t
			var pos_z = base_offset_z
			
			var mt = 1.0 - t
			var mt2 = mt * mt
			var mt3 = mt2 * mt
			var t2 = t * t
			var t3 = t2 * t
			
			var p0_x = base_offset_x
			var p0_y = 0.0
			var p0_z = base_offset_z
			
			var control_1_height = strand_height * 0.3
			var p1_x = base_offset_x + curve_control_1_x
			var p1_y = control_1_height
			var p1_z = base_offset_z + curve_control_1_z
			
			var control_2_height = strand_height * 0.7
			var p2_x = base_offset_x + curve_control_2_x
			var p2_y = control_2_height
			var p2_z = base_offset_z + curve_control_2_z
			
			var tip_x = base_offset_x + tip_branch_x + cos(lean_direction) * lean_amount
			var tip_y = strand_height - tip_droop
			var tip_z = base_offset_z + tip_branch_z + sin(lean_direction) * lean_amount
			
			pos_x = mt3 * p0_x + 3 * mt2 * t * p1_x + 3 * mt * t2 * p2_x + t3 * tip_x
			pos_y = mt3 * p0_y + 3 * mt2 * t * p1_y + 3 * mt * t2 * p2_y + t3 * tip_y
			pos_z = mt3 * p0_z + 3 * mt2 * t * p1_z + 3 * mt * t2 * p2_z + t3 * tip_z
			
			strand_points.append(Vector3(pos_x, pos_y, pos_z))
			
			var taper_factor = pow(t, 1.5)
			var width = lerp(base_width, tip_width, taper_factor)
			strand_widths.append(width)
		
		# Cross-quad pattern
		for quad_idx in range(2):
			var quad_angle = (quad_idx * PI / 2.0) + (strand_angle * 0.3)
			
			for seg in range(segments):
				var p0 = strand_points[seg]
				var p1 = strand_points[seg + 1]
				var w0 = strand_widths[seg]
				var w1 = strand_widths[seg + 1]
				
				var forward = (p1 - p0).normalized()
				var up = Vector3.UP
				var right_unrotated = forward.cross(up)
				if right_unrotated.length() < 0.1:
					right_unrotated = Vector3(1, 0, 0).cross(forward)
				right_unrotated = right_unrotated.normalized()
				
				var up_perp = forward.cross(right_unrotated).normalized()
				var cos_a = cos(quad_angle)
				var sin_a = sin(quad_angle)
				var right = (right_unrotated * cos_a + up_perp * sin_a).normalized()
				
				var v0 = p0 - right * w0 * 0.5
				var v1 = p0 + right * w0 * 0.5
				var v2 = p1 + right * w1 * 0.5
				var v3 = p1 - right * w1 * 0.5
				
				vertices.append(v0)
				vertices.append(v1)
				vertices.append(v2)
				vertices.append(v3)
				
				var normal = (v1 - v0).cross(v2 - v0).normalized()
				normals.append(normal)
				normals.append(normal)
				normals.append(normal)
				normals.append(normal)
				
				var uv_t0 = float(seg) / float(segments)
				var uv_t1 = float(seg + 1) / float(segments)
				uvs.append(Vector2(0, 1.0 - uv_t0))
				uvs.append(Vector2(1, 1.0 - uv_t0))
				uvs.append(Vector2(1, 1.0 - uv_t1))
				uvs.append(Vector2(0, 1.0 - uv_t1))
				
				var base = vertices.size() - 4
				indices.append(base + 0)
				indices.append(base + 1)
				indices.append(base + 2)
				indices.append(base + 2)
				indices.append(base + 3)
				indices.append(base + 0)
	
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	
	var mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.resource_name = "GrassMesh_LOD_" + str(strands_per_tuft) + "_" + str(Time.get_unix_time_from_system())
	return mesh

func create_grass_blade_mesh() -> ArrayMesh:
	return create_grass_blade_mesh_lod(3)  # Default to high quality

func create_grass_blade_mesh_old() -> ArrayMesh:
	print("========================================")
	print("=== CREATING REALISTIC GRASS MESH v2 ===")
	print("=== FORCE REGENERATE - NEW MESH ===")
	print("========================================")
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	
	var vertices = PackedVector3Array()
	var normals = PackedVector3Array()
	var uvs = PackedVector2Array()
	var indices = PackedInt32Array()
	
	# Natural grass tuft: Realistic individual blades with natural variation
	# Based on real grass observation and stylized grass techniques
	var strands_per_tuft = 3  # 3-4 strands for sparse, natural look
	print("  - Strands per tuft: ", strands_per_tuft, " (natural sparse)")
	var base_height = 0.7  # Base height
	var base_width = 0.03  # Thin base (real grass is thin)
	var tip_width = 0.002  # Very sharp tip (real grass tapers to point)
	print("  - Base width: ", base_width, " Tip width: ", tip_width, " (realistic thin blades)")
	
	# Use seeded random for consistent but varied strands
	var rng = RandomNumberGenerator.new()
	rng.seed = 12345  # Consistent seed for mesh generation
	
	for strand_idx in range(strands_per_tuft):
		# Natural variation per blade (like real grass)
		var strand_height = base_height * rng.randf_range(0.75, 1.25)  # Natural height variation
		var strand_angle = rng.randf_range(0, TAU)  # Direction from base
		var strand_distance = rng.randf_range(0.08, 0.15)  # Much more spread at base (strands far apart)
		
		# Natural branching - strands spread outward as they grow upward
		# Real grass branches out from base to tip for natural spread
		var branch_direction = strand_angle + rng.randf_range(-0.5, 0.5)  # Branch direction
		var branch_amount = rng.randf_range(0.15, 0.3)  # How much strand branches outward
		
		# Bezier control points that create branching effect (spread outward)
		# Control points get progressively further from base center
		var curve_control_1_x = cos(branch_direction) * rng.randf_range(0.05, 0.15)  # First control branches out
		var curve_control_1_z = sin(branch_direction) * rng.randf_range(0.05, 0.15)
		var curve_control_2_x = cos(branch_direction) * rng.randf_range(0.15, 0.25)  # Second control branches more
		var curve_control_2_z = sin(branch_direction) * rng.randf_range(0.15, 0.25)
		
		# Tip branches out even more (natural expansion)
		var tip_branch_x = cos(branch_direction) * branch_amount
		var tip_branch_z = sin(branch_direction) * branch_amount
		
		# Add some perpendicular variation for natural randomness
		var perp_variation = rng.randf_range(-0.08, 0.08)
		curve_control_1_x += cos(branch_direction + PI/2) * perp_variation
		curve_control_1_z += sin(branch_direction + PI/2) * perp_variation
		curve_control_2_x += cos(branch_direction + PI/2) * perp_variation * 1.5
		curve_control_2_z += sin(branch_direction + PI/2) * perp_variation * 1.5
		
		# Natural lean/droop (grass naturally leans)
		var lean_direction = branch_direction + rng.randf_range(-0.3, 0.3)
		var lean_amount = rng.randf_range(0.08, 0.2)  # Natural lean strength
		
		# Tip droop (grass tips naturally droop)
		var tip_droop = rng.randf_range(0.1, 0.2)  # Natural tip droop
		
		print("  - Strand ", strand_idx, ": height=", strand_height, " lean=", lean_amount)
		
		# Base position - all strands connect at floor (Y=0)
		var base_offset_x = cos(strand_angle) * strand_distance
		var base_offset_z = sin(strand_angle) * strand_distance
		
		# Create natural curved blade using Bezier-like interpolation
		var segments = 8  # More segments for smooth natural curve
		
		# Build curved strand path
		var strand_points = PackedVector3Array()
		var strand_widths = PackedFloat32Array()
		
		for seg in range(segments + 1):
			var t = float(seg) / float(segments)
			
			# Base position - starts at Y=0 (connected to floor)
			var pos_x = base_offset_x
			var pos_y = strand_height * t  # Grows upward from 0
			var pos_z = base_offset_z
			
			# Natural Bezier-like curve for realistic grass blade shape
			# Use cubic Bezier interpolation: P(t) = (1-t)³P₀ + 3(1-t)²tP₁ + 3(1-t)t²P₂ + t³P₃
			# P₀ = base (0,0,0), P₁ = first control, P₂ = second control, P₃ = tip
			
			# Control points at different heights for natural curve
			var control_1_height = strand_height * 0.3  # First control point height
			var control_2_height = strand_height * 0.7  # Second control point height
			
			# Calculate Bezier curve position
			var mt = 1.0 - t
			var mt2 = mt * mt
			var mt3 = mt2 * mt
			var t2 = t * t
			var t3 = t2 * t
			
			# Base point (at t=0)
			var p0_x = base_offset_x
			var p0_y = 0.0
			var p0_z = base_offset_z
			
			# First control point (natural curve)
			var p1_x = base_offset_x + curve_control_1_x
			var p1_y = control_1_height
			var p1_z = base_offset_z + curve_control_1_z
			
			# Second control point (more curve variation)
			var p2_x = base_offset_x + curve_control_2_x
			var p2_y = control_2_height
			var p2_z = base_offset_z + curve_control_2_z
			
			# Tip point (branches outward + natural lean and droop)
			var tip_x = base_offset_x + tip_branch_x + cos(lean_direction) * lean_amount
			var tip_y = strand_height - tip_droop  # Natural tip droop
			var tip_z = base_offset_z + tip_branch_z + sin(lean_direction) * lean_amount
			
			# Cubic Bezier interpolation
			pos_x = mt3 * p0_x + 3 * mt2 * t * p1_x + 3 * mt * t2 * p2_x + t3 * tip_x
			pos_y = mt3 * p0_y + 3 * mt2 * t * p1_y + 3 * mt * t2 * p2_y + t3 * tip_y
			pos_z = mt3 * p0_z + 3 * mt2 * t * p1_z + 3 * mt * t2 * p2_z + t3 * tip_z
			
			# Final position - all strands connect at base (Y=0 when t=0)
			var final_pos = Vector3(
				pos_x,
				pos_y,
				pos_z
			)
			
			strand_points.append(final_pos)
			if seg == 0 and strand_idx == 0:
				print("    FIRST STRAND Base point (should be Y≈0): ", final_pos)
			if seg == segments and strand_idx == 0:
				print("    FIRST STRAND Tip point: ", final_pos)
			
			# Width tapers naturally from base to tip (real grass is triangular)
			# Use smooth taper - real grass tapers gradually
			var taper_factor = pow(t, 1.5)  # Smooth natural taper
			var width = lerp(base_width, tip_width, taper_factor)
			strand_widths.append(width)
		
		# Create cross-quad pattern for each strand (2 perpendicular quads)
		# This makes strands visible from all angles
		for quad_idx in range(2):
			var quad_angle = (quad_idx * PI / 2.0) + (strand_angle * 0.3)  # Perpendicular quads with slight rotation
			
			# Create quads along the strand path
			for seg in range(segments):
				var p0 = strand_points[seg]
				var p1 = strand_points[seg + 1]
				var w0 = strand_widths[seg]
				var w1 = strand_widths[seg + 1]
				
				# Calculate direction along strand
				var forward = (p1 - p0).normalized()
				
				# Calculate right vector perpendicular to strand
				# For cross-quad, we need perpendicular vectors that rotate around the strand
				var up = Vector3.UP
				var right_unrotated = forward.cross(up)
				if right_unrotated.length() < 0.1:
					right_unrotated = Vector3(1, 0, 0).cross(forward)
				right_unrotated = right_unrotated.normalized()
				
				# Create a second perpendicular vector
				var up_perp = forward.cross(right_unrotated).normalized()
				
				# Rotate around forward axis for quad angle
				var cos_a = cos(quad_angle)
				var sin_a = sin(quad_angle)
				var right = (right_unrotated * cos_a + up_perp * sin_a).normalized()
				
				# Create quad vertices
				var v0 = p0 - right * w0 * 0.5
				var v1 = p0 + right * w0 * 0.5
				var v2 = p1 + right * w1 * 0.5
				var v3 = p1 - right * w1 * 0.5
				
				vertices.append(v0)
				vertices.append(v1)
				vertices.append(v2)
				vertices.append(v3)
				
				# Calculate proper normal for lighting
				var normal = (v1 - v0).cross(v2 - v0).normalized()
				normals.append(normal)
				normals.append(normal)
				normals.append(normal)
				normals.append(normal)
				
				# UVs for gradient (base = 0, tip = 1)
				var uv_t0 = float(seg) / float(segments)
				var uv_t1 = float(seg + 1) / float(segments)
				uvs.append(Vector2(0, 1.0 - uv_t0))
				uvs.append(Vector2(1, 1.0 - uv_t0))
				uvs.append(Vector2(1, 1.0 - uv_t1))
				uvs.append(Vector2(0, 1.0 - uv_t1))
				
				# Two triangles per quad
				var base = vertices.size() - 4
				indices.append(base + 0)
				indices.append(base + 1)
				indices.append(base + 2)
				indices.append(base + 2)
				indices.append(base + 3)
				indices.append(base + 0)
	
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	
	print("  - Total vertices: ", vertices.size())
	print("  - Total indices: ", indices.size())
	print("  - Total triangles: ", indices.size() / 3)
	
	var mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	
	# Force mesh to be seen as new by setting a custom name
	mesh.resource_name = "RealisticGrassMesh_v2_" + str(Time.get_unix_time_from_system())
	
	print("  - Mesh created successfully!")
	print("  - Mesh name: ", mesh.resource_name)
	print("  - Vertex count: ", vertices.size())
	print("  - Triangle count: ", indices.size() / 3)
	print("=== GRASS MESH COMPLETE ===")
	
	return mesh

func create_genshin_grass_material() -> ShaderMaterial:
	print("Creating grass material with noise-based wind and character interaction...")
	var shader = Shader.new()
	
	# Shader code using noise textures and character-based pushing
	var shader_code = """
shader_type spatial;

render_mode cull_disabled, unshaded;

uniform float wind_speed = 0.2;
uniform float wind_strength = 2.0;
// How big, in world space, is the noise texture
// wind will tile every wind_texture_tile_size
uniform float wind_texture_tile_size = 20.0;
uniform float wind_vertical_strength = 0.3;
uniform vec2 wind_horizontal_direction = vec2(1.0,0.5);
uniform sampler2D color_ramp : hint_black_albedo;
// we need a tiling noise here!
uniform sampler2D wind_noise : hint_black;
uniform vec3 character_position;
uniform float character_radius = 3.0;
uniform sampler2D character_distance_falloff_curve : hint_black_albedo;
uniform float character_push_strength = 1.0;

varying float debug_wind;

void vertex() {
	vec3 world_vert = (WORLD_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 normalized_wind_direction = normalize(wind_horizontal_direction);
	vec2 world_uv = world_vert.xz / wind_texture_tile_size + normalized_wind_direction * TIME * wind_speed;
	
	// we displace only the top part of the mesh
	// note that this means that the mesh needs to have UV in a way that the bottom of UV space
	// is at the top of the mesh
	float displacement_affect = (1.0 - UV.y);
	
	float wind_noise_intensity = (textureLod(wind_noise, world_uv , 0.0).r - 0.5);
	
	// We convert the direction of the wind into vertex space from world space
	// if we used it directly in vertex space, rotated blades of grass wouldn't behave properly
	vec2 vert_space_horizontal_dir = (inverse(WORLD_MATRIX) * vec4(wind_horizontal_direction, 0.0,0.0)).xy;
	vert_space_horizontal_dir = normalize(vert_space_horizontal_dir);
	
	vec3 bump_wind = vec3(
		wind_noise_intensity * vert_space_horizontal_dir.x,
		1.0 - wind_noise_intensity,
		wind_noise_intensity * vert_space_horizontal_dir.y 
	);
	normalize(bump_wind);
	bump_wind *= vec3(
		wind_strength,
		wind_vertical_strength,
		wind_strength
	);
	VERTEX += bump_wind * displacement_affect;
	
	// At the moment the blades are pushed away in a perfectly circular manner.
	// We could distort the distance to the character based on a noise, to break a bit the
	// circular shape. We could distort the falloff by sampling in a noise based on the xz coordinates.
	// The task is left to the reader
	
	vec3 dir_to_character = character_position - WORLD_MATRIX[3].xyz;
	// uncomment the following line to have a horizontal only character push
//	dir_to_character.y = 0.0;
	float distance_to_character = length(dir_to_character);
	float falloff = 1.0 - smoothstep(0.0, 1.0, distance_to_character/character_radius);
	
	// Because we operate in vertex space, we need to convert the direction to the character
	// in vertex space. Otherwise, it wouldn't work for rotated blades of grass.
	// comment the next line to observe how the blades are not all facing away from the character.
	dir_to_character = (inverse(WORLD_MATRIX) * vec4(dir_to_character, 0.0)).xyz;
	dir_to_character = normalize(dir_to_character);
	
	// sample the curve based on how far we are from the character, in normalized coordinates
	float falloff_curve = texture(character_distance_falloff_curve, vec2(falloff)).x;
	
	// direction to character is inverted because we want to point away from it
	VERTEX += normalize(-dir_to_character) * falloff_curve * character_push_strength * displacement_affect;
}

void fragment() {
	ALBEDO = texture(color_ramp, vec2(1.0 - UV.y, 0)).rgb ;
}
"""
	# Assign the shader code
	shader.code = shader_code
	print("Shader code assigned, length: ", shader_code.length())
	
	var material = ShaderMaterial.new()
	material.shader = shader
	
	# Set default values for uniforms
	material.set_shader_parameter("wind_speed", 0.2)
	material.set_shader_parameter("wind_strength", 2.0)
	material.set_shader_parameter("wind_texture_tile_size", 20.0)
	material.set_shader_parameter("wind_vertical_strength", 0.3)
	material.set_shader_parameter("wind_horizontal_direction", Vector2(1.0, 0.5))
	material.set_shader_parameter("character_radius", 3.0)
	material.set_shader_parameter("character_push_strength", 1.0)
	
	# Set character position (will be updated in _process)
	material.set_shader_parameter("character_position", Vector3.ZERO)
	
	# Create default textures if they don't exist
	var wind_noise_tex = create_default_noise_texture()
	var color_ramp_tex = create_default_color_ramp()
	var falloff_curve_tex = create_default_falloff_curve()
	
	material.set_shader_parameter("wind_noise", wind_noise_tex)
	material.set_shader_parameter("color_ramp", color_ramp_tex)
	material.set_shader_parameter("character_distance_falloff_curve", falloff_curve_tex)
	
	print("Material created successfully with default textures")
	print("NOTE: You may want to replace wind_noise, color_ramp, and character_distance_falloff_curve with custom textures")
	
	return material

func create_default_noise_texture() -> ImageTexture:
	# Create a simple noise texture as fallback
	var noise = FastNoiseLite.new()
	noise.seed = 12345
	noise.noise_type = FastNoiseLite.TYPE_PERLIN
	noise.frequency = 0.1
	
	var image = Image.create(256, 256, false, Image.FORMAT_R8)
	image.fill(Color.BLACK)
	
	for x in range(256):
		for y in range(256):
			var noise_value = noise.get_noise_2d(x, y)
			# Convert from -1 to 1 range to 0 to 1
			var normalized = (noise_value + 1.0) * 0.5
			image.set_pixel(x, y, Color(normalized, normalized, normalized, 1.0))
	
	var texture = ImageTexture.new()
	texture.create_from_image(image)
	return texture

func create_default_color_ramp() -> ImageTexture:
	# Create a green color ramp from dark to light
	var image = Image.create(256, 1, false, Image.FORMAT_RGB8)
	
	for x in range(256):
		var t = float(x) / 255.0
		# Green gradient: dark at base (x=0) to bright at top (x=255)
		var color = Color(
			lerp(0.12, 0.70, t),  # R
			lerp(0.45, 0.95, t),  # G
			lerp(0.15, 0.50, t)   # B
		)
		image.set_pixel(x, 0, color)
	
	var texture = ImageTexture.new()
	texture.create_from_image(image)
	return texture

func create_default_falloff_curve() -> ImageTexture:
	# Create a smooth falloff curve (1.0 at distance 0, 0.0 at distance 1)
	var image = Image.create(256, 1, false, Image.FORMAT_R8)
	
	for x in range(256):
		var t = float(x) / 255.0
		# Smooth falloff curve
		var falloff = 1.0 - smoothstep(0.0, 1.0, t)
		image.set_pixel(x, 0, Color(falloff, falloff, falloff, 1.0))
	
	var texture = ImageTexture.new()
	texture.create_from_image(image)
	return texture

func setup_performance_ui():
	# Create a CanvasLayer for the UI
	var canvas = CanvasLayer.new()
	canvas.name = "PerformanceUI"
	get_tree().root.add_child(canvas)
	
	# Create a Label for FPS display
	var label = Label.new()
	label.name = "FPSLabel"
	label.position = Vector2(10, 10)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 2)
	label.text = "FPS: -- | Grass: --"
	label.z_index = 100
	canvas.add_child(label)
	fps_label = label

func _process(delta):
	# Update character position in shader if material and player exist
	if grass_material and player_node and is_instance_valid(player_node):
		var char_pos = player_node.global_position
		grass_material.set_shader_parameter("character_position", char_pos)
	
	if show_performance_stats and fps_label:
		# Update FPS stats
		var current_fps = Engine.get_frames_per_second()
		performance_stats.current_fps = current_fps
		performance_stats.frame_count += 1
		
		# Track min/max
		if current_fps < performance_stats.min_fps:
			performance_stats.min_fps = current_fps
		if current_fps > performance_stats.max_fps:
			performance_stats.max_fps = current_fps
		
		# Calculate rolling average (last 60 frames)
		performance_stats.fps_samples.append(current_fps)
		if performance_stats.fps_samples.size() > 60:
			performance_stats.fps_samples.pop_front()
		
		var sum = 0.0
		for fps in performance_stats.fps_samples:
			sum += fps
		performance_stats.avg_fps = sum / performance_stats.fps_samples.size()
		
		# Update label
		var fps_color = Color.WHITE
		if current_fps < 30:
			fps_color = Color.RED
		elif current_fps < 45:
			fps_color = Color.YELLOW
		elif current_fps < 60:
			fps_color = Color.ORANGE
		
		var status = "LAGGING" if current_fps < 30 else ("OK" if current_fps >= 60 else "SLOW")
		fps_label.text = "FPS: %d (Avg: %d) | Grass: %s | Status: %s" % [current_fps, int(performance_stats.avg_fps), grass_count, status]
		fps_label.add_theme_color_override("font_color", fps_color)

func _input(event):
	if not enable_performance_testing:
		return
	
	if event is InputEventKey and event.pressed:
		var regenerate = false
		
		if event.keycode == KEY_UP or event.keycode == KEY_EQUAL:
			grass_count += 10000
			regenerate = true
			print("Increased grass count to: ", grass_count)
		elif event.keycode == KEY_DOWN or event.keycode == KEY_MINUS:
			grass_count = max(1000, grass_count - 10000)  # Minimum 1000
			regenerate = true
			print("Decreased grass count to: ", grass_count)
		elif event.keycode == KEY_R:
			regenerate = true
			print("Regenerating grass with count: ", grass_count)
		
		if regenerate:
			# Reset performance stats
			performance_stats.min_fps = 999.0
			performance_stats.max_fps = 0.0
			performance_stats.fps_samples.clear()
			performance_stats.avg_fps = 60.0
			
			# Regenerate grass
			generate_grass()
