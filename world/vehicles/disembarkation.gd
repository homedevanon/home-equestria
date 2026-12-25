extends RefCounted
## A passenger and pilot should have a moment to speak on the ground.
## Defer only ordinary background starts. Never restore an invitation,
## navigator claim, object handle or saved script from this flag.
const PAUSE:=&"recent_dropoff"
const SECONDS:=8.


static func begin(actor:Node3D)->void:
	if is_instance_valid(actor):actor.set_meta(PAUSE,Engine.get_physics_frames()+int(SECONDS*Engine.physics_ticks_per_second))


static func waiting(host:Node,actor:Node3D,step:Dictionary)->bool:
	if not is_instance_valid(actor) or not actor.has_meta(PAUSE):return false
	if not is_instance_valid(host) or step.get("ai",false) or step.get("fixed",false):
		actor.remove_meta(PAUSE)
		return false
	var saves:Node=host.get("saves")
	# A long load must not spend the whole interval behind the cover.
	if is_instance_valid(saves) and (not saves.ready_to_save or saves.restoring or host.has_node("LoadingCover")):
		begin(actor)
		return true
	var head:Node3D=host.get("player_camera")
	if not is_instance_valid(head) and host.has_method("_find_camera"):head=host._find_camera(host.get("player"))
	if not is_instance_valid(head):head=host.get("player")
	if Engine.get_physics_frames()>=int(actor.get_meta(PAUSE)) or not is_instance_valid(head) or head.global_position.distance_squared_to(actor.global_position)>100.:
		actor.remove_meta(PAUSE)
		return false
	return true
