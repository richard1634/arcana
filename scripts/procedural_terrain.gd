@tool
extends MeshInstance3D

@export var width: int = 200           # number of vertices in X
@export var depth: int = 200           # number of vertices in Z
@export var vertex_spacing: float = 1.0  # spacing between vertices
@export var noise_scale: float = 0.05  # how stretched the noise is
@export var max_height: float = 8.0    # highest point
@export var terrain_seed: int = 1234   # for reproducible maps

var noise := FastNoiseLite.new()

func _ready() -> void:
	_setup_noise()
	mesh = _generate_mesh()

func regenerate() -> void:
	_setup_noise()
	mesh = _generate_mesh()

func _setup_noise() -> void:
	noise.seed = terrain_seed
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	noise.frequency = noise_scale

func _generate_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Store vertices so we can reuse them when adding triangles
	var vertices: Array[Vector3] = []
	vertices.resize(width * depth)

	var i := 0
	for z in range(depth):
		for x in range(width):
			var h := noise.get_noise_2d(x, z)  # returns [-1, 1]
			# remap to [0, 1]
			h = (h + 1.0) * 0.5
			var y := h * max_height
			var pos := Vector3(x * vertex_spacing, y, z * vertex_spacing)
			vertices[i] = pos
			i += 1

	# Build triangles
	for z in range(depth - 1):
		for x in range(width - 1):
			var top_left := z * width + x
			var top_right := top_left + 1
			var bottom_left := (z + 1) * width + x
			var bottom_right := bottom_left + 1

			# triangle 1
			st.add_vertex(vertices[top_left])
			st.add_vertex(vertices[bottom_left])
			st.add_vertex(vertices[top_right])

			# triangle 2
			st.add_vertex(vertices[top_right])
			st.add_vertex(vertices[bottom_left])
			st.add_vertex(vertices[bottom_right])

	st.generate_normals()
	st.generate_tangents()
	var arr_mesh := st.commit()
	
	# Create collision shape for the terrain
	create_trimesh_collision()
	
	return arr_mesh

func _get_configuration_warnings() -> PackedStringArray:
	return []
