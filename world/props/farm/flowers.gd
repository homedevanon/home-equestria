extends Node3D
## Picked stems use the same blooms as the garden, gathered to hand size.
const KIT := preload("res://world/props/farm/farm_kit.scn")
@export var part := "Daisy"


func _notification(what: int) -> void:
	if what != NOTIFICATION_SCENE_INSTANTIATED: return
	var kit := KIT.instantiate()
	var plant := kit.find_child(part,true,false) as MeshInstance3D
	if plant != null:
		plant.owner = null
		plant.get_parent().remove_child(plant)
		plant.scale = Vector3.ONE * .63
		plant.position = Vector3(0,-.085,-.022)
		add_child(plant)
	kit.free()
