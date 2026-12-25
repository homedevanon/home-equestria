extends RefCounted
## Repeated residents can share the result of sampling the very same
## authored animation on the same skeleton. Retain only data, no players,
## skeletons or library handles. The first instance still takes the full
## path. A fresh profile gets independent mutable copies.
const SCENES:=[
	"res://world/characters/body_shapes/mare.scn",
	"res://world/characters/body_shapes/filly.scn",
	"res://world/characters/body_shapes/stallion.scn",
]
const LIMIT:=12
static var enabled:bool="--fresh-gait-frames" not in OS.get_cmdline_user_args()
static var entries:={}
static var hits:=0


static func forget()->void:
	entries.clear()
	hits=0


static func _invalidate(clip_id:int)->void:
	entries.erase(clip_id)


static func stamp(player:AnimationPlayer,body:Skeleton3D,parents:PackedInt32Array,rest:Array[Transform3D])->Array:
	var root:=player.get_node_or_null(player.root_node)
	if root==null or not root.is_ancestor_of(body):return []
	var names:=PackedStringArray()
	var initial:Array[Transform3D]=[]
	for i in body.get_bone_count():
		if not body.is_bone_enabled(i):return []
		names.append(body.get_bone_name(i))
		initial.append(body.get_bone_pose(i))
	# Compare paths and packed names directly. Mixed Variant buffers
	# can have padding between strings. Preserve the exact numeric
	# transforms of each rest and pose, including signs on zeros.
	return [root.get_path_to(body), names, parents, var_to_bytes(rest), var_to_bytes(initial)]


static func read(clip:Animation,key:Array,frames:int)->Array:
	if key.is_empty() or clip==null:return []
	var rows:Array=entries.get(clip.get_instance_id(),[])
	for row:Dictionary in rows:
		if row.frames.size()!=frames or row.key!=key:continue
		hits+=1
		return row.frames.duplicate(true)
	return []


## What follows from these frames alone (which bones move, the joint limits): a dictionary every body with
## the same clip and stamp shares and may fill. It leaves with its row, when the clip changes. Without
## such a row the caller gets an empty one of its own.
static func facts(clip:Animation,key:Array,frames:int)->Dictionary:
	if key.is_empty() or clip==null:return {}
	for row:Dictionary in entries.get(clip.get_instance_id(),[]):
		if row.frames.size()!=frames or row.key!=key:continue
		if not row.has("facts"):row.facts={}
		return row.facts
	return {}


static func remember(clip:Animation,key:Array,frames:Array)->void:
	if clip==null or key.is_empty():return
	var id:=clip.get_instance_id()
	if not entries.has(id):
		if entries.size()>=LIMIT:return
		entries[id]=[]
		var reset:=_invalidate.bind(id)
		if not clip.changed.is_connected(reset):clip.changed.connect(reset,CONNECT_ONE_SHOT)
	var rows:Array=entries[id]
	if rows.size()<SCENES.size():rows.append({"key":key,"frames":frames.duplicate(true)})
