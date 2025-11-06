extends Node3D

# Integration script to use Scatter addon with grass system
# This creates a bridge between Scatter and your existing grass MultiMesh system

@export var grass_prefab: PackedScene  # Your grass prefab scene
@export var use_scatter = true  # Enable/disable Scatter integration
@export var scatter_path_node: NodePath  # Path to Scatter node
@export var grass_density = 1000  # Density multiplier for Scatter

var scatter_node = null
var grass_multimesh: MultiMeshInstance3D = null

func _ready():
	if not use_scatter:
		print("Scatter integration disabled")
		return
	
	# Try to find Scatter node
	if scatter_path_node:
		scatter_node = get_node(scatter_path_node)
	else:
		# Try to find in children
		for child in get_children():
			if child.get_script() and child.get_script().resource_path.contains("scatter"):
				scatter_node = child
				break
	
	if not scatter_node:
		print("WARNING: Scatter node not found. Please set scatter_path_node or add Scatter as child.")
		print("Scatter integration disabled")
		use_scatter = false
		return
	
	print("Scatter integration enabled")
	print("  - Scatter node: ", scatter_node.name)
	
	# Wait for Scatter to generate
	await get_tree().process_frame
	await get_tree().process_frame
	
	# Get scattered instances from Scatter
	generate_grass_from_scatter()

func generate_grass_from_scatter():
	"""Convert Scatter instances to MultiMesh grass"""
	if not scatter_node:
		return
	
	# Create MultiMeshInstance3D for grass
	grass_multimesh = MultiMeshInstance3D.new()
	grass_multimesh.name = "ScatterGrassMultiMesh"
	add_child(grass_multimesh)
	
	# Create MultiMesh
	var mm = MultiMesh.new()
	
	# Use your existing grass mesh
	var grass_mesh = create_grass_mesh()
	mm.mesh = grass_mesh
	mm.transform_format = MultiMesh.TRANSFORM_3D
	
	# Get all scattered children from Scatter node
	var scattered_instances = []
	collect_scatter_instances(scatter_node, scattered_instances)
	
	print("Found ", scattered_instances.size(), " scattered instances")
	
	mm.instance_count = scattered_instances.size()
	mm.use_custom_data = true
	
	# Copy transforms from Scatter instances
	for i in range(scattered_instances.size()):
		var instance = scattered_instances[i]
		if is_instance_valid(instance):
			mm.set_instance_transform(i, instance.global_transform)
			
			# Custom data for wind variation
			var custom_data = Color(
				randf_range(-1.0, 1.0),  # Wind phase offset X
				randf_range(-1.0, 1.0),  # Wind phase offset Z
				randf_range(0.7, 1.3),   # Color brightness variation
				randf_range(0.8, 1.2)    # Wind bend strength variation
			)
			mm.set_instance_custom_data(i, custom_data)
	
	grass_multimesh.multimesh = mm
	
	# Apply your grass material
	var grass_material = get_grass_material()
	grass_multimesh.material_override = grass_material
	grass_multimesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	grass_multimesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	
	# Hide original Scatter instances (optional)
	hide_scatter_instances(scatter_node)
	
	print("Grass MultiMesh created from Scatter: ", mm.instance_count, " instances")

func collect_scatter_instances(node: Node, instances: Array):
	"""Recursively collect all MeshInstance3D children from Scatter"""
	if node is MeshInstance3D:
		instances.append(node)
	
	for child in node.get_children():
		collect_scatter_instances(child, instances)

func hide_scatter_instances(node: Node):
	"""Hide original Scatter instances after converting to MultiMesh"""
	for child in node.get_children():
		if child is MeshInstance3D:
			child.visible = false
		hide_scatter_instances(child)

func create_grass_mesh() -> ArrayMesh:
	"""Create or get grass mesh - uses your existing grass mesh generation"""
	# Try to get mesh from genshin_grass script
	var genshin_grass = get_node_or_null("../GenshinGrass")
	if genshin_grass and genshin_grass.has_method("create_grass_blade_mesh"):
		return genshin_grass.create_grass_blade_mesh()
	
	# Fallback: create simple grass mesh
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	
	var vertices = PackedVector3Array([
		Vector3(-0.05, 0, 0),
		Vector3(0.05, 0, 0),
		Vector3(0.05, 0.7, 0),
		Vector3(-0.05, 0.7, 0)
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
	
	var mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func get_grass_material() -> ShaderMaterial:
	"""Get or create grass material - uses your existing material"""
	var genshin_grass = get_node_or_null("../GenshinGrass")
	if genshin_grass and genshin_grass.has_method("create_genshin_grass_material"):
		return genshin_grass.create_genshin_grass_material()
	
	# Fallback: create simple material
	var material = StandardMaterial3D.new()
	material.albedo_color = Color(0.25, 0.55, 0.15)
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material

