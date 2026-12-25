extends RefCounted
## Process-wide scheduling options. No actor, navigator or mod loader is needed to read them.
static var enabled := "--sim-core=off" not in OS.get_cmdline_user_args()

static func tick_skip_requested() -> bool:
	var args := preload("res://world/dev_tools.gd").user_args()
	var at := args.find("--tick-skip")
	return at < 0 or at + 1 >= args.size() or args[at + 1] != "off"
