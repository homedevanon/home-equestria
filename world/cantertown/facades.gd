extends RefCounted
## One shared model per street design at each distance. Swap the last address
## into the outgoing slot so a step across the street only moves the two houses
## whose distance actually changed. All transformations are relative to Sun Court.
const DIR := "res://world/cantertown/homes/"
const SHADER := preload("res://world/cantertown/house.gdshader")
const LAYERS := ["hill","street","walk"]
const TRY := preload("res://world/perf/try_switch.gd")
const SHADE := preload("res://world/cantertown/shade.tres")
## Houses along the street throw the shadow of their far model, those beside you their own.
static var light_shadows := not TRY.off("canter_shadow")
# These custom-data colours are in the same display space as the artist palette.
const COLORS := [
	Color(1.,1.,1.,0.),Color(.462,.405,.913,.74),Color(.916,.375,.687,.71),
	Color(.344,.592,.789,.81),Color(.863,.473,.982,.682),
	Color(.335,.377,.632,.92),Color(.683,.412,.821,.83),
]
var parent: Node3D
var batches := {}
var material := ShaderMaterial.new()
var sizes := {}
var slots := {}
var by_id := {}
var changed := {}
var visible := false
## Prepare one street batch at a time while the distant city is still
## showing. Loading all the street and walk meshes at one camera cut
## cost 15 ms before a single house could be drawn.
var meshes := {}
var _reading := ""
var _read := false

func _init(court: Node3D, houses: Array) -> void:
	parent=Node3D.new()
	parent.name="Streets"
	parent.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
	court.add_child(parent)
	material.shader=SHADER
	material.set_shader_parameter("avenue",true)
	for h in houses:
		var key: String=h.design
		sizes[key]=int(sizes.get(key,0))+1
		by_id[h.id]=h

func _batch(key:String,tier:int) -> Dictionary:
	var label:=key+"_"+str(LAYERS[tier])
	if batches.has(label):return batches[label]
	if label==_reading:_take()
	var mesh: Mesh=meshes[label] if meshes.get(label)!=null else load(DIR+label+".res")
	meshes.erase(label)
	var bank:=MultiMesh.new()
	bank.transform_format=MultiMesh.TRANSFORM_3D
	bank.use_custom_data=true
	bank.mesh=mesh
	bank.instance_count=sizes[key]
	bank.visible_instance_count=0
	var instance:=MultiMeshInstance3D.new()
	instance.name="H"+label
	instance.multimesh=bank
	instance.visible=false  # flush() publishes the first populated bounds.
	instance.material_override=preload("res://world/look/glazing/leadwork.gd").paint(mesh,material)
	instance.gi_mode=GeometryInstance3D.GI_MODE_DISABLED
	if tier==0:instance.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	var batch:={"mesh":bank,"visual":instance,"local":mesh.get_aabb(),"clients":[],"name":label}
	if tier==1:
		var low:=MultiMesh.new()
		low.transform_format=MultiMesh.TRANSFORM_3D
		low.mesh=load(DIR+key+"_"+str(LAYERS[0])+".res")
		low.instance_count=sizes[key]
		low.visible_instance_count=0
		var caster:=MultiMeshInstance3D.new()
		caster.name="Shade"
		caster.multimesh=low
		caster.material_override=SHADE
		caster.gi_mode=GeometryInstance3D.GI_MODE_DISABLED
		caster.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		instance.add_child(caster)
		batch["low"]=low
		batch["caster"]=caster
		shade(batch)
	batches[label]=batch
	return batch

func shade(batch:Dictionary)->void:
	if not batch.has("caster"):return
	batch.caster.visible=light_shadows
	batch.visual.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if light_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_ON

func read_ahead()->void:
	if _read:return
	if not _reading.is_empty():
		if ResourceLoader.load_threaded_get_status(DIR+_reading+".res")!=ResourceLoader.THREAD_LOAD_IN_PROGRESS:_take()
		return
	# The hill mesh also casts the street batch's shadow. Build it first
	# so that _batch never waits on a second resource during preparation.
	for tier in LAYERS.size():
		for key:String in sizes:
			var label:=key+"_"+str(LAYERS[tier])
			if batches.has(label):continue
			if meshes.has(label):
				if meshes[label]==null:continue
				_batch(key,tier)
				return
			if ResourceLoader.load_threaded_request(DIR+label+".res")==OK:_reading=label
			else:meshes[label]=null
			return
	_read=true

func _take()->void:
	if _reading.is_empty():return
	meshes[_reading]=ResourceLoader.load_threaded_get(DIR+_reading+".res") as Mesh
	_reading=""

func _assign(batch:Dictionary,index:int,home:RefCounted)->void:
	var bank:MultiMesh=batch.mesh
	if batch.has("low"):batch.low.set_instance_transform(index,home.pose)
	bank.set_instance_transform(index,home.pose)
	var swatch:Color=COLORS[home.swatch]
	if not home.lit:swatch.a=-1.-swatch.a
	bank.set_instance_custom_data(index,swatch)

func show(h:RefCounted,level:int)->void:
	if h.level==level:return
	if h.level>=0:
		var old:=_batch(h.design,h.level)
		var at:=int(slots[h.id])
		var back:String=old.clients.pop_back()
		slots.erase(h.id)
		if back!=h.id:
			slots[back]=at
			old.clients[at]=back
			_assign(old,at,by_id[back])
		changed[old.name]=old
	h.level=level
	if level<0:return
	var draw:=_batch(h.design,level)
	var next:int=draw.clients.size()
	draw.clients.append(h.id)
	slots[h.id]=next
	_assign(draw,next,h)
	changed[draw.name]=draw

# Set the visible count and bounds together, once per changed bank. Otherwise
# the first frame in a fresh slot can be culled using its old street's bounds.
func flush() -> void:
	for batch: Dictionary in changed.values():
		var bank: MultiMesh = batch.mesh
		var clients: Array = batch.clients
		if not clients.is_empty():
			var box: AABB = by_id[clients[0]].pose * batch.local
			for i in range(1,clients.size()):
				var home: RefCounted = by_id[clients[i]]
				box = box.merge(home.pose * batch.local)
			batch.visual.custom_aabb=box.grow(.26)
			if batch.has("caster"):batch.caster.custom_aabb=box.grow(.26)
		bank.visible_instance_count=clients.size()
		if batch.has("low"):batch.low.visible_instance_count=clients.size()
		batch.visual.visible=not clients.is_empty()
	changed.clear()

func display(on:bool)->void:
	visible=on
	parent.visible=on

func dispose()->void:
	slots.clear()
	changed.clear()
	batches.clear()
	parent.free()

