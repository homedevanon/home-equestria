extends Node
## The air of the city: the clouds it stands on, its street lamps, the daylight in its basins and
## the light of high altitude.
##
## The clouds are drawn by vapour.gd with the running Better Clouds material. That needs the mod
## and volumetric clouds. Without them (mod off, Quest, the two lowest presets, a sky that was just
## rebuilt) the walked cloud itself is shown: the same triangles that carry the feet, in the
## game's own cloud material. One of the two is always there.
const CLOUDS:=preload("res://world/buildings/cloudominium/materials.gd")
const LAMPS:=preload("res://world/street_lamps.gd")
const VIEW:=preload("res://world/player_view.gd")
const PLACE:=preload("res://world/sky_place.gd")
const SHAPE:=preload("res://world/cloudsdale/cloud_shape.gd")
const MOD:="/root/Mods/better_clouds"
const CLOUD_LAYER:=1<<18
## Better Clouds updates at 1000 and the banks read it in the same frame.
const AFTER_CLOUDS:=1001
## How long the banks may be missing before the plain floor stands in.
const PATIENCE:=1.5
## The body of the cloud under the streets: read every fourth sample, and this far under its true
## surface, so that it does not rise through the pavings.
const BODY_STRIDE:=4
const BODY_DEPTH:=2.2
## Under the pavings that lie on the cloud.
const SINK:=.02
const DAY_STEP:=.5
## Metres of view per metre of size. A thing smaller than half a degree is left out.
const REACH:=110.
const RAIL_REACH:=140.
const SMALL:=9.
const NEAR:=700.
## Rooms of the factory without a distant version of their own.
const FACTORY_ROOMS:=["K21 ","K23 ","K31 ","K34 ","K41 ","K43 ","K44 ","K46 ","K47 ","K52 ","K54 ","K61 ","K63 ","Phial ","Prism "]
const FACTORY_REACH:=120.
## The town's sun shadow, one mesh for each 32 m of ground (tools/cloudsdale/bake_shadow.gd).
const SHADOW:="res://world/cloudsdale/city.shadow.scn"
var city:Node3D
var scene:Node3D
var banks:Banks
var floor_:Node3D
var _arrived:=false
var _open_for:=0.
var _basins:Array[ShaderMaterial]=[]
var _missing:=0.
var _retry:=0.
var _pause:=1.
var _day:=-1.
var _day_wait:=0.
var _task:=-1
var _tiles:Array[ArrayMesh]=[]       # from the worker
var shadow:Node3D
var _shadow_asked:=false

## vapour.gd with its volumes made ready by a worker, and kept for the visit. A cloud preset that is
## switched, or the mod off and on again, then binds in one frame.
class Banks extends "res://world/cloudsdale/vapour.gd":
	var ready_fields:Dictionary={}
	## city.gd keeps the shader of the banks from visit to visit and writes it ahead.
	var shader_of:Callable
	var _job:=-1
	var _asked:=false

	func new_shader(code:String)->Shader:
		return shader_of.call(code)

	## True when every volume is here. The first call starts the worker.
	func prepared(root:Node3D)->bool:
		if not _asked:
			_asked=true
			var layers:Array=[]
			for node:Node in [root]+root.find_children("*","Node3D",true,false):
				if node.has_meta("cloud_layers"):layers.append_array(node.get_meta("cloud_layers"))
			if layers.is_empty():return false
			_job=WorkerThreadPool.add_task(_unpack.bind(layers),false,"cloudsdale clouds")
			return false
		if _job!=-1:
			if not WorkerThreadPool.is_task_completed(_job):return false
			WorkerThreadPool.wait_for_task_completion(_job)
			_job=-1
		return not ready_fields.is_empty()

	func _unpack(layers:Array)->void:
		var made:={}
		for payload:Dictionary in layers:
			var s:Array=payload.shape
			var size:=int(s[0])*int(s[1])
			var raw:=(payload.data as PackedByteArray).decompress(size*int(s[2]),FileAccess.COMPRESSION_DEFLATE)
			if raw.size()!=size*int(s[2]):continue
			var slices:Array[Image]=[]
			for i:int in int(s[2]):slices.append(Image.create_from_data(int(s[0]),int(s[1]),false,Image.FORMAT_R8,raw.slice(i*size,(i+1)*size)))
			var volume:=ImageTexture3D.new()
			if volume.create(Image.FORMAT_R8,int(s[0]),int(s[1]),int(s[2]),false,slices)==OK:made[str(payload.calibration[0])]=volume
		ready_fields=made

	func fog_material(payload:Dictionary)->ShaderMaterial:
		var volume:Texture3D=ready_fields.get(str(payload.calibration[0]))
		if volume==null:return null
		if shared==null:shared=shader_of.call(bank_code())
		var mat:=ShaderMaterial.new()
		mat.shader=shared
		mat.render_priority=Material.RENDER_PRIORITY_MAX-2
		mat.set_shader_parameter("field",volume)
		mat.set_shader_parameter("cloud_detail",detail)
		mat.set_shader_parameter("spacing",payload.step)
		mat.set_shader_parameter("texel_origin",Vector3(payload.origin[0],payload.origin[1],payload.origin[2]))
		mat.set_shader_parameter("d_limit",float(payload.per_metre))
		mat.set_shader_parameter("packed_bias",float(payload.bias))
		set_core(mat,payload)
		return mat

	func hide()->void:
		for drawn:Variant in fields:
			if is_instance_valid(drawn):drawn.visible=false

	func drop()->void:
		detach()
		if _job!=-1:WorkerThreadPool.wait_for_task_completion(_job)
		_job=-1
		_asked=false
		ready_fields.clear()

## What the banks will be drawn with: [mesh, shader, its shadow]. Empty without Better Clouds, with one
## this was not written for, and on a preset without volumetric clouds (its overlay is hidden then).
static func ahead(clouds:Node,shader_of:Callable)->Array[Array]:
	var out:Array[Array]=[]
	var overlays:Variant=clouds.get("_overlays") if clouds!=null else null
	if not overlays is Dictionary:return out
	for overlay:Variant in overlays.values():
		if not is_instance_valid(overlay) or not overlay is MeshInstance3D or not overlay.visible:continue
		var source:=(overlay as MeshInstance3D).material_override as ShaderMaterial
		if source==null or source.shader==null or not Banks.knows(source.shader.code):continue
		var made:=Banks.new()
		made.material_source=source
		var code:=made.bank_code()
		var codes:=[code]
		var little:=made.small_code(code) if RenderingServer.get_current_rendering_method()=="forward_plus" else ""
		if not little.is_empty():
			codes.append_array([made.light_code(code),made.wipe_code()])
			# The two of the small picture are drawn on a canvas: written ahead, but no hidden mesh can wear them.
			shader_of.call(little)
			shader_of.call(made.SMALL_HEAD+made.SMALL_SCENE+made.SMALL_DEEP)
		for text:String in codes:out.append([(overlay as MeshInstance3D).mesh,shader_of.call(text),GeometryInstance3D.SHADOW_CASTING_SETTING_OFF])
		break
	return out

func open(owner_:Node3D,body:Node3D)->void:
	city=owner_
	scene=body
	process_priority=AFTER_CLOUDS
	banks=Banks.new()
	banks.shader_of=city.shader_of
	_light_lamps()
	_find_basins()
	_set_ranges()
	_shadow_asked=ResourceLoader.exists(SHADOW) and ResourceLoader.load_threaded_request(SHADOW,"PackedScene")==OK
	add_to_group(PLACE.GROUP)

func close()->void:
	set_process(false)
	remove_from_group(PLACE.GROUP)
	if banks!=null:banks.drop()
	banks=null
	_await_floor()
	_tiles.clear()
	if is_instance_valid(floor_):floor_.queue_free()
	floor_=null
	for mat:ShaderMaterial in _basins:mat.set_shader_parameter(&"day",1.)
	_basins.clear()
	# (A request nobody fetches would hold the file.)
	if _shadow_asked:ResourceLoader.load_threaded_get(SHADOW)
	_shadow_asked=false
	shadow=null
	scene=null

func _exit_tree()->void:
	# The whole world went at once (scene reload, quit): nobody called close().
	if scene!=null or banks!=null:close()

## What stands under the feet now: "vapour", "floor" or "" for the moment between.
func footing()->String:
	if banks!=null and not banks.fields.is_empty() and _missing<=0.:return "vapour"
	return "floor" if is_instance_valid(floor_) and floor_.visible else ""

func sky_weight(at:Vector3)->float:
	if not is_instance_valid(scene) or not scene.is_inside_tree():return 0.
	var middle:=scene.global_position
	return (1.-smoothstep(260.,700.,Vector2(at.x-middle.x,at.z-middle.z).length()))*smoothstep(30.,130.,at.y-middle.y)

func _process(delta:float)->void:
	if not is_instance_valid(scene) or not scene.is_inside_tree():return
	_tick_day(delta)
	if _shadow_asked and ResourceLoader.load_threaded_get_status(SHADOW)!=ResourceLoader.THREAD_LOAD_IN_PROGRESS:_hang_shadow()
	if _vapour(delta):_missing=0.
	else:_missing+=delta
	_stand_in(_missing>=PATIENCE)
	if not _arrived:_take_over(delta)

## The distant city stays until the cloud of the near one is drawn. Someone who is set down in the
## middle of it never sees the coarse one.
func _take_over(delta:float)->void:
	_open_for+=delta
	var eye:=VIEW.camera(self)
	var near:=eye!=null and eye.global_position.distance_to(scene.global_position)<NEAR
	if footing()=="" and not near and _open_for<8.:return
	_arrived=true
	var far:Variant=city.manager.proxies if is_instance_valid(city) and is_instance_valid(city.manager) else null
	if is_instance_valid(far) and far.has_method("retire"):far.retire(city.ZONE)

# ---- the clouds ----

func _source()->Node:
	var clouds:=get_node_or_null(MOD)
	return clouds if clouds!=null and not clouds.is_queued_for_deletion() and clouds.is_inside_tree() else null

func _sky(clouds:Node)->Node:
	var overlays:Variant=clouds.get("_overlays")
	if not overlays is Dictionary:return null
	for sky:Node in get_tree().get_nodes_in_group("sky_controller"):
		if overlays.has(sky) and is_instance_valid(overlays[sky]) and overlays[sky].visible:return sky
	return null

## The plain cloud also where the banks could be drawn. No preset says so: a proposal for weak cards.
func _plain_wanted()->bool:
	var quality:=get_node_or_null(^"/root/Quality")
	return quality!=null and not bool(quality.get_value("cloud_banks",true))

## True while the banks are drawn this frame.
func _vapour(delta:float)->bool:
	var clouds:=_source()
	var sky:Node=_sky(clouds) if clouds!=null else null
	if sky==null or _plain_wanted():
		# Volumetric clouds are off, or the mod is. Its material is gone or stands still.
		# Nothing to wait for: the plain floor comes at once.
		if not banks.fields.is_empty():banks.detach()
		_missing=maxf(_missing,PATIENCE)
		_retry=0.
		_pause=1.
		return false
	if banks.fields.is_empty() or banks.sky!=sky:
		_retry-=delta
		if _retry>0. or not banks.prepared(scene):return false
		if not banks.attach(scene,sky,clouds):
			# A Better Clouds this adapter does not know. The plain floor stays, and we ask less often.
			_retry=_pause
			_pause=minf(_pause*2.,30.)
			return false
		_pause=1.
	if sky.process_mode==Node.PROCESS_MODE_DISABLED:
		# Luna's dream has its own sky.
		banks.hide()
		return true
	var camera:=VIEW.camera(self)
	if camera==null or not camera.is_inside_tree():return true
	return banks.sync(camera)

# ---- the plain cloud ----

func _stand_in(wanted:bool)->void:
	if not wanted:
		if is_instance_valid(floor_):floor_.visible=false
		return
	if is_instance_valid(floor_):
		floor_.visible=true
		return
	if _task==-1:
		var rows:Array=[]
		var home:=scene.global_transform.affine_inverse()
		for solid:Node in scene.find_children("*","StaticBody3D",true,false):
			if (solid as StaticBody3D).collision_layer&CLOUD_LAYER==0:continue
			for col:Node in solid.get_children():
				var shape:ConcavePolygonShape3D=(col as CollisionShape3D).shape as ConcavePolygonShape3D if col is CollisionShape3D else null
				if shape!=null:rows.append([(home*(col as CollisionShape3D).global_transform)*shape.get_faces(),true])
		_task=WorkerThreadPool.add_task(_cast.bind(rows,_bulk()),true,"cloudsdale floor")
		return
	if not WorkerThreadPool.is_task_completed(_task):return
	_await_floor()
	floor_=Node3D.new()
	floor_.name="Plain cloud"
	floor_.position.y=-SINK
	for mesh:ArrayMesh in _tiles:
		var part:=MeshInstance3D.new()
		part.mesh=mesh
		part.material_override=CLOUDS.get_material("cloud")
		part.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		part.gi_mode=GeometryInstance3D.GI_MODE_DISABLED
		floor_.add_child(part)
	_tiles.clear()
	scene.add_child(floor_)

## The volume under the town, with its origin in the space of the scene.
func _bulk()->Dictionary:
	var streets:=scene.find_child("Streets",true,false) as Node3D
	if streets==null:return {}
	for payload:Dictionary in streets.get_meta("cloud_layers",[]):
		var at:=scene.global_transform.affine_inverse()*streets.global_position
		var copy:=payload.duplicate()
		copy.origin=[payload.origin[0]+at.x,payload.origin[1]+at.y,payload.origin[2]+at.z]
		return copy
	return {}

func _await_floor()->void:
	if _task!=-1:WorkerThreadPool.wait_for_task_completion(_task)
	_task=-1

## On a worker: the walked triangles, and under them the body of the cloud that carries the streets.
func _cast(rows:Array,bulk:Dictionary)->void:
	if not bulk.is_empty():rows.append([SHAPE.skin(bulk,BODY_STRIDE,BODY_DEPTH),false])
	_tiles=SHAPE.meshes(rows)

# ---- lamps and basins ----

## The lanterns outdoors, by the owner the art gave them. A lamp in a shop or a home burns as it does.
func lamps()->Array[OmniLight3D]:
	var found:Array[OmniLight3D]=[]
	var town:=scene.find_child("TownArt",true,false)
	if town==null:return found
	var trim:=town.get_node_or_null("Trim")
	if trim!=null:
		for light:Node in trim.find_children("Lamp_*","OmniLight3D",true,false):found.append(light as OmniLight3D)
	for path:String in ["QuayArt/Pendant_0","WeatherArt/Pendant_7","WeatherArt/Pendant_8"]:
		var light:=town.get_parent().get_node_or_null(path) as OmniLight3D
		if light!=null:found.append(light)
	return found

func _light_lamps()->void:
	for light:OmniLight3D in lamps():
		if not light.has_meta("night_energy"):light.set_meta("night_energy",light.light_energy)
		# The art gave these small lamps a short fade. A quality change must not stretch it to 45 m.
		light.set_meta("indoor_lamp_fade",true)
		light.add_to_group(LAMPS.GROUP)
	get_tree().call_group("sky_controller","_refresh_lamps")

func _find_basins()->void:
	var seen:={}
	for node:Node in scene.find_children("*","GeometryInstance3D",true,false):
		var mats:Array=[(node as GeometryInstance3D).material_override]
		if node is MeshInstance3D and (node as MeshInstance3D).mesh!=null:
			for i:int in (node as MeshInstance3D).mesh.get_surface_count():mats.append((node as MeshInstance3D).get_active_material(i))
		for mat:Variant in mats:
			if not mat is ShaderMaterial or seen.has(mat):continue
			seen[mat]=true
			if (mat as ShaderMaterial).get_shader_parameter(&"day")!=null:_basins.append(mat)

func _tick_day(delta:float)->void:
	_day_wait-=delta
	if _day_wait>0. or _basins.is_empty():return
	_day_wait=DAY_STEP
	var clock:=get_node_or_null("/root/TimeOfDay")
	var day:=snappedf(clampf(float(clock.daylight()),0.,1.),.01) if clock!=null else 1.
	if day==_day:return
	_day=day
	for mat:ShaderMaterial in _basins:mat.set_shader_parameter(&"day",day)

# ---- what is too small to see from here ----

func _set_ranges()->void:
	for node:Node in scene.find_children("*","GeometryInstance3D",true,false):
		var item:=node as GeometryInstance3D
		if item.visibility_range_end>0.:continue
		var box:=item.get_aabb()
		var half:=box.size.length()*.5
		var end:=0.
		if item is MultiMeshInstance3D:
			var rows:=(item as MultiMeshInstance3D).multimesh
			if rows==null or rows.mesh==null:continue
			end=half+maxf(70.,rows.mesh.get_aabb().size.length()*RAIL_REACH)
		elif item is MeshInstance3D and (item as MeshInstance3D).mesh!=null:
			var size:=item.global_basis.get_scale()*box.size
			var longest:=maxf(size.x,maxf(size.y,size.z))
			if longest<SMALL:end=half+maxf(45.,longest*REACH)
			elif FACTORY_ROOMS.any(func(room:String)->bool:return str(item.name).begins_with(room)):end=half+FACTORY_REACH
		if end<=0.:continue
		item.visibility_range_end=end
		item.visibility_range_end_margin=end*.06

# ---- the town's shadow ----

static func _fits(piece:GeometryInstance3D,home:Transform3D,row:Array)->bool:
	var rows:MultiMesh=(piece as MultiMeshInstance3D).multimesh if piece is MultiMeshInstance3D else null
	var mesh:Mesh=(piece as MeshInstance3D).mesh if piece is MeshInstance3D else rows.mesh if rows!=null else null
	if mesh==null or row[1]!=(rows.instance_count if rows!=null else 1):return false
	# (Four kilometres from the middle of the world a place is only good to a fraction of a millimetre.)
	var box:AABB=home*piece.global_transform*mesh.get_aabb()
	return box.position.distance_to(row[0].position)<.02 and box.end.distance_to(row[0].end)<.02

## The sun drew every piece of the town again for each of its four maps: 2.7 million triangles at the
## harbour. The pieces that stand still hand their shadow to a coarse copy. Doors, bell, balloons and
## everything else keep their own. A copy made from another city is refused, and all is as it was.
func _hang_shadow()->void:
	_shadow_asked=false
	var packed:=ResourceLoader.load_threaded_get(SHADOW) as PackedScene
	if packed==null:return
	var made:=packed.instantiate() as Node3D
	var art:Node3D=city.art()
	var home:=art.global_transform.affine_inverse()
	var pieces:Array[GeometryInstance3D]=[]
	var rows:Dictionary=made.get_meta("casters",{})
	for path:String in rows:
		var piece:=art.get_node_or_null(path) as GeometryInstance3D
		if not _fits(piece,home,rows[path]):
			push_warning("[cloudsdale] city.shadow.scn does not fit the city at "+path+": run tools/cloudsdale/bake_shadow.gd")
			made.free()
			return
		pieces.append(piece)
	for piece:GeometryInstance3D in pieces:piece.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	art.add_child(made)
	shadow=made
