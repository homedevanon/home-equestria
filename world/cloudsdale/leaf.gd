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

## The doors up here open into small rooms. Whoever opens one from the inside steps back from the leaf,
## as one does, instead of stopping it half way: straight back from the doorway, so that the way out
## lies in front of him, and along with the leaf only where something stands behind him. On his feet
## only, never into a wall or off a step. In VR nobody moves the player: there the leaf stops at him.
const BACK:=.045
func _makes_room(other:Node)->bool:
	var who:=other as DesktopPlayerNative
	if who==null or who.headset_view or is_instance_valid(who.seat) or who.get("lying")==true or not who.is_on_floor():return false
	var shut:Transform3D=(get_parent() as Node3D).global_transform*Transform3D(Basis().scaled(scale),position)
	var leaf_:=(shut.basis*(get_node("LeafCollision") as Node3D).position).slide(Vector3.UP)
	return _step(who,Vector3.UP.cross(leaf_)) or _step(who,Vector3.UP.cross((who.global_position-global_position).slide(Vector3.UP)))

func _step(who:CharacterBody3D,way:Vector3)->bool:
	if way.length()<.05:return false
	var step:=way.normalized()*swing_direction*BACK
	var under:=who.global_position+step.normalized()*.3+Vector3.UP*.3
	var floor_:=PhysicsRayQueryParameters3D.create(under,under+Vector3.DOWN*.75,1|1<<18,[who.get_rid(),get_rid()])
	if get_world_3d().direct_space_state.intersect_ray(floor_).is_empty():return false
	var from:=who.global_position
	who.move_and_collide(step)
	return who.global_position.distance_to(from)>BACK*.3

func toggle_door()->void:
	super()
	if is_instance_valid(partner) and not is_instance_valid(partner.holder):partner.target=partner.open_limit() if target>.1 else 0.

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
