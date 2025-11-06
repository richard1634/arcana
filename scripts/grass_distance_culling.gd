extends Node3D

# Distance-based grass culling system from godot-grass repository
# This manages visibility of grass chunks based on distance from player

var grass_chunks = []
var current_grass

var first_frame = true

@export var grass_cull_distance = 50.0
@export var update_interval = 0.1  # Update every 0.1 seconds for performance

var player_node = null
var update_timer = null

func _ready():
	# Find all grass children (chunks or MultiMeshInstance3D nodes)
	for child in get_children():
		if child is MultiMeshInstance3D or child.has_method("set_visible"):
			grass_chunks.append(child)
			print("Found grass chunk: ", child.name)
	
	# Find player node
	player_node = get_tree().get_first_node_in_group("player")
	if not player_node:
		# Try to find player in parent
		player_node = get_parent().get_node_or_null("Player")
	
	if not player_node:
		print("WARNING: No player node found for distance culling")
		return
	
	# Create update timer
	update_timer = Timer.new()
	update_timer.wait_time = update_interval
	update_timer.timeout.connect(_on_update_timer_timeout)
	update_timer.autostart = true
	add_child(update_timer)
	
	print("Grass distance culling initialized")
	print("  - Chunks: ", grass_chunks.size())
	print("  - Cull distance: ", grass_cull_distance)
	print("  - Update interval: ", update_interval)

func _on_update_timer_timeout():
	if not player_node or not is_instance_valid(player_node):
		return
	
	var player_pos = player_node.global_transform.origin
	
	for grass_chunk in grass_chunks:
		if not is_instance_valid(grass_chunk):
			continue
		
		var distance_to_grass = player_pos.distance_to(grass_chunk.global_transform.origin)
		
		if distance_to_grass > grass_cull_distance:
			grass_chunk.visible = false
		else:
			grass_chunk.visible = true

func add_grass_chunk(chunk: Node):
	"""Add a grass chunk to be managed by distance culling"""
	if chunk not in grass_chunks:
		grass_chunks.append(chunk)
		print("Added grass chunk: ", chunk.name)

func remove_grass_chunk(chunk: Node):
	"""Remove a grass chunk from distance culling"""
	var index = grass_chunks.find(chunk)
	if index >= 0:
		grass_chunks.remove_at(index)
		print("Removed grass chunk: ", chunk.name)

