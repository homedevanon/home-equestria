extends Node3D
const SHELL := preload("res://world/buildings/boutique/shell.gd")
const INTERIOR := preload("res://world/buildings/boutique/interior.gd")
const HOME := preload("res://world/buildings/boutique/home.gd")
const STATIC_MERGE := preload("res://world/buildings/static_mesh_merge.gd")
const INNER_PANEL := preload("res://world/buildings/boutique/atelier/lacquer.res")
const MERGE_STATIC := true
const RANGE_KIT_PIECES := true
const ART := preload("res://world/buildings/show_rooms/room_art.gd")
const KIT_RANGE := 45.0
var home: Node3D
var interior: Node3D
static func attach(existing: Node3D) -> Node3D:
	var installed:=existing.get_node_or_null("BoutiqueRoomFrame/UsableBoutique") as Node3D
	if installed!=null:return installed
	var prepared:=SHELL.prepare(existing)
	var runtime:=load("res://world/buildings/boutique/boutique.gd").new() as Node3D
	runtime.name="UsableBoutique";prepared.frame.add_child(runtime)
	runtime.interior=INTERIOR.new();runtime.interior.name="BoutiqueInterior";runtime.add_child(runtime.interior)
	runtime.interior.build(prepared.layout)
	_fit_veneer(prepared.door)
	# Shelves, stair, walls and the fitted decoration all disappear together.

	if RANGE_KIT_PIECES:
		for node: Node in runtime.interior.find_children("*", "GeometryInstance3D", true, false):
			var visual := node as GeometryInstance3D
			if visual.name == &"StoneRamp": continue   # the doorstep is seen from the street
			if visual.visibility_range_end <= 0.0: visual.visibility_range_end = KIT_RANGE
	# Combine stationary pieces. Bed metadata and the moving leaf keep their own frames.

	if MERGE_STATIC:
		STATIC_MERGE.merge(runtime.interior, ["house_furniture"], [], "MergedDecoration", STATIC_MERGE.town_shadow_floor(existing))
	runtime.home=HOME.new();runtime.home.name="HouseInterior";runtime.add_child(runtime.home)
	runtime.home.configure(prepared.layout,runtime.interior,prepared.door)
	_show_shop(runtime)
	existing.set_meta("boutique_interior",true)
	return runtime

## Cloth ceiling, lattice, columns, door curtains, the small stage and the dress stands of the show's shop floor.
static func _show_shop(room: Node3D) -> void:
	ART.piece(room, "boutique", Vector3.ZERO, 0., KIT_RANGE, "ShowShop")
	for solid: Array in [
			[Vector3(-1.12, .09, -2.32), Vector3(1.24, .18, 1.24), 0.], [Vector3(-1.12, .8, -2.32), Vector3(.5, 1.3, .95), 25.],
			[Vector3(2.72, .7, -.99), Vector3(.9, 1.4, .5), 0.], [Vector3(3.72, .75, 1.77), Vector3(1.0, 1.5, .42), 64.5],
			[Vector3(-3.83, .3, 1.98), Vector3(.4, .6, .4), 0.], [Vector3(-.28, .3, -2.8), Vector3(.4, .6, .4), 0.]]:
		ART.block(room, solid[0], solid[1], deg_to_rad(solid[2]), "ShowShopSolid")

static func _fit_veneer(door: AnimatableBody3D) -> void:
	# The hinge reads InsideArtwork when placing its physical inner pull.
	var leaf := door.get_node("OriginalDoorArtwork") as MeshInstance3D
	var bounds := leaf.transform * leaf.mesh.get_aabb()
	var veneer := MeshInstance3D.new()
	veneer.name = "InsideArtwork"
	veneer.mesh = INNER_PANEL
	veneer.rotation.y = PI
	veneer.position = Vector3(bounds.get_center().x,0,bounds.position.z-.008)
	veneer.visibility_range_end = KIT_RANGE
	veneer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	door.add_child(veneer)
