extends Node

# Global autoload script for shared references
# Compatible with Scatter addon and grass system

var player: Node3D = null
var camera: Camera3D = null
var is_paused: bool = false

func _ready():
	print("Globals autoload initialized")

