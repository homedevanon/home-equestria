extends RefCounted
## The same upper-lip/claw attachment as pony_snack, for an object with
## its own physical owner. Keep the original node, materials and ID.
var body:WeakRef
var head:WeakRef
var lip:=-1
var claw:=false


func attach(actor:Node3D)->bool:
	if not is_instance_valid(actor) or not actor.is_inside_tree():return false
	body=weakref(actor)
	claw=actor.has_method("claw_frame")
	if claw:return true
	var boop:Node=actor.get("boop_node")
	if not is_instance_valid(boop):return false
	var rig:Skeleton3D=boop.get("head_skeleton")
	if not is_instance_valid(rig):return false
	head=weakref(rig)
	lip=rig.find_bone("mFaceLipUpperCenter")
	if lip<0:lip=rig.find_bone("mFaceNoseBase")
	return lip>=0


func anchor()->Vector3:
	var actor:Node3D=body.get_ref() if body!=null else null
	if not is_instance_valid(actor) or not actor.is_inside_tree():return Vector3.INF
	if claw:return actor.claw_frame().origin
	var rig:Skeleton3D=head.get_ref() if head!=null else null
	if lip<0 or not is_instance_valid(rig) or not rig.is_inside_tree() or lip>=rig.get_bone_count():return Vector3.INF
	var world:Transform3D=rig.global_transform*rig.get_bone_global_pose(lip)
	if not world.origin.is_finite() or actor.global_position.distance_squared_to(world.origin)>6.25:return Vector3.INF
	return world.origin


func frame(grip:Vector3,basis:Basis)->Transform3D:
	var pos:=anchor()
	if not pos.is_finite():return Transform3D(Basis.IDENTITY,Vector3.INF)
	var actor:Node3D=body.get_ref()
	var orientation:Basis=actor.global_basis.orthonormalized()*basis
	return Transform3D(orientation,pos-orientation*grip)
