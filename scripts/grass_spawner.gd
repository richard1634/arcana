extends MultiMeshInstance3D

# Important. Do not recompute noise here.
# Terrain has extra shaping (flatten center, falloff).
# Always ask terrain for height.

@export var terrain_path: NodePath
@export var grass_count: int = 800000  # Reduced density for faster loading
@export var use_distance_lod: bool = true  # Use distance-based LOD for performance
@export var lod_near_distance: float = 60.0  # Closer high-quality range
@export var lod_mid_distance: float = 120.0  # Mid-quality range tightened
@export var lod_far_distance: float = 180.0  # Far-quality range tightened
@export var area_size: Vector2 = Vector2(400, 400)  # Smaller coverage area
@export var min_y_offset: float = 0.0
@export var max_y_offset: float = 0.15
@export var use_repo_mesh = true  # Use the grass_triangle.obj mesh from repository
@export var grass_mesh_path = "res://Assets/grass_triangle.obj"  # Path to grass mesh
@export var grass_scale: float = 0.5  # Overall scale of grass (1.0 = original size, 0.5 = half size)
@export var base_width_scale: float = 0.6  # Scale for base width (1.0 = original, 0.6 = narrower base)
@export var height_scale: float = 0.4  # Additional height scale to make grass shorter (0.4 = 40% of normal height)

var terrain: Node
var density_noise: FastNoiseLite
var grass_material: ShaderMaterial = null  # Store material reference for updating character position
var player_node: Node3D = null  # Reference to player for character position
var grass_lod_nodes: Array[MultiMeshInstance3D] = []  # Array of LOD nodes for distance-based quality
var lod_spawn_counts: Array[int] = [0, 0, 0]  # Track spawned count per LOD layer

func _ready() -> void:
	# Wait one frame for terrain to initialize
	await get_tree().process_frame
	
	# Setup density noise for natural distribution
	density_noise = FastNoiseLite.new()
	density_noise.seed = 54321
	density_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	density_noise.frequency = 0.08  # Scale of density variation
	
	# Find terrain node
	if terrain_path != NodePath(""):
		terrain = get_node(terrain_path)
	else:
		var potential_terrain = get_parent().get_node_or_null("Terrain/MeshInstance3D")
		if potential_terrain:
			terrain = potential_terrain
	
	if terrain == null:
		push_warning("GrassSpawner: no terrain found")
		return
	
	# Find player node for character position updates
	player_node = get_tree().get_first_node_in_group("player")
	if not player_node:
		# Try to find player in parent or scene
		player_node = get_parent().get_node_or_null("Player")
		if not player_node:
			player_node = get_tree().get_first_node_in_group("Player")
	
	if player_node:
		print("GrassSpawner: Found player node, will update character position in shader")
	else:
		print("GrassSpawner: No player node found, character position will be Vector3.ZERO")
	
	if use_distance_lod:
		_setup_multimesh_lod()
	else:
		_setup_multimesh()
	_spawn_grass()
	
	# Performance optimizations for maximum density
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	
	# Aggressive visibility culling for maximum density
	visibility_range_begin = 0.0
	visibility_range_end = 120.0  # Reduced from 150 for better performance
	visibility_range_begin_margin = 5.0  # Reduced margins
	visibility_range_end_margin = 15.0
	visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	
	# Additional performance optimizations
	extra_cull_margin = 0.0  # Tight culling

func _setup_multimesh() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = grass_count
	
	# Set the mesh for the multimesh
	var grass_mesh = _create_grass_mesh()
	mm.mesh = grass_mesh
	
	# Debug: Verify mesh is assigned
	print("=== MULTIMESH SETUP ===")
	if mm.mesh:
		print("  - Mesh assigned: ", mm.mesh.get_class())
		print("  - Mesh resource path: ", mm.mesh.resource_path if mm.mesh.resource_path else "No path (generated)")
		if mm.mesh.get_surface_count() > 0:
			var arrays = mm.mesh.surface_get_arrays(0)
			if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX]:
				var vertices = arrays[Mesh.ARRAY_VERTEX]
				print("  - Final mesh vertex count: ", vertices.size())
				if vertices.size() == 6:
					print("  - *** FINAL CONFIRMATION: Using triangular mesh (6 vertices) ***")
				else:
					print("  - WARNING: Vertex count is ", vertices.size(), " (expected 6 for triangular mesh)")
		else:
			print("  - ERROR: Mesh has no surfaces!")
	else:
		print("  - CRITICAL ERROR: Mesh is NULL!")
	
	multimesh = mm
	grass_material = _create_grass_material()
	material_override = grass_material
	
	# Final check after assignment
	if multimesh and multimesh.mesh:
		print("  - MultiMesh assigned successfully")
		print("  - MultiMeshInstance3D visible: ", visible)

func _setup_multimesh_lod() -> void:
	# Create multiple MultiMesh layers with different visibility ranges for LOD
	print("=== SETTING UP DISTANCE-BASED LOD ===")
	
	var grass_mesh = _create_grass_mesh()
	grass_material = _create_grass_material()
	
	# Split grass into LOD layers based on distance
	# Near: High quality (0-50m)
	# Mid: Medium quality (50-100m) 
	# Far: Low quality (100-150m)
	
	var lod_distances = [lod_near_distance, lod_mid_distance, lod_far_distance]
	var lod_instance_counts = [
		int(grass_count * 0.4),  # 40% near
		int(grass_count * 0.35), # 35% mid
		int(grass_count * 0.25)  # 25% far
	]
	
	# Adjust total to match original count
	var total_lod = lod_instance_counts[0] + lod_instance_counts[1] + lod_instance_counts[2]
	if total_lod != grass_count:
		lod_instance_counts[2] += (grass_count - total_lod)  # Add remainder to far layer
	
	for lod_idx in range(3):
		var lod_mmi = MultiMeshInstance3D.new()
		lod_mmi.name = "GrassLOD" + str(lod_idx)
		add_child(lod_mmi)
		grass_lod_nodes.append(lod_mmi)
		
		var lod_mm = MultiMesh.new()
		lod_mm.mesh = grass_mesh
		lod_mm.transform_format = MultiMesh.TRANSFORM_3D
		lod_mm.instance_count = lod_instance_counts[lod_idx]
		
		lod_mmi.multimesh = lod_mm
		lod_mmi.material_override = grass_material
		
		# Disable visibility ranges - we want all grass visible, LOD is just for organization
		# Setting ranges too restrictively was causing grass to disappear
		lod_mmi.visibility_range_begin = -1.0  # -1 means no begin limit
		lod_mmi.visibility_range_end = -1.0  # -1 means no end limit (always visible)
		
		# Performance optimizations
		lod_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lod_mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		lod_mmi.extra_cull_margin = 0.0
		
		# Calculate distance info for debug print
		var start_dist = 0.0 if lod_idx == 0 else lod_distances[lod_idx - 1]
		var end_dist = lod_distances[lod_idx]
		print("  - LOD ", lod_idx, ": ", lod_instance_counts[lod_idx], " instances, range ", start_dist, "-", end_dist)
	
	print("  - Total LOD instances: ", lod_instance_counts[0] + lod_instance_counts[1] + lod_instance_counts[2])

func _create_grass_mesh() -> ArrayMesh:
	print("=== GRASS_SPAWNER: Creating grass mesh ===")
	print("  - use_repo_mesh: ", use_repo_mesh)
	print("  - grass_mesh_path: ", grass_mesh_path)
	
	# Try to load repository mesh first
	if use_repo_mesh:
		print("  - Attempting to load repository mesh...")
		var loaded_resource = load(grass_mesh_path)
		print("  - Loaded resource type: ", loaded_resource.get_class() if loaded_resource else "null")
		
		if loaded_resource:
			if loaded_resource is ArrayMesh:
				print("  - SUCCESS: Using repository ArrayMesh")
				var arrays = loaded_resource.surface_get_arrays(0)
				if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX]:
					var vertices = arrays[Mesh.ARRAY_VERTEX]
					print("  - Mesh vertices: ", vertices.size())
					if vertices.size() == 6:
						print("  - *** CONFIRMED: Using triangular mesh (6 vertices) ***")
				return loaded_resource as ArrayMesh
			elif loaded_resource is Mesh:
				print("  - Loaded as Mesh, converting to ArrayMesh...")
				var mesh_resource = loaded_resource as Mesh
				if mesh_resource.get_surface_count() > 0:
					var arrays = mesh_resource.surface_get_arrays(0)
					var new_mesh = ArrayMesh.new()
					new_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
					print("  - SUCCESS: Converted Mesh to ArrayMesh")
					if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX]:
						var vertices = arrays[Mesh.ARRAY_VERTEX]
						print("  - Mesh vertices: ", vertices.size())
						if vertices.size() == 6:
							print("  - *** CONFIRMED: Using triangular mesh (6 vertices) ***")
					return new_mesh
				else:
					print("  - WARNING: Loaded mesh has no surfaces, using generated mesh")
			else:
				print("  - WARNING: Unexpected resource type: ", loaded_resource.get_class())
				print("  - Using generated mesh instead")
		else:
			print("  - ERROR: Failed to load mesh file!")
			print("  - Using generated mesh instead")
	else:
		print("  - use_repo_mesh is false, using generated mesh")
	
	# Fallback to procedural generation
	print("=== GRASS_SPAWNER: Creating REALISTIC grass mesh (procedural) ===")
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	
	var vertices = PackedVector3Array()
	var normals = PackedVector3Array()
	var uvs = PackedVector2Array()
	var indices = PackedInt32Array()
	
	# Natural grass tuft: Realistic individual blades
	var strands_per_tuft = 3  # Sparse, natural
	var base_height = 0.7
	var base_width = 0.03  # Thin (real grass)
	var tip_width = 0.002  # Sharp tip
	
	var rng = RandomNumberGenerator.new()
	rng.seed = 12345
	
	for strand_idx in range(strands_per_tuft):
		var strand_height = base_height * rng.randf_range(0.75, 1.25)
		var strand_angle = rng.randf_range(0, TAU)
		var strand_distance = rng.randf_range(0.08, 0.15)  # Much more spread at base
		
		# Natural branching - strands spread outward as they grow
		var branch_direction = strand_angle + rng.randf_range(-0.5, 0.5)
		var branch_amount = rng.randf_range(0.15, 0.3)
		
		# Control points that branch outward
		var curve_control_1_x = cos(branch_direction) * rng.randf_range(0.05, 0.15)
		var curve_control_1_z = sin(branch_direction) * rng.randf_range(0.05, 0.15)
		var curve_control_2_x = cos(branch_direction) * rng.randf_range(0.15, 0.25)
		var curve_control_2_z = sin(branch_direction) * rng.randf_range(0.15, 0.25)
		
		# Perpendicular variation for randomness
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
		
		var segments = 8
		var strand_points = PackedVector3Array()
		var strand_widths = PackedFloat32Array()
		
		for seg in range(segments + 1):
			var t = float(seg) / float(segments)
			
			var pos_x = base_offset_x
			var pos_y = strand_height * t
			var pos_z = base_offset_z
			
			# Cubic Bezier interpolation for natural curve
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
			
			# Natural taper
			var taper_factor = pow(t, 1.5)
			var width = lerp(base_width, tip_width, taper_factor)
			strand_widths.append(width)
		
		# Create cross-quad pattern (2 perpendicular quads per strand)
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
	
	print("  - Created ", strands_per_tuft, " strands, ", vertices.size(), " vertices")
	var grass_mesh = ArrayMesh.new()
	grass_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return grass_mesh

func _create_grass_material() -> ShaderMaterial:
	print("=== GRASS_SPAWNER: Creating noise-based grass material ===")
	var shader = Shader.new()
	
	# Noise-based shader with character interaction (from repository)
	shader.code = """
shader_type spatial;

render_mode depth_draw_opaque, cull_disabled, unshaded;

uniform float wind_speed = 0.2;
uniform float wind_strength = 2.0;
// How big, in world space, is the noise texture
// wind will tile every wind_texture_tile_size
uniform float wind_texture_tile_size = 20.0;
uniform float wind_vertical_strength = 0.3;
uniform vec2 wind_horizontal_direction = vec2(1.0,0.5);
uniform sampler2D color_ramp;
// we need a tiling noise here!
uniform sampler2D wind_noise;
uniform vec3 character_position;
uniform float character_radius = 3.0;
uniform sampler2D character_distance_falloff_curve;
uniform float character_push_strength = 1.0;

varying float debug_wind;
varying vec3 world_position;

void vertex() {
	// In Godot 4, use MODEL_MATRIX instead of WORLD_MATRIX
	vec3 world_vert = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_position = world_vert;
	vec2 normalized_wind_direction = normalize(wind_horizontal_direction);
	vec2 world_uv = world_vert.xz / wind_texture_tile_size + normalized_wind_direction * TIME * wind_speed;
	
	// we displace only the top part of the mesh
	// note that this means that the mesh needs to have UV in a way that the bottom of UV space
	// is at the top of the mesh
	float displacement_affect = (1.0 - UV.y);
	
	float wind_noise_intensity = (textureLod(wind_noise, world_uv , 0.0).r - 0.5);
	
	// We convert the direction of the wind into vertex space from world space
	// if we used it directly in vertex space, rotated blades of grass wouldn't behave properly
	vec2 vert_space_horizontal_dir = (inverse(MODEL_MATRIX) * vec4(wind_horizontal_direction, 0.0,0.0)).xy;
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
	
	// In Godot 4, MODEL_MATRIX[3] gives the translation/position
	vec3 dir_to_character = character_position - MODEL_MATRIX[3].xyz;
	// uncomment the following line to have a horizontal only character push
//	dir_to_character.y = 0.0;
	float distance_to_character = length(dir_to_character);
	float falloff = 1.0 - smoothstep(0.0, 1.0, distance_to_character/character_radius);
	
	// Because we operate in vertex space, we need to convert the direction to the character
	// in vertex space. Otherwise, it wouldn't work for rotated blades of grass.
	// comment the next line to observe how the blades are not all facing away from the character.
	dir_to_character = (inverse(MODEL_MATRIX) * vec4(dir_to_character, 0.0)).xyz;
	dir_to_character = normalize(dir_to_character);
	
	// sample the curve based on how far we are from the character, in normalized coordinates
	float falloff_curve = texture(character_distance_falloff_curve, vec2(falloff)).x;
	
	// direction to character is inverted because we want to point away from it
	VERTEX += normalize(-dir_to_character) * falloff_curve * character_push_strength * displacement_affect;
}

void fragment() {
	// Sample color ramp
	// The OBJ mesh has UV.y from ~0.4 (base) to 1.0 (top)
	// We use (1.0 - UV.y) to map: base (UV.y=0.4) → x=0.6, top (UV.y=1.0) → x=0.0
	vec2 ramp_uv = vec2(1.0 - UV.y, 0.0);
	vec3 grass_color = texture(color_ramp, ramp_uv).rgb;
	
	// Ensure we clamp to valid range and get proper colors
	// If texture is black or invalid, use fallback green
	if (length(grass_color) < 0.01) {
		// Fallback: use green gradient based on UV.y
		float t = UV.y;
		grass_color = mix(vec3(0.12, 0.45, 0.15), vec3(0.70, 0.95, 0.50), t);
	}
	
	// Ensure minimum brightness
	grass_color = max(grass_color, vec3(0.1, 0.2, 0.1));
	
	// Note: depth_draw_opaque in render_mode ensures proper depth testing
	// Camera near plane is set to 0.1 to prevent getting too close
	// This should prevent z-fighting and green artifacts when flying fast
	ALBEDO = grass_color;
}
"""
	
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
	
	# Create default textures
	var wind_noise_tex = _create_default_noise_texture()
	var color_ramp_tex = _create_default_color_ramp()
	var falloff_curve_tex = _create_default_falloff_curve()
	
	# Verify textures were created
	if not wind_noise_tex:
		print("  - ERROR: wind_noise texture is null!")
	if not color_ramp_tex:
		print("  - ERROR: color_ramp texture is null!")
	if not falloff_curve_tex:
		print("  - ERROR: falloff_curve texture is null!")
	
	material.set_shader_parameter("wind_noise", wind_noise_tex)
	material.set_shader_parameter("color_ramp", color_ramp_tex)
	material.set_shader_parameter("character_distance_falloff_curve", falloff_curve_tex)
	
	# Verify parameters were set
	var test_color_ramp = material.get_shader_parameter("color_ramp")
	if test_color_ramp:
		print("  - Color ramp parameter set successfully")
	else:
		print("  - ERROR: Color ramp parameter is null!")
	
	print("  - Material created with noise-based shader")
	print("  - Default textures assigned")
	
	return material

func _process(delta: float) -> void:
	# Update character position in shader if material and player exist
	if grass_material and player_node and is_instance_valid(player_node):
		var char_pos = player_node.global_position
		grass_material.set_shader_parameter("character_position", char_pos)

func _create_default_noise_texture() -> ImageTexture:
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

func _create_default_color_ramp() -> ImageTexture:
	# Create a green color ramp from dark to light
	# The shader samples with: texture(color_ramp, vec2(1.0 - UV.y, 0)).rgb
	# Looking at the OBJ file, UV.y ranges from ~0.4 (base) to 1.0 (top)
	# So: UV.y=0.4 (base) → samples x = 1.0 - 0.4 = 0.6 (should be dark)
	#     UV.y=1.0 (top) → samples x = 1.0 - 1.0 = 0.0 (should be bright)
	# This means: x=0 (left) = bright (top), x=1.0 (right) = dark (base)
	var image = Image.create(256, 1, false, Image.FORMAT_RGB8)
	
	print("  - Creating color ramp texture...")
	for x in range(256):
		var t = float(x) / 255.0
		# x=0 (left) should be top, x=255 (right) should be base
		# User wants gradient but scaled down (less dramatic)
		# So we use (1.0 - t) to reverse: lighter at t=0 (top), darker at t=1 (base)
		var gradient_t = 1.0 - t
		# Green gradient: dark at base to bright at top (original larger gradient)
		var color = Color(
			lerp(0.12, 0.70, gradient_t),  # R: dark green to bright green-yellow
			lerp(0.45, 0.95, gradient_t),  # G: medium green to very bright green
			lerp(0.15, 0.50, gradient_t)    # B: dark green to medium green
		)
		image.set_pixel(x, 0, color)
	
	# Debug: check first and last pixel
	var first_pixel = image.get_pixel(0, 0)
	var last_pixel = image.get_pixel(255, 0)
	var mid_pixel = image.get_pixel(128, 0)
	print("  - Color ramp: first pixel (x=0, top/bright): ", first_pixel)
	print("  - Color ramp: mid pixel (x=128): ", mid_pixel)
	print("  - Color ramp: last pixel (x=255, base/dark): ", last_pixel)
	
	# Create texture properly for Godot 4
	var texture = ImageTexture.create_from_image(image)
	if not texture:
		print("  - ERROR: Failed to create ImageTexture!")
		# Create a simple fallback texture with solid green
		var fallback_image = Image.create(256, 1, false, Image.FORMAT_RGB8)
		fallback_image.fill(Color(0.3, 0.7, 0.3))
		texture = ImageTexture.create_from_image(fallback_image)
	
	# Set texture flags for proper sampling (Godot 4 uses different flag system)
	if texture:
		# In Godot 4, filtering is enabled by default or set via resource flags
		# No need to set FLAG_FILTER manually for ImageTexture
		print("  - Color ramp texture created: ", texture.get_width(), "x", texture.get_height())
		
		# Verify texture has data
		var tex_image = texture.get_image()
		if tex_image:
			var test_pixel = tex_image.get_pixel(0, 0)
			print("  - Texture sample test (x=0): ", test_pixel)
		else:
			print("  - WARNING: Texture image is null!")
	else:
		print("  - CRITICAL ERROR: Texture is null after creation!")
	
	return texture

func _create_default_falloff_curve() -> ImageTexture:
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

func _spawn_grass() -> void:
	var terrain_origin: Vector3 = terrain.global_transform.origin
	var terrain_size_x: float = float(terrain.width) * terrain.vertex_spacing
	var terrain_size_z: float = float(terrain.depth) * terrain.vertex_spacing
	
	seed(12345)  # Reproducible placement
	
	var spawned_count = 0
	var attempts = 0
	# Optimized: Reduced max attempts multiplier for better performance with high density
	var max_attempts = grass_count * 2  # Reduced from 3 to 2 for faster spawning
	
	while spawned_count < grass_count and attempts < max_attempts:
		attempts += 1
		
		# Pick random position
		var world_x := terrain_origin.x + randf_range(0.0, terrain_size_x)
		var world_z := terrain_origin.z + randf_range(0.0, terrain_size_z)
		
		# Use density noise to create natural clumping
		var density = density_noise.get_noise_2d(world_x, world_z)
		density = (density + 1.0) * 0.5  # Remap to [0, 1]
		
		# Higher density = more likely to spawn grass
		# Very low threshold for maximum density - nearly covering the floor
		# Optimized: cache random value
		var random_val = randf()
		if random_val > density * 0.2:  # Very low threshold for maximum coverage
			continue
		
		var ground_y: float = terrain.get_height_at(world_x, world_z)
		
		# Add slight random height offset for natural variation
		ground_y += randf_range(min_y_offset, max_y_offset)
		
		# Build transform: rotation first, then translate
		var rot := randf() * TAU
		
		# Add random scale variation for height differences
		# Slightly reduced range for better performance with high density (0.75 to 1.3)
		var random_scale := randf_range(0.75, 1.3)
		
		# Apply overall grass scale and base width scale
		# Make base thinner (X and Z scaled down more) while keeping height
		var scale_xz = grass_scale * base_width_scale * random_scale  # Narrower base
		var scale_y = grass_scale * random_scale  # Overall height scale
		
		var basis := Basis().rotated(Vector3.UP, rot).scaled(Vector3(scale_xz, scale_y, scale_xz))
		var xf := Transform3D(basis, Vector3(world_x, ground_y, world_z))
		
		# Assign to appropriate LOD layer based on distance from origin
		if use_distance_lod and grass_lod_nodes.size() > 0:
			var distance_from_origin = Vector2(world_x - terrain_origin.x, world_z - terrain_origin.z).length()
			var lod_idx = 0
			# Determine which LOD layer based on distance
			if distance_from_origin > lod_mid_distance:
				lod_idx = 2  # Far
			elif distance_from_origin > lod_near_distance:
				lod_idx = 1  # Mid
			else:
				lod_idx = 0  # Near
			
			# Add to appropriate LOD layer if it has space
			# If target LOD is full, try to add to any available LOD
			var target_lod_mm = grass_lod_nodes[lod_idx].multimesh
			if target_lod_mm and lod_spawn_counts[lod_idx] < target_lod_mm.instance_count:
				target_lod_mm.set_instance_transform(lod_spawn_counts[lod_idx], xf)
				lod_spawn_counts[lod_idx] += 1
				spawned_count += 1
			else:
				# Target LOD is full, try other LODs
				for fallback_idx in range(3):
					var fallback_mm = grass_lod_nodes[fallback_idx].multimesh
					if fallback_mm and lod_spawn_counts[fallback_idx] < fallback_mm.instance_count:
						fallback_mm.set_instance_transform(lod_spawn_counts[fallback_idx], xf)
						lod_spawn_counts[fallback_idx] += 1
						spawned_count += 1
						break
		else:
			multimesh.set_instance_transform(spawned_count, xf)
			spawned_count += 1
