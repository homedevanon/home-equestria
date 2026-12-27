extends Node
## Blue Fast's Cloudominium floats (dev 2026-11-04: "float around in the wind and turn VERY VERY
## GENTLY and VERY VERY SLOWLY"). Its pose is a pure function of TimeOfDay.active_seconds, which the
## save keeps, so anything saved inside comes back inside and nothing else is stored.
## The bounds only provide a short list. Test actual floor contact before
## carrying a rider. Follow each physics tick for an occupied deck, taking
## fewer steps while observed from a distance. Each pose is based on the
## same saved time and original placement, even after a long absence.
const RIDER:=preload("res://world/vehicles/platform_rider.gd")
const CONTACT:=preload("res://world/vehicles/platform_contact.gd")
var _player_ride:=RIDER.new()
var _loose_local:Dictionary={}
var _has_pose:=false
const CLOCK := "/root/TimeOfDay"
const STEP_SECONDS := 0.1
const RIDERS_SECONDS := 1.0
## Past this the player cannot tell: no transforms, and the next step lands on the true pose.
const FAR_METRES := 500.0
## One turn an hour: the old turn, kept for the rollback of FACE_TOWN.
const TURN_SECONDS := 3600.0
## The door faces the town wherever the wind takes the home (play test 2026-11-16: "Blue Fast's
## house moves around, which is fine, but I want it always facing the town"). The yaw is a function
## of the drifted position, so it stays a pure function of the clock (the save needs nothing new) and
## turns only as fast as the drift moves the bearing: a few hundredths of a degree a second.
## Riders follow through the same step as before (the hourly turn already rotated them about the
## pivot). Rollback: FACE_TOWN = false (one turn an hour again).
const FACE_TOWN := true
## The town's centre, the Town Hall (the soundscape's source of truth for it).
const TOWN: Vector3 = preload("res://world/audio/soundscape.gd").TOWN
## Metres and seconds of the slow waves. Periods share no factor, so the path never repeats soon.
const WAVES_X := [[6.0, 1373.0, 0.0], [2.0, 531.0, 1.1]]
const WAVES_Z := [[5.0, 1109.0, 0.6], [2.0, 613.0, 0.0]]
const WAVES_Y := [[0.5, 139.0, 0.0], [0.2, 67.0, 2.0]]
## The cloud and tower in the home's frame (measured, tools/cloudominium/test_cloud_drift.gd).
const ABOARD := AABB(Vector3(-26.0, -16.0, -30.0), Vector3(57.0, 43.0, 73.0))
const CARRY_LOOSE := true
## Dropped and loose items (briefcase_drops.gd, home_furnishing.gd ITEM_LAYER).
const LOOSE_LAYER := 1 << 17
const LOOSE_MAX := 64

var shell: Node3D
var frame: Node3D
var pivot := Vector3.ZERO
## The door side (layout frame +Z, shell.gd FRAME) at rest, in world space.
var front := Vector3.BACK
var _shell_rest := Transform3D.IDENTITY
var _frame_rest := Transform3D.IDENTITY
var _applied := Transform3D.IDENTITY
var _step_left := 0.0
var _riders_left := 0.0
var _riders: Array[Node] = []
var _loose: Array[RigidBody3D] = []
var _loose_query: PhysicsShapeQueryParameters3D
## Told the new frame after each step: painted surfaces read it in world space (materials.gd).
var on_moved: Callable
## The running game, for the player's body. Null in tools.
var game: Node

func bind(existing: Node3D, runtime: Node3D) -> void:
	process_physics_priority=-81
	shell = existing
	frame = runtime
	_shell_rest = existing.global_transform
	_frame_rest = runtime.global_transform
	pivot = _frame_rest.origin
	front = _frame_rest.basis.z
	_move(_clock(), null)

static func _wave(rows: Array, t: float) -> float:
	var sum := 0.0
	for row: Array in rows: sum += float(row[0]) * sin(TAU * t / float(row[1]) + float(row[2]))
	return sum

## Where the home is at clock time t, as a transform of its resting pose about the tower.
## `ahead` is the resting door direction: the turn points it at the town from the drifted tower.
static func motion(t: float, around: Vector3, ahead: Vector3) -> Transform3D:
	var offset := Vector3(_wave(WAVES_X, t), _wave(WAVES_Y, t), _wave(WAVES_Z, t))
	var turn := Basis(Vector3.UP, TAU * fposmod(t, TURN_SECONDS) / TURN_SECONDS)
	if FACE_TOWN:
		var level := Vector3(ahead.x, 0.0, ahead.z)
		var to_town := Vector3(TOWN.x - around.x - offset.x, 0.0, TOWN.z - around.z - offset.z)
		# A flat or degenerate bearing (never in Horseville: the home floats far from the hall) keeps rest.
		turn = Basis(Vector3.UP, level.signed_angle_to(to_town, Vector3.UP)) if level.length_squared() > 0.000001 and to_town.length_squared() > 1.0 else Basis.IDENTITY
	return Transform3D(turn, around + offset) * Transform3D(Basis.IDENTITY, -around)

func _clock() -> float:
	var clock := get_node_or_null(CLOCK)
	return float(clock.active_seconds) if clock != null else 0.0

## The rig's "Body" is looked up once per rig (again each RIDERS_SECONDS while the rig has none,
## or when the found one left it), not by a recursive find_child over the whole player every step.
var _rig_id := 0
var _body_cached: Node3D
var _had_body := false
var _body_recheck := 0.0

func _player(elapsed:=STEP_SECONDS) -> Node3D:
	var rig: Node3D = game.get("player") as Node3D if is_instance_valid(game) else null
	if rig == null: return null
	_body_recheck -= elapsed
	var lost := _had_body and not (is_instance_valid(_body_cached) and rig.is_ancestor_of(_body_cached))
	if rig.get_instance_id() != _rig_id or lost or (not _had_body and _body_recheck <= 0.0):
		_rig_id = rig.get_instance_id()
		_body_cached = rig.find_child("Body", true, false) as Node3D
		_had_body = _body_cached != null
		_body_recheck = RIDERS_SECONDS
	return _body_cached if _had_body else rig

func holds(point: Vector3) -> bool:
	return ABOARD.has_point(frame.to_local(point))

func _physics_process(delta: float) -> void:
	if not is_instance_valid(shell) or not is_instance_valid(frame):return
	var riding:=is_instance_valid(_player_ride.mount)
	_step_left-=delta
	_riders_left-=delta
	if _step_left>0. and not riding:return
	_step_left=STEP_SECONDS
	var player:=_player(delta if riding else STEP_SECONDS)
	if player!=null and player.global_position.distance_squared_to(frame.global_position)>FAR_METRES*FAR_METRES:
		if riding:_player_ride.let_go()
		if _riders.is_empty() and _loose.is_empty():return
	if _riders_left<=0.:
		_riders_left=RIDERS_SECONDS
		_update_riders()
	_move(_clock(),player)


func _claim_player(player:Node3D)->void:
	if not (player is CharacterBody3D and player.is_inside_tree()):
		if is_instance_valid(_player_ride.mount):_player_ride.let_go()
		return
	var at:=_feet(player)
	if not holds(at) or not CONTACT.supported(shell,player,at):
		if is_instance_valid(_player_ride.mount):_player_ride.let_go()
		return
	var view:=get_viewport().get_camera_3d()
	var tracked:=view is XRCamera3D and player.is_ancestor_of(view)
	_player_ride.setup(player,view,tracked)
	if not _player_ride.capture(frame,at,_player_ride.current_seat()):_player_ride.let_go()


func _move(t:float,player:Node3D)->void:
	if not is_finite(t):return
	var next:Transform3D=motion(t, pivot, front)
	if not next.is_finite():return
	_claim_player(player)
	_release_departed()
	if _has_pose and next==_applied:return
	var from_frame:=frame.global_transform
	var grounded:Array[RigidBody3D]=[]
	if not _loose.is_empty():
		var held:=_held_items()
		for i:int in range(_loose.size()-1,-1,-1):
			if not is_instance_valid(_loose[i]):
				_loose.remove_at(i)
				continue
			var item:=_loose[i]
			if item in held or not item.is_inside_tree() or not holds(item.global_position):continue
			if CONTACT.supported(shell,item,item.global_position,.44):grounded.append(item)
	_has_pose=true
	_applied=next
	shell.global_transform=next*_shell_rest
	frame.global_transform=next*_frame_rest
	if is_instance_valid(_player_ride.mount):_player_ride.carry()
	for item:RigidBody3D in grounded:
		CONTACT.transfer_prop(item,from_frame,frame.global_transform,_loose_local)
	if on_moved.is_valid():on_moved.call(frame.global_transform)


func _release_departed()->void:
	for index:int in range(_riders.size()-1,-1,-1):
		if not is_instance_valid(_riders[index]):
			_riders.remove_at(index)
			continue
		var pony:Node3D=_riders[index]
		if pony.moving_support!=frame:
			_riders.remove_at(index)
		elif not pony.is_inside_tree() or not holds(pony.global_position) or not CONTACT.supported(shell,pony,pony.global_position):
			pony.set_moving_support(null)
			_riders.remove_at(index)


func _exit_tree()->void:
	_player_ride.let_go()
	for i:int in _riders.size():
		if is_instance_valid(_riders[i]) and _riders[i].moving_support==frame:_riders[i].set_moving_support(null)
	_riders.clear()
	_loose.clear()
	_loose_local.clear()


func _held_items() -> Array:
	var inventory: Node = game.get("inventory") as Node if is_instance_valid(game) else null
	var held: Variant = inventory.get("held") if is_instance_valid(inventory) else null
	return (held as Dictionary).values() if held is Dictionary else []

## One box query over ABOARD on the loose-item layer, at the riders' 1 s rate.
func _update_loose() -> void:
	_loose.clear()
	if not CARRY_LOOSE or not frame.is_inside_tree(): return
	if _loose_query == null:
		var box := BoxShape3D.new(); box.size = ABOARD.size
		_loose_query = PhysicsShapeQueryParameters3D.new()
		_loose_query.shape = box
		_loose_query.collision_mask = LOOSE_LAYER
		_loose_query.collide_with_areas = false
	_loose_query.transform = frame.global_transform * Transform3D(Basis.IDENTITY, ABOARD.get_center())
	for hit: Dictionary in frame.get_world_3d().direct_space_state.intersect_shape(_loose_query, LOOSE_MAX):
		var item := hit.get("collider") as RigidBody3D
		if item != null and item not in _loose: _loose.append(item)
	var active:Dictionary={}
	for obj:RigidBody3D in _loose:active[obj.get_rid()]=true
	for id:RID in _loose_local.keys():
		if not active.has(id):_loose_local.erase(id)

## The VR Body node is the room-scale origin, often a metre from where the player stands.
func _feet(player: Node3D) -> Vector3:
	var view := get_viewport().get_camera_3d()
	if view is XRCamera3D and player.is_ancestor_of(view):
		return Vector3(view.global_position.x, player.global_position.y, view.global_position.z)
	return player.global_position

func _update_riders() -> void:
	_update_loose()
	_release_departed()
	for navigator: Node in get_tree().get_nodes_in_group("pony_navigators"):
		var pony: Node3D = navigator.get("pony") as Node3D
		if pony == null or not pony.has_method("set_moving_support") or pony.moving_support != null: continue
		if holds(pony.global_position) and CONTACT.supported(shell,pony,pony.global_position):
			pony.set_moving_support(frame)
			_riders.append(pony)
