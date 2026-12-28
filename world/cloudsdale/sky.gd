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
# TownBuild's prisms and panes must precede the banks (30 in Better Clouds
# 1.x). Do this at open, before lamp.gd copies the unlit window materials.
# Leave the light pools over the banks, as in the original town.
const BEFORE_BANKS:={112:21,119:28}
var _glass:Dictionary[Material,int]={}
var _missing:=0.
var _retry:=0.
var _pause:=1.
var _day:=-1.
var _day_wait:=0.
var _task:=-1
var _cancel_floor:Semaphore
var _tiles:Array[ArrayMesh]=[]       # from the worker
var shadow:Node3D
var _shadow_asked:=false

## An ordinary sky pass draws the atmosphere behind a bank. Its companion
## pass over solid land must use the same order, or the outline of a mountain
## appears in opaque cloud. Change it only where there cannot be sky cloud
## between the eye and the city. Keep the artist's order within the banks.
class Deck:
	const CELLS:=64
	const CLEAR:=64
	const FIRST:=120      # after the glass at 119, before the first bank at 121
	var lift:=Vector4.ZERO
	var slope:=0.
	var origins:=PackedVector3Array()
	var clear:=false
	var lowered:ShaderMaterial
	var _width:Variant
	var _base:Variant
	var _thickness:Variant

	## Allow the joint clearing only while the mounted shader uses this
	## lift law. Its shape is stable across weather and time of day.
	func read(source:ShaderMaterial)->bool:
		if source==null or source.shader==null:return false
		var code:=source.shader.code
		if not code.contains("max(cloud_city.z - cloud_base, 0.0) * (1.0 - smoothstep(cloud_city.w, cloud_city.w + cloud_city_slope, distance(xz, cloud_city.xy)))"):return false
		if not code.contains("(p.y - cloud_base - cloud_city_rise(p.xz)) / cloud_thickness") or not code.contains("if (hb < 0.0 || hb > cloud_span_max()) return 0.0;"):return false
		var city:Variant=source.get_shader_parameter(&"cloud_city")
		var width:Variant=source.get_shader_parameter(&"cloud_city_slope")
		var shader:=source.shader.get_rid()
		_width=RenderingServer.shader_get_parameter_default(shader,&"cloud_city_slope")
		_base=RenderingServer.shader_get_parameter_default(shader,&"cloud_base")
		_thickness=RenderingServer.shader_get_parameter_default(shader,&"cloud_thickness")
		if width==null:width=_width
		if not city is Vector4 or not width is float:return false
		if not (city as Vector4).is_finite() or city.z<=0. or city.w<=0. or not is_finite(float(width)) or width<=0.:return false
		lift=city
		slope=width
		return true

	## ShaderMaterial does not emit changed when a uniform is set or
	## cleared. Read live overrides, using this shader's cached defaults.
	func matches(source:ShaderMaterial)->bool:
		var city:Variant=source.get_shader_parameter(&"cloud_city")
		if not city is Vector4 or city!=lift:return false
		var width:Variant=source.get_shader_parameter(&"cloud_city_slope")
		if width==null:width=_width
		if not width is float or width!=slope:return false
		var base:Variant=source.get_shader_parameter(&"cloud_base")
		if base==null:base=_base
		if not base is float or not is_finite(float(base)) or base<0.:return false
		var thickness:Variant=source.get_shader_parameter(&"cloud_thickness")
		if thickness==null:thickness=_thickness
		return thickness is float and is_finite(float(thickness)) and thickness>0.

	## Assume a sea-level base, at or below every weather setting. Up to
	## the midpoint of the lift ramp the height decreases concavely. From
	## there the tangent is a lower bound. A straight sight line between
	## points below this concave roof stays below it along its full length.
	func roof(radius:float)->float:
		var t:=(radius-lift.w)/slope
		return lift.z*(1.-smoothstep(0.,1.,t) if t<=.5 else 1.25-1.5*t)

	func distance_to_corner(a:Vector3,b:Vector3)->float:
		var centre:=Vector2(lift.x,lift.y)
		return (Vector2(a.x,a.z)-centre).abs().max((Vector2(b.x,b.z)-centre).abs()).length()

	## On the existing unpack worker. Most actual volumes fit in their
	## entirety. For a taller field check just the part above the roof.
	## A trilinear sample can only take density from an adjacent texel,
	## so each cell includes the reach of its outermost neighbours.
	func below(payload:Dictionary,raw:PackedByteArray,anchor:Vector3)->bool:
		var dims:Array=payload.shape
		var n:=Vector3i(dims[0],dims[1],dims[2])
		var p:Array=payload.origin
		var origin:=anchor+Vector3(p[0],p[1],p[2])
		var low:=origin+SHAPE.spot_of(payload,Vector3.ONE*-.5)
		var high:=origin+SHAPE.spot_of(payload,Vector3(n)-Vector3.ONE*.5)
		if high.y<roof(distance_to_corner(low,high))-1.:return true
		# BANK_DENSITY rejects bank_sdf > 5.77 for every direct sample.
		# Prove even the maximum byte below CLEAR will be rejected.
		var scale:=float(payload.calibration[1])*float(payload.per_metre)
		if scale<=0. or float(payload.bias)-CLEAR<=5.77*scale:return false
		var top:=PackedFloat32Array()
		for y in n.y:
			top.append(origin.y+SHAPE.spot_of(payload,Vector3(0,y+1,0)).y)
		for z in range(0,n.z,CELLS):
			var end_z:=mini(z+CELLS,n.z)
			for x in range(0,n.x,CELLS):
				var end_x:=mini(x+CELLS,n.x)
				var a:=origin+SHAPE.spot_of(payload,Vector3(x-1,0,z-1))
				var b:=origin+SHAPE.spot_of(payload,Vector3(end_x,0,end_z))
				var start_y:=top.bsearch(roof(distance_to_corner(a,b))-1.)
				if start_y>=n.y:continue
				for k in range(z,end_z):
					for j in range(start_y,n.y):
						var i:=(k*n.y+j)*n.x+x
						var end:=i+end_x-x
						# Eight R8 samples at once. If either upper bit
						# is set the block cannot certify empty space.
						while i+8<=end:
							if (raw.decode_u64(i) & ~0x3f3f3f3f3f3f3f3f)!=0:return false
							i+=8
						while i<end:
							if raw[i]>=CLEAR:return false
							i+=1
		return true

	func release()->void:
		if lowered!=null and lowered.render_priority==FIRST:
			lowered.render_priority=Material.RENDER_PRIORITY_MAX
		lowered=null

	func safe(eye:Vector3)->bool:
		if not eye.is_finite():return false
		var height:=roof(Vector2(eye.x-lift.x,eye.z-lift.y).length())
		# One metre for stereo, plus a short hysteresis band.
		return eye.y<height-(1. if lowered!=null else 3.)

	func shared_view(camera:Camera3D,mask:int)->bool:
		if not safe(camera.get_camera_transform().origin):return false
		# One material serves the headset, recording window, photo camera
		# and telescope. Keep the original order if their eyes disagree.
		# Godot 4.5 adds and removes this group in Viewport notifications.
		var main:=camera.get_viewport()
		if not main.is_in_group(&"_viewports"):return false
		var world:=camera.get_world_3d()
		for node:Node in camera.get_tree().get_nodes_in_group(&"_viewports"):
			if node==main:continue
			var view:=node as Viewport
			if not view or view.disable_3d:continue
			if view is SubViewport and view.render_target_update_mode==SubViewport.UPDATE_DISABLED:continue
			var other:=view.get_camera_3d()
			if not other or not (other.cull_mask&mask) or other.get_world_3d()!=world:continue
			if not safe(other.get_camera_transform().origin):return false
		return true

	func update(source:ShaderMaterial,camera:Camera3D,mask:int)->void:
		if lowered!=null and lowered!=source:release()
		if not shared_view(camera,mask):
			release()
		elif lowered==null and source.render_priority==Material.RENDER_PRIORITY_MAX:
			lowered=source
			lowered.render_priority=FIRST

## vapour.gd with its volumes made ready by a worker, and kept for the visit. A cloud preset that is
## switched, or the mod off and on again, then binds in one frame.
class Banks extends "res://world/cloudsdale/vapour.gd":
	var ready_fields:Dictionary={}
	## city.gd keeps the shader of the banks from visit to visit and writes it ahead.
	var shader_of:Callable
	var _job:=-1
	var _asked:=false
	var _deck:=Deck.new()
	var _allow_deck:=false
	var _checked:Shader

	func new_shader(code:String)->Shader:
		return shader_of.call(code)

	## True when every volume is here. The first call starts the worker.
	func prepared(root:Node3D,overlay:MeshInstance3D=null)->bool:
		if not _asked:
			_asked=true
			var layers:Array=[]
			for node:Node in [root]+root.find_children("*","Node3D",true,false):
				if not node.has_meta("cloud_layers"):continue
				for payload:Dictionary in node.get_meta("cloud_layers"):
					layers.append(payload)
					_deck.origins.append((node as Node3D).global_position)
			if layers.is_empty():return false
			# Better Clouds 1.x orders the banks between two overlay passes itself.
			# Only older overlays at priority 127 need the volume clearance check.
			var source:=overlay.material_override as ShaderMaterial if overlay!=null else null
			_deck.clear=source!=null and source.render_priority==Material.RENDER_PRIORITY_MAX and _deck.read(source)
			_job=WorkerThreadPool.add_task(_unpack.bind(layers),false,"cloudsdale clouds")
			return false
		if _job!=-1:
			if not WorkerThreadPool.is_task_completed(_job):return false
			WorkerThreadPool.wait_for_task_completion(_job)
			_job=-1
		return not ready_fields.is_empty()

	func _unpack(layers:Array)->void:
		var made:={}
		for index in layers.size():
			var payload:Dictionary=layers[index]
			var s:Array=payload.shape
			var size:=int(s[0])*int(s[1])
			var raw:=(payload.data as PackedByteArray).decompress(size*int(s[2]),FileAccess.COMPRESSION_DEFLATE)
			if raw.size()!=size*int(s[2]):continue
			if _deck.clear:_deck.clear=_deck.below(payload,raw,_deck.origins[index])
			# Replacement bank renderers can use the volume alone, without
			# the optional near-eye sample cache.
			if has_method(&"remember_near"):call(&"remember_near",payload,raw)
			var slices:Array[Image]=[]
			for i:int in int(s[2]):slices.append(Image.create_from_data(int(s[0]),int(s[1]),false,Image.FORMAT_R8,raw.slice(i*size,(i+1)*size)))
			# Each slice now owns its bytes. Release the full volume before
			# RenderingServer repacks it for upload.
			raw.clear()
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

	func attach(root:Node3D,world_sky:Node,clouds:Node)->bool:
		if not super(root,world_sky,clouds):return false
		_allow_deck=_deck.clear and front>=0 and fields.size()==_deck.origins.size()
		if _allow_deck:
			var check:=Deck.new()
			_allow_deck=check.read(material_source) and check.lift==_deck.lift and check.slope==_deck.slope
			if _allow_deck:
				# A rebound shader can have different defaults.
				check.origins=_deck.origins
				check.clear=true
				_deck=check
				_checked=material_source.shader
				_checked.changed.connect(_invalidate_deck)
		return true

	func _invalidate_deck()->void:
		_deck.release()
		_allow_deck=false

	func detach()->void:
		_invalidate_deck()
		if _checked!=null and _checked.changed.is_connected(_invalidate_deck):_checked.changed.disconnect(_invalidate_deck)
		_checked=null
		super()

	func sync(camera:Camera3D)->bool:
		if not is_instance_valid(camera) or not camera.is_inside_tree():
			hide()
			return true
		if not super(camera):
			_deck.release()
			return false
		if not _allow_deck:return true
		if not fields[front].visible or material_source.shader!=_checked or not _deck.matches(material_source):
			_deck.release()
			return true
		for i in anchors.size():
			if anchors[i].global_position!=_deck.origins[i]:
				_deck.release()
				return true
		_deck.update(material_source,camera,control.layers)
		return true

	func hide()->void:
		_deck.release()
		for drawn:Variant in fields:
			if is_instance_valid(drawn):drawn.visible=false

	func drop()->void:
		detach()
		if _job!=-1:WorkerThreadPool.wait_for_task_completion(_job)
		_job=-1
		_asked=false
		_deck=Deck.new()
		ready_fields.clear()
		if has_method(&"remember_near"):
			var samples:Variant=get(&"near_samples")
			if samples is Dictionary:samples.clear()

## What the banks will be drawn with: [mesh, shader, its shadow]. Empty without Better Clouds, with one
## this was not written for, and on a preset without volumetric clouds (its overlay is hidden then).
static func ahead(clouds:Node,shader_of:Callable,canvas:Array[Shader]=[])->Array[Array]:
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
			canvas.append(shader_of.call(little))
			canvas.append(shader_of.call(made.SMALL_HEAD+made.SMALL_SCENE+made.SMALL_DEEP))
		for text:String in codes:out.append([(overlay as MeshInstance3D).mesh,shader_of.call(text),GeometryInstance3D.SHADOW_CASTING_SETTING_OFF])
		break
	return out

## The bank shaders are generated from the active sky. Submit their real shader
## RIDs while the loading cover is still up. A hidden mesh only builds the
## material, and misses the specializations and both canvas pipelines.
static func prime_banks(rig: Node3D, city: Node) -> void:
	if city == null or not city.has_method(&"shader_of"): return
	var canvas: Array[Shader] = []
	var clouds:=city.get_node_or_null(MOD)
	var bank := ahead(clouds, city.shader_of, canvas)
	if bank.is_empty(): return
	# All three vertex shaders write POSITION from VERTEX.xy in clip space.
	# A tiny quad exercises the pipeline without shading a full-screen bank.
	var patch := QuadMesh.new()
	patch.size = Vector2(0.001, 0.001)
	for row: Array in bank:
		var material := ShaderMaterial.new()
		material.shader = row[1]
		var sample := MeshInstance3D.new()
		sample.mesh = patch
		sample.material_override = material
		sample.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sample.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		sample.position = Vector3(0., 0., -1.2)
		rig.add_child(sample)
	if canvas.is_empty(): return
	var atlas := SubViewport.new()
	# The sky overlay switches to a different canvas shader on
	# crossing cloud_base. Compile its actual HDR target here too.
	var half:=clouds.get(&"_half_shader") as Shader if clouds!=null else null
	if half!=null and clouds.get(&"half_clouds")==true:
		canvas.append(half)
	atlas.size = Vector2i(canvas.size()*2, 2)
	atlas.disable_3d = true
	atlas.use_hdr_2d = true
	atlas.transparent_bg = true
	atlas.gui_disable_input = true
	atlas.render_target_update_mode = SubViewport.UPDATE_ONCE
	rig.add_child(atlas)
	for i in canvas.size():
		var material := ShaderMaterial.new()
		material.shader = canvas[i]
		# Outside the cloud footprint, no volume or history is required.
		if canvas[i]!=half:material.set_shader_parameter(&"small_bounds", Vector4(8., 8., 9., 9.))
		var rect := ColorRect.new()
		rect.position = Vector2(2 * i, 0)
		rect.size = Vector2(2, 2)
		rect.material = material
		atlas.add_child(rect)

func open(owner_:Node3D,body:Node3D)->void:
	city=owner_
	scene=body
	process_priority=AFTER_CLOUDS
	banks=Banks.new()
	banks.shader_of=city.shader_of
	_light_lamps()
	_prepare_materials()
	_set_ranges()
	_shadow_asked=ResourceLoader.exists(SHADOW) and ResourceLoader.load_threaded_request(SHADOW,"PackedScene")==OK
	add_to_group(PLACE.GROUP)

func close()->void:
	set_process(false)
	remove_from_group(PLACE.GROUP)
	# Leaving mid-build discards the fallback. Stop tessellating before joining the worker.
	if _cancel_floor!=null:_cancel_floor.post()
	if banks!=null:banks.drop()
	banks=null
	_await_floor()
	_tiles.clear()
	if is_instance_valid(floor_):floor_.queue_free()
	floor_=null
	for mat:ShaderMaterial in _basins:mat.set_shader_parameter(&"day",1.)
	_basins.clear()
	for mat:Material in _glass:mat.render_priority=_glass[mat]
	_glass.clear()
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
		if _retry>0. or not banks.prepared(scene,(clouds.get("_overlays") as Dictionary)[sky]):return false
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
	return banks.sync(VIEW.camera(self))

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
		_cancel_floor=Semaphore.new()
		_task=WorkerThreadPool.add_task(_cast.bind(rows,_bulk(),_cancel_floor),true,"cloudsdale floor")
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
	_cancel_floor=null

## On a worker: the walked triangles, and under them the body of the cloud that carries the streets.
func _cast(rows:Array,bulk:Dictionary,cancel:Semaphore)->void:
	if not bulk.is_empty():rows.append([SHAPE.skin(bulk,BODY_STRIDE,BODY_DEPTH,cancel),false])
	_tiles=SHAPE.meshes(rows,SHAPE.TILE,cancel)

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
		# Match Horseville's street lights. Only Trim uses the Lamp_ names.
		# The quay and factory pendants keep their existing receivers.
		if light.name.begins_with("Lamp_"):light.light_cull_mask &= ~(1<<16)
		if not light.has_meta("night_energy"):light.set_meta("night_energy",light.light_energy)
		# The art gave these small lamps a short fade. A quality change must not stretch it to 45 m.
		light.set_meta("indoor_lamp_fade",true)
		light.add_to_group(LAMPS.GROUP)
	get_tree().call_group("sky_controller","_refresh_lamps")

func _prepare_materials()->void:
	var seen:={}
	for node:Node in scene.find_children("*","GeometryInstance3D",true,false):
		var mats:Array=[(node as GeometryInstance3D).material_override]
		if node is MeshInstance3D and (node as MeshInstance3D).mesh!=null:
			for i:int in (node as MeshInstance3D).mesh.get_surface_count():mats.append((node as MeshInstance3D).get_active_material(i))
		elif node is MultiMeshInstance3D:
			var batch:MultiMesh=(node as MultiMeshInstance3D).multimesh
			if batch!=null and batch.mesh!=null:
				for i:int in batch.mesh.get_surface_count():mats.append(batch.mesh.surface_get_material(i))
		for mat:Variant in mats:
			if not mat is Material or seen.has(mat):continue
			seen[mat]=true
			var priority:int=(mat as Material).render_priority
			if BEFORE_BANKS.has(priority):
				_glass[mat]=priority
				(mat as Material).render_priority=BEFORE_BANKS[priority]
			if mat is ShaderMaterial and (mat as ShaderMaterial).get_shader_parameter(&"day")!=null:_basins.append(mat)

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
	var fade:=RenderingServer.get_current_rendering_method()=="forward_plus"
	var art:Node3D=city.art()
	var trim:=art.get_node_or_null("TownArt/Trim")
	var roads:=art.get_node_or_null("TownArt/Roads")
	for node:Node in scene.find_children("*","GeometryInstance3D",true,false):
		var item:=node as GeometryInstance3D
		# Street batches repack as the eye moves. An initially empty batch
		# would otherwise fade from the city pivot, far below the stalls.
		if item.has_meta(&"street_batch"):continue
		# FarLandscape caps new nodes as soon as they enter the tree. An
		# otherwise unlimited piece still needs its own local range.
		var own:=float(item.get_meta(&"far_cap_own_end",item.visibility_range_end))
		if own>0.:
			# The lamps, pools, rails and roads have their own authored
			# distances. The old margins provided hysteresis.
			# Leave the global landscape cap and paired LODs alone.
			if fade and item.visibility_range_end<=450. and item.visibility_range_begin==0. and item.visibility_parent.is_empty() \
					and item.visibility_range_fade_mode==GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED \
					and ((trim!=null and trim.is_ancestor_of(item)) or (roads!=null and roads.is_ancestor_of(item))):
				var width:=clampf(item.visibility_range_end*.12,12.,28.)
				item.visibility_range_end_margin=maxf(item.visibility_range_end_margin,width)
				item.visibility_range_fade_mode=GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			continue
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
		if item.has_meta(&"far_cap_own_end"):
			item.set_meta(&"far_cap_own_end",end)
		if item.visibility_range_end>0. and item.visibility_range_end<=end:continue
		item.visibility_range_end=end
		item.visibility_range_end_margin=end*.06
		if fade and item.visibility_range_begin==0. and item.visibility_parent.is_empty():
			var centre:=item.global_basis*box.get_center()
			# Some factory parts share the city origin. A self fade at
			# that pivot would hide the part even when next to it.
			var width:=clampf(end*.12,8.,24.)
			if centre.length()<width*.5:
				item.visibility_range_end_margin=maxf(item.visibility_range_end_margin,width)
				item.visibility_range_fade_mode=GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF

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
	var members := {}
	for block: MeshInstance3D in made.get_children():
		if not block.has_meta(&"room_bits"): continue
		var homes: Dictionary = block.get_meta(&"room_bits")
		for path: String in homes:
			if not members.has(path): members[path] = []
			members[path].append([block, homes[path]])
	for path: String in members:
		var body := art.get_node(path) as MeshInstance3D
		var update := _furnish_shadow.bind(members[path])
		body.set_meta(&"room_shadow", update)
		if body.get_meta(&"uses_room_furniture", false): update.call(true)


## Each affected block already casts the town's shadow. One bit moves
## only this house's original furnishings below its floor, even when two
## different homes in the block are open. The old art is the default.
func _furnish_shadow(on: bool, members: Array) -> void:
	for pair: Array in members:
		if not is_instance_valid(pair[0]): continue
		var block: MeshInstance3D = pair[0]
		var flag: int = pair[1]
		var before: int = block.get_meta(&"room_mask", 0)
		var after := before | flag if on else before & ~flag
		if before == after: continue
		block.set_meta(&"room_mask", after)
		block.set_instance_shader_parameter(&"room_mask", after)
