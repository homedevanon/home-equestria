extends Node3D
## A figment as a thing in the world: the drawing in blocks, and the other one for when it goes off.
## briefcase_drops.gd _make_item puts it in a body like any other item.
const SHELF:=preload("res://world/figments/shelf.gd")
var figment:=""
var bounds:=AABB(Vector3.ONE*-.05,Vector3.ONE*.1)
var gone_off:=false
var _body:RigidBody3D
var _shape:CollisionShape3D
var _still:=MeshInstance3D.new()
var _off:=MeshInstance3D.new()
var _live:Node

func configure_body(item:RigidBody3D,shape:CollisionShape3D)->void:
	_body=item
	_shape=shape
	figment=str(item.get_meta("item_id",""))
	add_child(_still)
	add_child(_off)
	refresh()

## Built anew after a touch-up. Whoever holds it keeps holding it.
func refresh()->void:
	disable_effects()
	var row:=SHELF.row(figment)
	if row.still.is_empty():return
	_still.mesh=row.still.mesh
	_off.mesh=row.off.mesh
	bounds=row.still.bounds
	var box:=BoxShape3D.new()
	box.size=bounds.size.max(Vector3.ONE*.02)
	_shape.shape=box
	_shape.position=bounds.get_center()
	set_meta("ai_id",figment)
	set_meta("ai_label","%s, a thing the player drew"%SHELF.name_of(figment))
	show_off(false)
	enable_effects()

func _ready()->void:
	add_to_group("ai_observable")
	add_to_group("figment_items")
	enable_effects()

func enable_effects()->void:
	if SHELF.behaviour==null or is_instance_valid(_live) or not is_instance_valid(_body):return
	var about:=SHELF.about(figment)
	if about.get("does",{}).is_empty():return
	_live=SHELF.behaviour.new()
	_live.setup(_body,self,about)
	add_child(_live)

func disable_effects()->void:
	if not is_instance_valid(_live):return
	_live.deactivate()
	_live.queue_free()
	_live=null
	show_off(false)

func show_off(yes:bool)->void:
	gone_off=yes
	_still.visible=not yes
	_off.visible=yes
