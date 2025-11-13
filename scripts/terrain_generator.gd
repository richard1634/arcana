@tool
extends MeshInstance3D

@export var width: int = 500  # Scaled up 2x
@export var depth: int = 500  # Scaled up 2x
@export var vertex_spacing: float = 1.0
@export var max_height: float = 12.0
@export var terrain_seed: int = 1234
@export var base_frequency: float = 0.03  # Lower frequency for smoother, larger features
@export var ridge_strength: float = 2.0  # Reduced ridge for less harsh peaks
@export var center_flat_radius: float = 50.0  # Scaled up 2x
@export var auto_regen: bool = false

var base_noise := FastNoiseLite.new()
var ridge_noise := FastNoiseLite.new()
var warp_noise := FastNoiseLite.new()

# Store heightmap for grass queries
var heightmap := PackedFloat32Array()

func _ready() -> void:
	if not Engine.is_editor_hint():
		_setup_noise()
		mesh = _generate_mesh()
		# Manually create collision
		await get_tree().process_frame
		if get_parent() is StaticBody3D:
			create_collision()
		

func _process(_delta):
	if Engine.is_editor_hint() and auto_regen:
		_setup_noise()
		mesh = _generate_mesh()

func regenerate() -> void:
	_setup_noise()
	mesh = _generate_mesh()

func _setup_noise() -> void:
	# Base terrain noise
	base_noise.seed = terrain_seed
	base_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	base_noise.frequency = base_frequency
	
	# Ridge detail noise - use higher frequency for detail
	ridge_noise.seed = terrain_seed + 1
	ridge_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	ridge_noise.frequency = base_frequency * 3.0
	
	# Remove domain warp noise for smoother terrain
	# warp_noise.seed = terrain_seed + 2
	# warp_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	# warp_noise.frequency = 0.03

func _generate_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var vertices: Array[Vector3] = []
	vertices.resize(width * depth)
	
	# Initialize heightmap
	heightmap = PackedFloat32Array()
	heightmap.resize(width * depth)

	var center := Vector2(width * vertex_spacing * 0.5, depth * vertex_spacing * 0.5)
	var max_dist := center.length()

	var i := 0
	for z in range(depth):
		for x in range(width):
			var wx = x * vertex_spacing
			var wz = z * vertex_spacing
			var dist = Vector2(wx, wz).distance_to(center)

			# Get base height - no domain warp for smoother terrain
			var base_h = base_noise.get_noise_2d(wx * base_frequency, wz * base_frequency)
			var ridge_h = ridge_noise.get_noise_2d(wx * base_frequency * 3.0, wz * base_frequency * 3.0)
			
			# Remap from [-1, 1] to [0, 1]
			base_h = (base_h + 1.0) * 0.5
			ridge_h = (ridge_h + 1.0) * 0.5
			
			# Combine base and ridge for smooth rolling hills
			var height = (base_h * max_height) + (ridge_h - 0.5) * ridge_strength

			# Center flatten - smooth fighting arena in middle
			if dist < center_flat_radius:
				var t = dist / center_flat_radius
				t = t * t * (3.0 - 2.0 * t)  # smoothstep
				height = lerp(2.0, height, t)  # Flat at 2.0 height in center

			# Smooth edge falloff - remove harsh bowl effect
			var dist_ratio = clamp(dist / max_dist, 0.0, 1.0)
			var falloff = dist_ratio * dist_ratio  # Smoother falloff
			height = lerpf(height, height * 0.7, falloff * 0.5)  # Gentle edge lowering

			# Clamp minimum height
			height = max(height, 0.0)

			vertices[i] = Vector3(wx, height, wz)
			heightmap[i] = height
			i += 1

	# Build triangles
	for z in range(depth - 1):
		for x in range(width - 1):
			var tl = z * width + x
			var tr = tl + 1
			var bl = (z + 1) * width + x
			var br = bl + 1
			
			# Triangle 1
			st.add_vertex(vertices[tl])
			st.add_vertex(vertices[bl])
			st.add_vertex(vertices[tr])
			
			# Triangle 2
			st.add_vertex(vertices[tr])
			st.add_vertex(vertices[bl])
			st.add_vertex(vertices[br])

	st.generate_normals()
	st.generate_tangents()
	var arr_mesh := st.commit()
	
	return arr_mesh

func create_collision():
	# Remove any existing collision shapes
	var parent = get_parent()
	if not parent is StaticBody3D:
		return
	
	for child in parent.get_children():
		if child is CollisionShape3D:
			child.queue_free()
	
	# Create collision shape from the mesh
	var collision_shape = CollisionShape3D.new()
	var shape = mesh.create_trimesh_shape()
	collision_shape.shape = shape
	parent.add_child(collision_shape)
	collision_shape.owner = get_tree().edited_scene_root if Engine.is_editor_hint() else parent
	
	print("Terrain collision created!")

func _get_configuration_warnings() -> PackedStringArray:
	return []

func get_height_at(world_x: float, world_z: float) -> float:
	# convert world to local because terrain might be moved
	var local := to_local(Vector3(world_x, 0.0, world_z))
	var grid_x := int(round(local.x / vertex_spacing))
	var grid_z := int(round(local.z / vertex_spacing))
	
	if grid_x < 0 or grid_x >= width:
		return 0.0
	if grid_z < 0 or grid_z >= depth:
		return 0.0
	
	var idx := grid_z * width + grid_x
	return heightmap[idx]
