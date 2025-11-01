extends Node3D

func _ready():
	print("=== MULTIMESH DEBUG TEST ===")
	
	# Create a MultiMeshInstance3D
	var mmi = MultiMeshInstance3D.new()
	add_child(mmi)
	
	# Create MultiMesh
	var mm = MultiMesh.new()
	
	# Create a simple mesh - just a box for testing
	var box = BoxMesh.new()
	box.size = Vector3(1, 3, 1)
	
	# Assign mesh to multimesh
	mm.mesh = box
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = 10
	
	print("MultiMesh created:")
	print("  - Mesh: ", mm.mesh)
	print("  - Instance count: ", mm.instance_count)
	print("  - Transform format: ", mm.transform_format)
	
	# Set transforms for each instance
	for i in range(10):
		var t = Transform3D()
		t.origin = Vector3(i * 3, 1.5, 0)  # Space them out in a line
		mm.set_instance_transform(i, t)
		print("  - Instance ", i, " at: ", t.origin)
	
	# Assign multimesh to the instance
	mmi.multimesh = mm
	
	# Create material
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(1, 0, 1)  # Magenta
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mmi.material_override = mat
	
	print("MultiMeshInstance3D setup:")
	print("  - MultiMesh assigned: ", mmi.multimesh != null)
	print("  - Material: ", mat.albedo_color)
	print("  - Visible: ", mmi.visible)
	print("  - Layers: ", mmi.layers)
	
	# Check if it's in the scene tree
	print("  - Is in tree: ", mmi.is_inside_tree())
	print("  - Global position: ", mmi.global_position)
	
	# Create a regular MeshInstance3D for comparison
	var regular = MeshInstance3D.new()
	regular.mesh = box
	regular.position = Vector3(0, 1.5, 5)  # Behind the multimesh line
	regular.material_override = mat
	add_child(regular)
	print("Added regular MeshInstance3D at (0, 1.5, 5) for comparison")
	
	print("=== TEST COMPLETE ===")
	print("You should see:")
	print("  - 10 MAGENTA boxes in a line (MultiMesh)")
	print("  - 1 MAGENTA box at (0, 1.5, 5) (regular mesh)")

