extends SceneTree
## Compiles one script so Godot reports its errors (the shadowing rules are errors in project.godot).
## Used by tools/lint.sh:  godot --headless --path . --script res://tools/lint_one.gd -- res://scripts/x.gd

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		ResourceLoader.load(args[0], "", ResourceLoader.CACHE_MODE_IGNORE)
	quit()
