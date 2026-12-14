extends Node3D
const SHELL := preload("res://world/buildings/boutique/shell.gd")
const INTERIOR := preload("res://world/buildings/boutique/interior.gd")
const HOME := preload("res://world/buildings/boutique/home.gd")
const STATIC_MERGE := preload("res://world/buildings/static_mesh_merge.gd")
const INNER_PANEL := preload("res://world/buildings/boutique/atelier/lacquer.res")
const MERGE_STATIC := true
const RANGE_KIT_PIECES := true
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
			if visual.visibility_range_end <= 0.0: visual.visibility_range_end = KIT_RANGE
	# Combine stationary pieces. Bed metadata and the moving leaf keep their own frames.

	if MERGE_STATIC:
		STATIC_MERGE.merge(runtime.interior, ["house_furniture"], [], "MergedDecoration", STATIC_MERGE.town_shadow_floor(existing))
	runtime.home=HOME.new();runtime.home.name="HouseInterior";runtime.add_child(runtime.home)
	runtime.home.configure(prepared.layout,runtime.interior,prepared.door)
	existing.set_meta("boutique_interior",true)
	return runtime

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
