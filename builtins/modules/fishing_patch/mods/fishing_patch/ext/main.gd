extends "res://mods/fishing/main.gd"
## devanon patch 1.0.0 for Fishing 0.7.1 (modChad). The author's pack is unchanged: this extends its
## main.gd (mod.json "patches" and "extends", world/modding/mod_loader.gd) and loads only with
## exactly 0.7.1.
## Player report (2026-11-22): ponies narrated their catches across the whole town, and their
## catches filled the live-well bucket until the overflow spilled loose fish onto the pier as the
## player's items. Now a pony's catch is counted (the dock's "caught" fact and, when Anon fishes with
## her, the shared activity) but no fish goes into the bucket and nothing is spawned; the bucket is
## for Anon's own fish. Her call-out and her catch memory need Anon within earshot (ext/reactions.gd).

const PATCH_REACTIONS := preload("res://mods/fishing_patch/ext/reactions.gd")


func _ready() -> void:
	super()
	reactions = PATCH_REACTIONS.new()
	reactions.host = self


func _caught(at: Vector3, rod: Node) -> void:
	if not is_instance_valid(rod) or str(rod.holder) == "player":
		super(at, rod)
		return
	var line: RefCounted = rod.line
	# The game's own landing would spawn a fish item beside the basket for a pony fishing with Anon.
	if line.fish.is_empty(): return
	var theirs: Dictionary = line.fish.duplicate()
	reactions.pony_caught(rod, theirs)
	if theirs.get("junk", false): return
	_bookkeeping(rod, theirs)
