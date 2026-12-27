extends "res://world/buildings/hinged_door.gd"
## A front door or a factory gate of Cloudsdale. Everything a door does is the game's own
## (hinged_door.gd): the grip, the push, the knock, the latch, the ponies' turns at it. Only two
## things differ. The art already modelled the handle, so no second one is built on. And a gate has
## two leaves: a pony waits for both, a hand in VR moves the one it holds.
const GLOW:=preload("res://world/cloudsdale/glow.gd")
var art:MeshInstance3D
## The handle alone, cut out of the art. It is what lights up.
var pull:Mesh
var partner:Node3D

func _build_pulls()->void:
	var holder_:=get_node_or_null("LeafCollision") as CollisionShape3D
	var middle:=holder_.position.z if holder_!=null else .0
	# The same handle seen from the other side of the leaf. The first of the two is the outer one.
	var other:=Vector3(handle.x,handle.y,2.*middle-handle.z)
	_pull_collisions.clear()
	_pull_centers.clear()
	_pull_centers.append(handle if handle.z>=other.z else other)
	_pull_centers.append(other if handle.z>=other.z else handle)
	# The names under which the prompt and the outline look for a handle (world/ui/interaction_hints.gd _door_hint).
	for i:int in 2:
		var spot:=Node3D.new()
		spot.name=["OutsidePullCollision","InsidePullCollision"][i]
		spot.position=_pull_centers[i]
		add_child(spot)
	if pull==null or not is_instance_valid(art):return
	var drawn:=GLOW.twin(pull,art.transform)
	drawn.name="PullHandles"
	add_child(drawn)

## Each gate leaf clears the same desktop opener at its own point of
## contact. Both leaves retain their authored hinge, even in small rooms.
func toggle_door()->void:
	if is_instance_valid(holder):return
	super()
	if is_instance_valid(partner) and not is_instance_valid(partner.holder):
		partner.target=partner.open_limit() if target>.1 else 0.
		partner.follow_desktop_opening(self)

func request_passage(pony:Node3D)->bool:
	var free:=super(pony)
	if not is_instance_valid(partner):return free
	if not is_instance_valid(pony) or _passage_owner!=pony.get_instance_id():return false
	return partner.open_for(pony) and free

func release_passage(pony:Node)->void:
	super(pony)
	if is_instance_valid(partner):partner.let_go(pony)

## The second leaf is asked by the first one only.
func open_for(pony:Node3D)->bool:
	return super.request_passage(pony)

func let_go(pony:Node)->void:
	super.release_passage(pony)
