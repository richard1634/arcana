extends MultiMeshInstance3D

# Important. Do not recompute noise here.
# Terrain has extra shaping (flatten center, falloff).
# Always ask terrain for height.

@export var terrain_path: NodePath
@export var grass_count: int = 200000  # Very dense for lush natural coverage
@export var area_size: Vector2 = Vector2(250, 250)
@export var min_y_offset: float = 0.0
@export var max_y_offset: float = 0.15

var terrain: Node
var density_noise: FastNoiseLite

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
	
	_setup_multimesh()
	_spawn_grass()
	
	# Performance optimizations
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	
	# Add visibility culling for large grass counts
	visibility_range_begin = 0.0
	visibility_range_end = 150.0
	visibility_range_begin_margin = 10.0
	visibility_range_end_margin = 20.0
	visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF

func _setup_multimesh() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = grass_count
	
	# Set the mesh for the multimesh
	mm.mesh = _create_grass_mesh()
	
	multimesh = mm
	material_override = _create_grass_material()

func _create_grass_mesh() -> ArrayMesh:
	print("=== GRASS_SPAWNER: Creating REALISTIC grass mesh ===")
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
	var shader = Shader.new()
	shader.code = """
shader_type spatial;
render_mode cull_disabled, diffuse_toon;

uniform float wind_strength = 0.6;
uniform float wind_speed = 1.2;
uniform vec3 grass_dark = vec3(0.15, 0.50, 0.18);
uniform vec3 grass_light = vec3(0.60, 0.95, 0.40);

varying vec3 world_pos;
varying float v_height;
varying vec3 v_world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_height = UV.y;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	
	// Ghibli-style smooth, organic wind
	float time = TIME * wind_speed;
	
	// Natural wind with pockets - different areas move differently
	// Create wind pockets using spatial patterns
	float pocket_strength = sin(world_pos.x * 0.08 + world_pos.z * 0.12 + time * 0.3) * 0.3 + 0.7;  // Varying strength
	
	// Wind direction varies per pocket (creates swirling patterns)
	float wind_dir_base = sin(world_pos.x * 0.03 + world_pos.z * 0.05) * 2.0;  // Base direction per pocket
	float wind_dir_variation = sin(world_pos.x * 0.07 + world_pos.z * 0.09 + time * 0.5) * 0.5;  // Direction variation
	float wind_angle = wind_dir_base + wind_dir_variation;
	
	// Multi-frequency wind for natural motion (varies per pocket)
	float wind_x_base = sin(world_pos.x * 0.06 + time) * 0.7
	                  + sin(world_pos.x * 0.12 + time * 1.7) * 0.3;
	
	float wind_z_base = sin(world_pos.z * 0.08 + time * 1.3) * 0.7
	                  + sin(world_pos.z * 0.16 + time * 0.9) * 0.3;
	
	// Apply pocket-based direction and strength variation
	float wind_x = wind_x_base * cos(wind_angle) - wind_z_base * sin(wind_angle);
	float wind_z = wind_x_base * sin(wind_angle) + wind_z_base * cos(wind_angle);
	
	// Scale by pocket strength
	wind_x *= pocket_strength;
	wind_z *= pocket_strength;
	
	// Add local turbulence within pockets
	float turbulence_x = sin(world_pos.x * 0.15 + world_pos.z * 0.11 + time * 2.0) * 0.15;
	float turbulence_z = sin(world_pos.x * 0.13 + world_pos.z * 0.17 + time * 1.8) * 0.15;
	
	wind_x += turbulence_x;
	wind_z += turbulence_z;
	
	float wind_combined_x = wind_x * wind_strength * 0.3;
	float wind_combined_z = wind_z * wind_strength * 0.3;
	
	// Smooth bending - grass bends more at the top
	float bend = 1.0 - UV.y;
	bend = smoothstep(0.0, 1.0, bend);  // Smoother curve
	bend = pow(bend, 1.2);
	
	// Apply wind with directional variation (pockets move in different directions)
	VERTEX.x += wind_combined_x * bend;
	VERTEX.z += wind_combined_z * bend;
	
	// Subtle vertical bounce that varies by pocket
	float bounce_pattern = sin(world_pos.x * 0.1 + world_pos.z * 0.08 + time * 0.7);
	VERTEX.y += bounce_pattern * 0.02 * bend * pocket_strength;
}

void fragment() {
	// Ghibli-style vibrant, hand-painted grass colors
	float height_factor = v_height;
	
	// Gradient from dark at base to light at top
	vec3 grass_color = mix(grass_dark, grass_light, height_factor);
	
	// Add subtle warm tones at the top (sunlight)
	if (height_factor > 0.6) {
		vec3 warm_gold = vec3(0.9, 0.95, 0.75);
		float warm_amount = (height_factor - 0.6) / 0.4;
		grass_color = mix(grass_color, warm_gold, warm_amount * 0.3);
	}
	
	// Soft cel-shading with multiple bands (Ghibli style)
	vec3 light_dir = normalize(vec3(0.4, 0.8, 0.4));
	float NdotL = dot(v_world_normal, light_dir);
	
	// Three-tone cel shading
	float shade = 1.0;
	if (NdotL > 0.65) {
		shade = 1.2;  // Bright highlight
	} else if (NdotL > 0.3) {
		shade = 1.0;  // Mid-tone
	} else if (NdotL > -0.2) {
		shade = 0.75;  // Shadow
	} else {
		shade = 0.6;  // Deep shadow
	}
	
	grass_color *= shade;
	
	// Soft rim lighting for Ghibli glow
	vec3 view_dir = normalize(VIEW);
	float rim = 1.0 - max(dot(view_dir, v_world_normal), 0.0);
	rim = pow(rim, 2.5);
	
	// Warm rim light color
	vec3 rim_color = vec3(0.8, 0.9, 0.6);
	grass_color += rim_color * rim * 0.15 * height_factor;
	
	// Subtle ambient glow
	grass_color += grass_light * 0.1;
	
	// Output
	ALBEDO = grass_color;
	ROUGHNESS = 0.85;
	METALLIC = 0.0;
	SPECULAR = 0.05;
}
"""
	
	var material = ShaderMaterial.new()
	material.shader = shader
	return material

func _spawn_grass() -> void:
	var terrain_origin: Vector3 = terrain.global_transform.origin
	var terrain_size_x: float = float(terrain.width) * terrain.vertex_spacing
	var terrain_size_z: float = float(terrain.depth) * terrain.vertex_spacing
	
	seed(12345)  # Reproducible placement
	
	var spawned_count = 0
	var attempts = 0
	var max_attempts = grass_count * 3  # Give up after many attempts
	
	while spawned_count < grass_count and attempts < max_attempts:
		attempts += 1
		
		# Pick random position
		var world_x := terrain_origin.x + randf_range(0.0, terrain_size_x)
		var world_z := terrain_origin.z + randf_range(0.0, terrain_size_z)
		
		# Use density noise to create natural clumping
		var density = density_noise.get_noise_2d(world_x, world_z)
		density = (density + 1.0) * 0.5  # Remap to [0, 1]
		
		# Higher density = more likely to spawn grass
		if randf() > density * 0.6:  # Adjust multiplier to control density variation
			continue
		
		var ground_y: float = terrain.get_height_at(world_x, world_z)
		
		# Add slight random height offset for natural variation
		ground_y += randf_range(min_y_offset, max_y_offset)
		
		# Build transform: rotation first, then translate
		var rot := randf() * TAU
		
		# Add random scale variation for height differences (0.7 to 1.4 for more variety)
		var scale := randf_range(0.7, 1.4)
		var basis := Basis().rotated(Vector3.UP, rot).scaled(Vector3(scale, scale, scale))
		var xf := Transform3D(basis, Vector3(world_x, ground_y, world_z))
		
		multimesh.set_instance_transform(spawned_count, xf)
		spawned_count += 1
