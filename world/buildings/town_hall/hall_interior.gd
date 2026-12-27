extends "res://world/buildings/authored_home.gd"
## Public ground-floor hall. Reuses authored entry travel without residential work.
func _ready() -> void:
	super._ready()
	# Keep both floor spans available beneath the tall public shell.
	preload("res://world/buildings/house_nav_ceiling.gd").after_mount(self)
	add_to_group("town_hall_rooms")
	set_process(false); set_physics_process(false)
	_dress()

const ART := preload("res://world/buildings/show_rooms/room_art.gd")
## Middle of the round room in metres, and the floor a pony stands on.
const AXIS := Vector3(.013, .8, -.74)

## The round room of the show: walls, floor, gallery, curtains, banners, stage and benches (show_rooms/hall.res).
## This home is scaled by 26; the room hangs in a frame of plain metres.
func _dress() -> void:
	var room := Node3D.new(); room.name = "ShowRoom"; room.scale = Vector3.ONE / 26.
	add_child(room)
	ART.piece(room, "hall", Vector3.ZERO, 0., 60., "HallRoom")
	# Stage step, lectern, cabinet and benches: angle from the front door, distance, middle height, size.
	for solid: Array in [
			[-98., 4.42, .1, Vector3(2.9, .2, 1.1)], [-98., 3.75, .1, Vector3(1.9, .2, .5)], [-98., 3.92, .8, Vector3(.6, 1.2, .34)],
			[-72.3, 4.7, .98, Vector3(.96, 1.96, .42)], [117., 4.62, .3, Vector3(1.35, .6, .5)], [132., 4.62, .3, Vector3(1.35, .6, .5)],
			[-132.7, 4.62, .3, Vector3(1.2, .6, .5)], [28.2, 4.62, .3, Vector3(1.8, .6, .5)], [-28.2, 4.62, .3, Vector3(1.8, .6, .5)],
			[163.5, 4.62, .3, Vector3(.5, .6, .5)], [-163.5, 4.62, .3, Vector3(.5, .6, .5)]]:
		var turn := deg_to_rad(solid[0] as float)
		var out := Vector3(sin(turn), 0., cos(turn)) * (solid[1] as float)
		ART.block(room, AXIS + out + Vector3.UP * (solid[2] as float), solid[3], turn, "HallSolid")
	_hide_old_shell(20)
	child_entered_tree.connect(_later_piece)

## The register's desk and carpet come later (marriage_register.gd): they stand on the new boards, and what is dark
## on them gets the room's clear colours.
func _later_piece(piece: Node) -> void:
	if piece.has_method("register_words"): _set_down.call_deferred(piece)

func _set_down(piece: Node3D) -> void:
	if not is_instance_valid(piece) or not piece.is_inside_tree(): return
	piece.global_position.y += .028
	ART.grade(piece, {"*": {"soft": 1.0}})

## Once the new outside stands, nothing of the older shell needs to be drawn; its floor and walls stay solid.
func _hide_old_shell(looks: int) -> void:
	var hall := get_parent()
	if hall == null: return
	var shell := hall.get_node_or_null("Shell") as MeshInstance3D
	if shell != null and hall.has_node("Exterior"):
		if shell.layers == 0: return
		# Forward+ must unpair local lights under the original layer mask.
		# Only detach the draw instance, leaving the hall and its children in place.
		var rid := shell.get_instance()
		var paired := rid.is_valid() and shell.is_visible_in_tree()
		if paired: RenderingServer.instance_set_visible(rid, false)
		shell.layers = 0
		if paired: RenderingServer.instance_set_visible(rid, true)
	elif looks > 0 and is_inside_tree():
		get_tree().create_timer(1.).timeout.connect(_hide_old_shell.bind(looks - 1))

func inside() -> Vector3: return center()

func contains(at: Vector3, lighting: bool = false) -> bool:
	if super.contains(at, lighting): return true
	# The original navigation rectangle excludes both wings of the
	# ground floor. Treat the uninterrupted boards between the two
	# pairs of pillars as indoors too. Keep the front steps separate.
	var point := to_local(at) * 26.
	if absf(point.x) <= 5.35 and absf(point.z) <= 2.52 and point.y >= .736 and point.y <= 4.0: return true
	if not lighting: return false
	# Placement recovery asks about supported surfaces with lighting=true. The
	# open entrance's two authored ramps are walkable, not an accidental rooftop.
	# Keep ordinary indoor membership limited to the room above.
	var p := to_local(at) * 26.0
	if absf(p.x) > 1.775 or p.z < 6.8 or p.z > 12.35: return false
	var surface := 0.805
	if p.z > 9.56: surface = lerpf(0.0, -1.03, (p.z - 9.56) / (12.35 - 9.56))
	elif p.z > 7.12: surface = lerpf(0.805, 0.0, (p.z - 7.12) / (9.56 - 7.12))
	return absf(p.y - surface) < 0.03

func _init() -> void:
	home_kind = "town_hall"
