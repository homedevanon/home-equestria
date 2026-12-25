extends RefCounted
## Notice present headroom. A low object is evidence of a risk, never
## evidence that the player stooped, hit something or was hurt.
const TRAVEL:=preload("res://world/characters/navigation/house_travel.gd")
const CROWN_ABOVE_EYES:=.12
const CLEARANCE:=.10
const LOOK_AHEAD:=.85
const COOLDOWN_S:=45.
const RANGE_M:=6.
const DOOR_M:=1.45
const WORLD_LAYER:=1
const TEXTS:={
	"doorway":"There is little room for the player's head under the low doorway.",
	"ceiling":"The ceiling is close to the player's head.",
	"branch":"A low branch is close to the player's head.",
	"overhead":"Something solid is close to the player's head.",
}
const LINES:={
	"doorway":"Mind your head on the doorframe!",
	"ceiling":"Watch your head under there!",
	"branch":"Careful, low branch! Mind your head.",
	"overhead":"Watch your head!",
}
# For callers using the original standalone sample API.
# Only the observer cooldown is retained. Never reuse a hit from another sample.
static var _told:Dictionary={}

static func reset()->void:_told.clear()

static func event_for(id:String,observer:Node3D,player:Node3D,now:float,player_visible:bool)->Dictionary:
	if not player_visible or not is_instance_valid(observer) or not observer.is_inside_tree():return {}
	if not is_instance_valid(player) or not player.is_inside_tree() or observer.get_world_3d()!=player.get_world_3d():return {}
	if observer.get("sleeping")==true or observer.global_position.distance_squared_to(player.global_position)>RANGE_M*RANGE_M:return {}
	var last:Dictionary=_told.get(id,{})
	if not last.is_empty() and last.who.get_ref()==observer and last.eyes.get_ref()==player and now>=last.time and now-last.time<COOLDOWN_S:return {}
	var risk:=latest(player,now)
	if risk.is_empty():return {}
	if _told.size()>=256:_told.clear()
	_told[id]={"who":weakref(observer),"eyes":weakref(player),"time":now}
	return {"time":now,"text":risk.text}

static func latest(player:Node3D,now:float)->Dictionary:
	var kind:=detect(player)
	return {} if kind.is_empty() else {"at":now,"kind":kind,"text":TEXTS[kind]}

static func detect(player:Node3D)->String:
	if not is_instance_valid(player) or not player.is_inside_tree():return ""
	var ahead:=-player.global_basis.z
	ahead.y=0.
	return str(probe(player,ahead.normalized(),{"left":6}).get("kind",""))

## Stop when the ambient ray budget runs out. A solid vertical obstruction
## must have space below it to be a lintel. Do not mistake a door for its frame.
static func probe(player:Node3D,ahead:Vector3,budget:Dictionary)->Dictionary:
	var world:=player.get_world_3d()
	if world==null or not player.global_transform.is_finite():return {}
	var space:=world.direct_space_state
	var eyes:=player.global_position
	var crown:=eyes+Vector3.UP*CROWN_ABOVE_EYES
	var hit:=_ray(space,eyes,crown+Vector3.UP*CLEARANCE,budget)
	if hit.is_empty() and ahead.is_finite() and ahead.length_squared()>.5:
		hit=_ray(space,crown,crown+ahead*LOOK_AHEAD,budget)
		if not hit.is_empty():
			var down:=Vector3.DOWN*.49
			var below:=_ray(space,crown+down,Vector3(hit.position)+down+ahead*.09,budget)
			if not below.is_empty():return {}
	if hit.is_empty() or budget.get("unknown",false):return {}
	var body:Node=hit.collider
	if body==null or body.is_queued_for_deletion():return {}
	return {"at":hit.position,"kind":_kind(player,hit.position,body),"object":body}

static func _kind(player:Node3D,point:Vector3,body:Node)->String:
	var parent:=body
	for _i in 4:
		if parent==null:break
		if parent.is_in_group(&"trees") or parent.is_in_group(&"tree_branches"):return "branch"
		parent=parent.get_parent()
	var inside:=false
	for room:Node3D in TRAVEL.houses(player.get_tree()):
		if not is_instance_valid(room) or not room.is_inside_tree():continue
		if room.has_method("_reach_squared") and room.global_position.distance_squared_to(point)>room._reach_squared():continue
		var door:Variant=room.door() if room.has_method("door") else null
		if door is Node3D and door.is_inside_tree():
			var delta:Vector3=point-door.global_position
			if absf(delta.y)<2.9 and Vector2(delta.x,delta.z).length()<DOOR_M:return "doorway"
		if room.has_method("contains") and room.contains(point):inside=true
	return "ceiling" if inside else "overhead"

static func _ray(space:PhysicsDirectSpaceState3D,from:Vector3,to:Vector3,budget:Dictionary)->Dictionary:
	var query:=PhysicsRayQueryParameters3D.create(from,to,WORLD_LAYER)
	var skip:Array[RID]=[]
	for _i in 3:
		if int(budget.left)<=0:break
		budget.left-=1
		query.exclude=skip
		var hit:=space.intersect_ray(query)
		if hit.is_empty():return {}
		if hit.collider is CharacterBody3D or hit.collider is RigidBody3D:
			skip.append(hit.rid)
			continue
		return hit
	budget.unknown=true
	return {}
