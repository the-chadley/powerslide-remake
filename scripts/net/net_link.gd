class_name NetLink
extends RefCounted
## The way in to the Net autoload (scripts/net/net.gd) from other scripts.
## Scripts reach it through NetLink.n() rather than the autoload's name, so
## they still compile where autoloads aren't registered (the headless
## tests run with --script), and there it's created on first use.

const PORT := 27410
const DISCOVERY_PORT := 27411
const MAX_PLAYERS := 12
const MAX_CARS := 12


## The remake's version (project.godot application/config/version): only
## the same build can play together.
static func version() -> String:
	return String(ProjectSettings.get_setting("application/config/version", "dev"))


static func n() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	var node := tree.root.get_node_or_null("Net")
	if node == null:
		node = load("res://scripts/net/net.gd").new()
		node.name = "Net"
		tree.root.add_child(node)
	return node
