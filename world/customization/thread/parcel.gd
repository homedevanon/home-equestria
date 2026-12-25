extends Node3D
## One folded piece follows the ordinary held, dropped, gift and icon paths.
const CLOTH:=preload("res://world/customization/thread/weave.gd")


func configure_body(body:RigidBody3D,shape:CollisionShape3D)->void:
	var id:=str(body.get_meta("item_id",""))
	if not CLOTH.PIECE.valid(id):return
	var visual:=fit(id)
	var box:=BoxShape3D.new()
	var bounds:=visual.transform*visual.mesh.get_aabb()
	box.size=bounds.size
	shape.shape=box
	shape.position=bounds.get_center()
	body.mass=.21 if CLOTH.PIECE.cut(id)=="cap" else .36


func fit(id:String)->MeshInstance3D:
	var visual:MeshInstance3D=get_node("Folded")
	if CLOTH.PIECE.cut(id)=="cap":
		visual.mesh=load(CLOTH.DIR+"Propeller.res")
		visual.position=Vector3(.003,-1.849,-.093)
	visual.set_surface_override_material(0,CLOTH.folded(id))
	return visual
