extends InteriorRangeNative
## interior range extracted from house_interior.gd.
## State and callback dispatch stay on the owning instance; authored transforms and order are unchanged.

## Keep the half-second checks while any watched hinge moves. A sleeping
## hinge already signals every wake (hand, visitor, passage request, target).
## Each timer runs once before it can sleep, including on an open-door load.
## Unknown doors keep polling, as do fixtures with no leaves.
class DoorTimer extends Timer:
	func _ready() -> void:
		var quality := get_node_or_null("/root/Quality")
		if quality != null and quality.has_signal(&"preset_changed"):
			quality.connect(&"preset_changed", wake)

	func wake(_event: Variant = null) -> void:
		# Never postpone a pending sample when a leaf starts and stops quickly.
		if is_inside_tree() and is_stopped(): start()

	func rest_if_settled(leaves: Array) -> void:
		if leaves.is_empty(): return
		for item: Variant in leaves:
			if not is_instance_valid(item): return
			var leaf: Node = item
			var hinge := leaf.get_script() as Script
			if hinge == null or hinge.resource_path != "res://world/buildings/hinged_door.gd": return
			if not leaf.has_signal(&"motion_changed"): return
			if not leaf.is_connected(&"motion_changed", wake):
				leaf.connect(&"motion_changed", wake)
				# PullHandles can be rebuilt even on a stationary door.
				leaf.child_entered_tree.connect(wake)
				leaf.tree_exiting.connect(wake)
			if leaf.is_physics_processing(): return
		stop()


static func limit_range(root:Node,end:float,fade:bool) -> void:
	var nodes:Array[Node]=[root]
	nodes.append_array(root.find_children("*","GeometryInstance3D",true,false))
	for node in nodes:
		var gi:=node as GeometryInstance3D
		# Keep anything that already stops sooner (furniture 40 m, shelf books 30 m).
		if gi==null or (gi.visibility_range_end>0.0 and gi.visibility_range_end<=end):continue
		gi.visibility_range_end=end
		gi.visibility_range_end_margin=4.0 if fade else 6.0
		gi.visibility_range_fade_mode=GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF if fade else GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED

## With a cap shorter than this (Very Low) the curtains go with the rest of the room.
const DETAIL_RANGES := preload("res://world/performance/scenery_ranges.gd")
const CURTAIN_CAP := 40.0

static func _apply_interior_range(context: Node3D) -> void:
	# Looked up, not named: SceneTree fixtures load this script before autoload globals exist.
	var quality:Node=context.get_node_or_null("/root/Quality")
	context._range_cap=float(quality.get_value("interior_range",0.0)) if quality!=null else 0.0
	if (context._range_cap as float)<=0.0:return
	var previous: Dictionary = context._range_originals
	context._range_originals = {}
	for node in context.find_children("*","GeometryInstance3D",true,false):
		var gi:=node as GeometryInstance3D
		if gi==null:continue
		# Approved room architecture stays to 60 m, overlapping the 46–50 m
		# window glow. The door's shorter cap applies to ordinary room contents.
		if gi.find_parent("AuthoredLining")!=null:continue
		# The roof socket is parented here for placement only. Keep the
		# exterior stack at its authored range in either door state.
		if DETAIL_RANGES.detail_ranges and gi.name==&"FlashingAndPots" and gi.get_parent().name==&"Chimney":continue
		# Curtains are seen from the street: they stay until the card covers the glass.
		if (context._range_cap as float)>=CURTAIN_CAP and gi.has_meta(&"window_dressing"):continue
		(context._range_originals as Dictionary)[gi]=previous.get(gi,gi.visibility_range_end) if DETAIL_RANGES.detail_ranges else gi.visibility_range_end
	var timer:=context.get_node_or_null("InteriorRangeTimer") as Timer
	if timer==null:
		timer=DoorTimer.new();timer.name="InteriorRangeTimer";timer.wait_time=0.5;timer.autostart=true;context.add_child(timer)
		timer.timeout.connect(context._tend_interior_range)
	elif timer is DoorTimer:
		# Re-furnishing starts the room at its closed cap again.
		timer.wake()
	context._set_interior_range(false)

static func _tend_interior_range(context: Node3D) -> void:
	var leaf:=(context.door() as Node)
	var open:bool=leaf!=null and leaf.has_method("opening_angle") and absf(float(leaf.opening_angle()))>0.3
	if open!=(context._range_door_open as bool):context._set_interior_range(open)
	var timer := context.get_node_or_null("InteriorRangeTimer") as DoorTimer
	if timer != null: timer.rest_if_settled([leaf])

static func _set_interior_range(context: Node3D, open:bool) -> void:
	context._range_door_open=open
	var furniture := DETAIL_RANGES.detail_ranges and context.get_node_or_null("InteriorRangeTimer") is DoorTimer
	for gi:GeometryInstance3D in (context._range_originals as Dictionary):
		if not is_instance_valid(gi):continue
		var own:float=float((context._range_originals as Dictionary)[gi])
		if furniture:
			# Curtains and the lining retain their own handover to the window
			# cards. Furniture keeps extra reach for each merged room.
			var cap := 64. if open else minf(24., float(context._range_cap))
			var limit := cap + float(gi.get_meta(&"range_reach", 0.))
			gi.visibility_range_end = minf(own, limit) if own > 0. else limit
			gi.visibility_range_end_margin = 2.
			gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
			if gi.has_meta(&"far_cap_own_end"): gi.set_meta(&"far_cap_own_end", gi.visibility_range_end)
			continue
		if open:
			gi.visibility_range_end=own
		else:
			# A merged room mesh (static_mesh_merge.gd) measures from its own origin: its pieces keep
			# their reach on top of the cap, so none stops sooner than it did unmerged.
			var reach:float=float(gi.get_meta(&"range_reach")) if gi.has_meta(&"range_reach") else 0.0
			gi.visibility_range_end=((context._range_cap as float)+reach) if own<=0.0 or own>(context._range_cap as float)+reach else own
			gi.visibility_range_end_margin=2.0
			gi.visibility_range_fade_mode=GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED

## Far door detail (perf push 2026-10-14). Every house door drew its pulls, leaf board and inside
## artwork at any distance (about 2-3 draws per house in every town view).
## - The pulls are a 4 cm bar, about a pixel wide past 30 m: they fade out over the 8 m up to PULL_RANGE.
## - While a door is shut, the back of its leaf (the leaf board and the inside artwork) can only be
##   seen from the room or through a window, and the room's lining stops at LINING_RANGE
##   (mare_home_lining.gd; the far-window glow covers the panes from 46-50 m). Shut, they stop at
##   that range too; open, they get their own ranges back.
## Read from the house side every half second while moving: a door opened far
## away shows its back within half a second, while the leaf is still nearly closed.
const PULL_RANGE := 40.0
const PULL_FADE := 8.0
const SHUT_BACK_RANGE := 60.0
const SHUT_BACK_MARGIN := 6.0
const DOOR_SHUT := 0.02   # radians, hinged_door.gd SHUT
const BACK_PARTS := ["LeafThickness", "InsideArtwork"]

static func start_door_detail(context: Node3D) -> void:
	if context.get_node_or_null("DoorDetailTimer") != null: return
	var timer := DoorTimer.new(); timer.name = "DoorDetailTimer"; timer.wait_time = 0.5; timer.autostart = true
	context.add_child(timer)
	timer.timeout.connect(Callable(context, "_tend_door_detail"))

## CPU port 2026-12-07 (unit world_misc): tend_door_detail runs in C++
## (native/pony_solver/src/world_misc_native.cpp InteriorRangeNative), the same steps on the same
## `doors` Dictionary. The constants above are repeated there: change both. Rollback:
## NATIVE_DOOR_DETAIL = false runs _script_tend_door_detail.
const NATIVE_DOOR_DETAIL := true

## `doors`: per door, its last open state and its parts' own ranges (kept between calls).
static func tend_door_detail(context: Node3D, doors: Dictionary) -> void:
	if NATIVE_DOOR_DETAIL:
		InteriorRangeNative.native_tend_door_detail(context, doors)
	else:
		_script_tend_door_detail(context, doors)
	var timer := context.get_node_or_null("DoorDetailTimer") as DoorTimer
	if timer != null: timer.rest_if_settled(doors.keys())

static func _script_tend_door_detail(context: Node3D, doors: Dictionary) -> void:
	var house: Node = context.get_parent()
	if house == null: return
	if doors.is_empty():
		for child: Node in house.get_children():
			if child.is_in_group("house_doors") and child.has_method("opening_angle"): doors[child] = {"open": -1, "parts": {}}
		if doors.is_empty(): return
	for door: Variant in doors:
		if not is_instance_valid(door): continue
		var leaf: Node3D = door
		var entry: Dictionary = doors[door]
		# The door builds its pulls deferred (and can rebuild them): set the range when they appear.
		var pulls: GeometryInstance3D = leaf.get_node_or_null("PullHandles") as GeometryInstance3D
		if pulls != null and pulls.visibility_range_end != PULL_RANGE:
			pulls.visibility_range_end = PULL_RANGE
			pulls.visibility_range_end_margin = PULL_FADE
			pulls.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		var parts: Dictionary = entry.parts
		if parts.is_empty():
			for part_name: String in BACK_PARTS:
				var part: GeometryInstance3D = leaf.get_node_or_null(part_name) as GeometryInstance3D
				if part != null: parts[part] = [part.visibility_range_end, part.visibility_range_end_margin, part.visibility_range_fade_mode]
		var open: int = 1 if absf(float(leaf.call("opening_angle"))) >= DOOR_SHUT else 0
		if open == int(entry.open): continue
		entry.open = open
		for key: Variant in parts:
			if not is_instance_valid(key): continue
			var gi: GeometryInstance3D = key
			var own: Array = parts[key]
			var end: float = own[0]
			if open == 0 and (end <= 0.0 or end > SHUT_BACK_RANGE):
				gi.visibility_range_end = SHUT_BACK_RANGE
				gi.visibility_range_end_margin = SHUT_BACK_MARGIN
				gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
			else:
				gi.visibility_range_end = end
				gi.visibility_range_end_margin = own[1]
				gi.visibility_range_fade_mode = own[2]
