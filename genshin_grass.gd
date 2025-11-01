extends Node3D

@export var grass_count = 10000
@export var spread_area = Vector2(95, 95)
@export var min_height = 0.6
@export var max_height = 1.4
@export var grass_seed = 12345

func _ready():
	print("=== GENSHIN-STYLE GRASS GENERATION ===")
	
	var mmi = MultiMeshInstance3D.new()
	add_child(mmi)
	
	var mm = MultiMesh.new()
	
	# Create cross-quad grass blade for better visibility
	var grass_mesh = create_grass_blade_mesh()
	
	mm.mesh = grass_mesh
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = grass_count
	mm.use_custom_data = true  # Enable per-instance custom data
	
	print("Creating ", grass_count, " grass blades with variations...")
	
	seed(grass_seed)
	
	# Position each grass blade with variation
	for i in range(grass_count):
		var t = Transform3D()
		
		# Random position
		var x = randf_range(-spread_area.x/2, spread_area.x/2)
		var z = randf_range(-spread_area.y/2, spread_area.y/2)
		t.origin = Vector3(x, 0, z)
		
		# Random rotation around Y axis
		var rotation_y = randf_range(0, TAU)
		t = t.rotated(Vector3.UP, rotation_y)
		
		# Random scale with natural variation
		var scale_x = randf_range(0.8, 1.2)
		var scale_y = randf_range(min_height, max_height)
		var scale_z = randf_range(0.8, 1.2)
		t = t.scaled(Vector3(scale_x, scale_y, scale_z))
		
		mm.set_instance_transform(i, t)
		
		# Custom data: (wind_offset_x, wind_offset_z, color_variation, bend_factor)
		var custom_data = Color(
			randf_range(-1.0, 1.0),  # Wind phase offset X
			randf_range(-1.0, 1.0),  # Wind phase offset Z
			randf_range(0.7, 1.3),   # Color brightness variation
			randf_range(0.8, 1.2)    # Wind bend strength variation
		)
		mm.set_instance_custom_data(i, custom_data)
	
	mmi.multimesh = mm
	
	# Apply Genshin-style shader material
	var grass_material = create_genshin_grass_material()
	mmi.material_override = grass_material
	
	# Set rendering layers
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # Grass typically doesn't cast shadows for performance
	
	print("Grass MultiMesh created successfully!")
	print("  - Instance count: ", mm.instance_count)
	print("  - Material: Genshin-style shader applied")
	print("=== GRASS COMPLETE ===")

func create_grass_blade_mesh() -> ArrayMesh:
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	
	# Tapered grass blade that gets narrower at the top
	var width_bottom = 0.08
	var width_top = 0.02
	var height = 1.2
	
	var vertices = PackedVector3Array()
	var normals = PackedVector3Array()
	var uvs = PackedVector2Array()
	var indices = PackedInt32Array()
	
	# Create TWO intersecting quads for better visibility
	# First quad
	vertices.append(Vector3(-width_bottom/2, 0, 0))
	vertices.append(Vector3(width_bottom/2, 0, 0))
	vertices.append(Vector3(width_top/2, height, 0))
	vertices.append(Vector3(-width_top/2, height, 0))
	
	# Second quad rotated 90 degrees
	vertices.append(Vector3(0, 0, -width_bottom/2))
	vertices.append(Vector3(0, 0, width_bottom/2))
	vertices.append(Vector3(0, height, width_top/2))
	vertices.append(Vector3(0, height, -width_top/2))
	
	# Normals
	for i in range(4):
		normals.append(Vector3(0, 0, 1))
	for i in range(4):
		normals.append(Vector3(1, 0, 0))
	
	# UVs (important for shader gradient!)
	for i in range(2):
		uvs.append(Vector2(0, 1))  # Bottom left
		uvs.append(Vector2(1, 1))  # Bottom right
		uvs.append(Vector2(1, 0))  # Top right
		uvs.append(Vector2(0, 0))  # Top left
	
	# Indices
	indices.append_array([0, 1, 2, 2, 3, 0])
	indices.append_array([4, 5, 6, 6, 7, 4])
	
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	
	var mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	
	return mesh

func create_genshin_grass_material() -> ShaderMaterial:
	var shader = Shader.new()
	shader.code = """
shader_type spatial;
render_mode cull_disabled, diffuse_lambert;

uniform float wind_strength = 0.8;
uniform float wind_speed = 1.5;

varying vec3 world_pos;
varying float v_height;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_height = UV.y;
	
	// Wind animation
	float time = TIME * wind_speed;
	float wind = sin(world_pos.x * 0.1 + time) + sin(world_pos.z * 0.15 + time * 0.7);
	wind *= wind_strength * 0.3;
	
	// Only bend the top part
	float bend = (1.0 - UV.y);
	bend = bend * bend;
	
	VERTEX.x += wind * bend;
	VERTEX.z += wind * bend * 0.5;
}

void fragment() {
	// Color gradient from dark green base to light green tip
	vec3 dark_green = vec3(0.15, 0.35, 0.1);
	vec3 light_green = vec3(0.4, 0.7, 0.2);
	
	float height = 1.0 - v_height;
	vec3 grass_color = mix(dark_green, light_green, height);
	
	// Darken the base
	grass_color *= mix(0.5, 1.0, height);
	
	ALBEDO = grass_color;
	ROUGHNESS = 0.9;
}
"""
	
	var material = ShaderMaterial.new()
	material.shader = shader
	
	return material
