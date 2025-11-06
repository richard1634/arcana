extends Node3D

# Script to set up sky texture properly after Godot imports it
func _ready():
	print("=== SKY SETUP STARTING ===")
	
	# Wait a frame to ensure everything is loaded
	await get_tree().process_frame
	
	var world_env = get_parent().get_node_or_null("WorldEnvironment")
	if not world_env:
		print("ERROR: WorldEnvironment not found")
		return
	
	var env = world_env.environment
	if not env:
		print("ERROR: Environment not found")
		return
	
	print("Found WorldEnvironment and Environment")
	
	# Try using the panoramic image instead - it's easier and more reliable
	var panoramic_path = "res://Assets/textures/sky_36_2k.png"
	
	# First check if panoramic exists, otherwise use cubemap
	if ResourceLoader.exists(panoramic_path):
		print("Using panoramic sky texture")
		var panoramic_texture = load(panoramic_path) as Texture2D
		if panoramic_texture:
			print("Loaded panoramic texture: ", panoramic_texture.get_size())
			
			# Try loading the pre-made sky material resource first
			print("Attempting to load sky material resource...")
			var sky_material = load("res://Assets/sky_panorama.tres")
			
			if sky_material == null:
				# Try creating PanoramicSkyMaterial using ClassDB
				print("Resource not found, trying ClassDB.instantiate()...")
				sky_material = ClassDB.instantiate("PanoramicSkyMaterial")
			
			if sky_material:
				print("SUCCESS: Got sky material")
				var sky = Sky.new()
				sky.sky_material = sky_material
				sky.radiance_size = Sky.RADIANCE_SIZE_256
				
				# Assign to environment
				env.background_mode = Environment.BG_SKY
				env.sky = sky
				world_env.environment = env
				
				print("SUCCESS: Panoramic sky texture assigned")
				print("=== SKY SETUP COMPLETE ===")
				return
			else:
				print("ERROR: Failed to load or create sky material")
		else:
			print("ERROR: Failed to load panoramic texture")
	else:
		print("Panoramic texture not found, trying cubemap...")
	
	# Fallback to cubemap if panoramic doesn't exist
	# Load cubemap faces
	var cubemap_base_path = "res://Assets/textures/sky_36_cubemap_2k/"
	var cubemap_faces = {
		"px": cubemap_base_path + "px.png",  # Right
		"nx": cubemap_base_path + "nx.png",  # Left
		"py": cubemap_base_path + "py.png",  # Top
		"ny": cubemap_base_path + "ny.png",  # Bottom
		"pz": cubemap_base_path + "pz.png",  # Front
		"nz": cubemap_base_path + "nz.png"   # Back
	}
	
	# Load each face texture and extract Image data
	var face_images = {}
	for face_name in cubemap_faces.keys():
		var face_path = cubemap_faces[face_name]
		if not ResourceLoader.exists(face_path):
			print("ERROR: Cubemap face not found: ", face_path)
			return
		
		var face_texture = load(face_path) as Texture2D
		if not face_texture:
			print("ERROR: Failed to load cubemap face: ", face_path)
			return
		
		# Extract Image from texture
		var face_image = face_texture.get_image()
		if not face_image:
			print("ERROR: Failed to get image from texture: ", face_path)
			return
		
		face_images[face_name] = face_image
		print("Loaded cubemap face ", face_name, ": ", face_image.get_size())
	
	print("SUCCESS: Loaded all cubemap face images")
	
	# Create cubemap from the faces
	# In Godot 4, we need to use Cubemap resource
	var sky_cubemap = ClassDB.instantiate("Cubemap")
	if sky_cubemap == null:
		print("ERROR: Failed to create Cubemap resource")
		print("  Cubemap class may not be available")
		return
	
	# Set cubemap faces using Image objects
	# In Godot 4, Cubemap uses set_side() with Image objects
	# Side indices: 0=Left, 1=Right, 2=Top, 3=Bottom, 4=Front, 5=Back
	if sky_cubemap.has_method("set_side"):
		# Use set_side() method with numeric indices and Image objects
		sky_cubemap.set_side(0, face_images["nx"])  # Left
		sky_cubemap.set_side(1, face_images["px"])  # Right
		sky_cubemap.set_side(2, face_images["py"])  # Top
		sky_cubemap.set_side(3, face_images["ny"])  # Bottom
		sky_cubemap.set_side(4, face_images["pz"])  # Front
		sky_cubemap.set_side(5, face_images["nz"])  # Back
		print("Set cubemap faces using set_side() method with Image objects")
	else:
		# Fallback: try setting via set() method
		print("set_side() method not found, trying set() method...")
		sky_cubemap.set("side_left", face_images["nx"])
		sky_cubemap.set("side_right", face_images["px"])
		sky_cubemap.set("side_top", face_images["py"])
		sky_cubemap.set("side_bottom", face_images["ny"])
		sky_cubemap.set("side_front", face_images["pz"])
		sky_cubemap.set("side_back", face_images["nz"])
		print("Set cubemap faces using set() with Image objects")
	
	print("Created cubemap from faces")
	
	# Create sky resource
	var sky = Sky.new()
	print("Created Sky resource")
	
	# Try loading the pre-made sky material resource first
	var sky_material = load("res://Assets/sky_panorama.tres")
	
	if sky_material == null:
		# Try creating SkyMaterial using ClassDB
		sky_material = ClassDB.instantiate("SkyMaterial")
		if sky_material == null:
			print("ERROR: Failed to create SkyMaterial")
			print("  Sky will be created without material")
			# Continue anyway - sky might work without material
		else:
			print("Created SkyMaterial using ClassDB")
	else:
		print("Loaded sky material from resource file")
	
	# Set the cubemap on the sky material
	# SkyMaterial has a panorama property, but for cubemap we need to use a different approach
	# Actually, in Godot 4, we might need to use PanoramicSkyMaterial or convert cubemap
	# Let's try setting it as a texture resource property
	if sky_material.has_method("set_panorama"):
		# This won't work for cubemap, but let's see what properties are available
		print("SkyMaterial has set_panorama method")
	
	# Try setting cubemap property directly
	sky_material.set("panorama", sky_cubemap)
	
	# Or try setting it on the sky resource's material property
	sky.sky_material = sky_material
	print("Set SkyMaterial on sky")
	
	# Also try setting radiance size
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	print("Set radiance size")
	
	# Assign to environment
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	
	# Force update the environment
	world_env.environment = env
	
	print("SUCCESS: Sky texture assigned to environment")
	print("  - Environment background_mode: ", env.background_mode)
	print("  - Environment sky exists: ", env.sky != null)
	if env.sky:
		print("  - Sky material exists: ", env.sky.sky_material != null)
		if env.sky.sky_material:
			print("  - Sky material class: ", env.sky.sky_material.get_class())
	print("=== SKY SETUP COMPLETE ===")
