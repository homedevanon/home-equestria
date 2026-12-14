extends "res://mods/idle_life/main.gd"
## devanon patch 1.0.4 for Idle Life 1.5.1 (modChad; 1.0.0 to 1.0.3 were for 1.0.0 to 1.5.0, same fixes). The author's pack is unchanged: this extends
## its main.gd (mod.json "patches" and "extends", world/modding/mod_loader.gd) and loads only with
## exactly 1.5.1.
## A princess' pose reader (pose_reader.gd: every bone's drawn pose copied on every frame) is kept
## only while it is needed: while her fringe is being found, and while she brushes it. 1.0.0 added
## it the first time Celestia or Luna was considered for the magic brush and kept it for as long as
## she was loaded, idle or not. Her fringe, once found, is kept as before; a brush idle adds the
## reader again for its own length.

## A reader whose fringe search is this far from its next try (ms) is let go until then.
const PATCH_READER_IDLE_MS := 1000


func _pick(step: float) -> void:
	super(step)
	_patch_drop_readers()


func play(pony: Node3D, idle: String, side := 0.0, forced := false) -> bool:
	var started: bool = super(pony, idle, side, forced)
	if started and idle in IDLES.HORNED and _princess(pony) and _reader(pony) == null:
		var sk: Variant = pony.get("skeleton")
		if sk is Skeleton3D:
			var reader: Node = POSE_READER.new()
			reader.name = FRINGE.READER
			(sk as Skeleton3D).add_child(reader)
	return started


## Readers on princesses who are not brushing and whose fringe is found (or not due a new look).
func _patch_drop_readers() -> void:
	var now := Time.get_ticks_msec()
	for pony: Variant in _fringes.keys():
		if not is_instance_valid(pony) or _rows.has(pony) or not _princess(pony): continue
		var known: Variant = _fringes[pony]
		if not known is Dictionary: continue
		# 1.0.2: a reader made for her first fringe search has had its frame once the 200 ms retry is
		# up; the search runs here instead of at her next idle pick (18 to 45 s later), so the reader
		# does not copy her pose on every skeleton update all that time.
		if not (known as Dictionary).has("strokes") and int((known as Dictionary).get("retry", 0)) <= now and _reader(pony) != null:
			_fringe(pony)
			known = _fringes.get(pony)
			if not known is Dictionary: continue
		if not (known as Dictionary).has("strokes") and int((known as Dictionary).get("retry", 0)) - now < PATCH_READER_IDLE_MS: continue
		var sk: Variant = (pony as Node).get("skeleton")
		var reader: Node = (sk as Node).get_node_or_null(FRINGE.READER) if sk is Node else null
		if reader != null and not reader.is_queued_for_deletion(): reader.queue_free()
