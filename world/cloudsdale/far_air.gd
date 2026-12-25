extends Node3D
## The soft cloud of Cloudsdale from far away: the same cloud as in its streets (vapour.gd), from every second sample of the
## same volume, marched only inside the box it stands in. Hangs on the distant view of the city (world/zone_proxies.gd) and
## goes with it. Where volumetric clouds are off, the plain skin of the distant view stays.
## tools/cloudsdale/bake_far_air.gd writes far_air.scn: this node with the volume in its meta "cloud_layers".
const VIEW:=preload("res://world/player_view.gd")
const SHAPE:=preload("res://world/cloudsdale/cloud_shape.gd")
const MOD:="/root/Mods/better_clouds"
## After the clouds of the sky were set for this frame.
const AFTER_CLOUDS:=1001
## Its own weather moves slowly: a new look at the sky every this many frames.
const EVERY:=4
## From here on, metres, the steps through the cloud grow with the distance. A pixel does too.
const FINE:=600.
const LONGEST:=3.

class Air extends "res://world/cloudsdale/sky.gd".Banks:
	## Not a quad over the whole view but the box: the far sides of it, so that it also works from inside.
	func bank_code()->String:
		var code:=super.bank_code()
		var from:=code.find("void vertex() {",code.find("global uniform vec4 bc_refl;"))
		var to:=code.find("void fragment() {",from)
		if from<0 or to<0:return code
		code=code.left(from)+"""void vertex() {
	POSITION=PROJECTION_MATRIX*VIEW_MATRIX*MODEL_MATRIX*vec4(VERTEX,1.);
	POSITION.z=.5*POSITION.w;
	if (bc_refl.x>0. && abs(CAMERA_POSITION_WORLD.y-bc_refl.z)<.01)POSITION=vec4(2.,2.,2.,1.);
}
"""+code.substr(to)
		var modes:=code.find("cull_disabled",code.find("render_mode"))
		return code.left(modes)+"cull_front"+code.substr(modes+"cull_disabled".length())
	## No small picture: from this far the city is a small part of the view.
	func _make_small()->void:pass

var _air:Air
## The plain skin of the distant view. A big city has it in several pieces.
var _skins:Array[MeshInstance3D]=[]
var _box:=AABB()
var _pause:=0.
var _count:=0

func _ready()->void:
	process_priority=AFTER_CLOUDS
	var layer:Dictionary=(get_meta("cloud_layers") as Array)[0]
	var s:Array=layer.shape
	var a:=SHAPE.spot_of(layer,-.5*Vector3.ONE)
	_box=AABB(Vector3(layer.origin[0],layer.origin[1],layer.origin[2])+a,SHAPE.spot_of(layer,Vector3(s[0],s[1],s[2])-.5*Vector3.ONE)-a)
	for item:Node in get_parent().find_children("*","MeshInstance3D",true,false):
		var paint:=(item as MeshInstance3D).mesh.surface_get_material(0) as ShaderMaterial
		if paint!=null and paint.shader!=null and paint.shader.resource_path.ends_with("/cloudominium/cloud.gdshader"):_skins.append(item)
	visibility_changed.connect(_seen)
	_seen()

func _exit_tree()->void:
	if _air!=null:_air.drop()
	_air=null

func _seen()->void:
	set_process(is_visible_in_tree())
	_count=0
	if _air!=null and not is_visible_in_tree():_air.hide()

func _process(delta:float)->void:
	_count-=1
	if _count>0:return
	_count=EVERY
	var drawn:=_draw(delta*EVERY)
	for skin:MeshInstance3D in _skins:
		if skin.visible==drawn:skin.visible=not drawn

func _draw(delta:float)->bool:
	var clouds:=get_node_or_null(MOD)
	var sky:=_sky(clouds)
	var quality:=get_node_or_null(^"/root/Quality")
	if sky==null or (quality!=null and not bool(quality.get_value("cloud_banks",true))):
		if _air!=null:_air.detach()
		return false
	if _air==null:
		_air=Air.new()
		_air.shader_of=_shader
	if _air.fields.is_empty() or _air.sky!=sky:
		_pause-=delta
		if _pause>0. or not _air.prepared(self):return false
		if not _air.attach(self,sky,clouds):
			_pause=30.
			return false
		_dress(_air.fields[0])
	if sky.process_mode==Node.PROCESS_MODE_DISABLED:
		_air.hide()
		return true
	var camera:=VIEW.camera(self)
	if camera==null or not camera.is_inside_tree():return true
	var steps:=clampf(camera.global_position.distance_to(global_transform*_box.get_center())/FINE,1.,LONGEST)
	(_air.fields[0].material_override as ShaderMaterial).set_shader_parameter(&"layer_step",snappedf(steps,.05))
	return _air.sync(camera)

func _dress(drawn:MeshInstance3D)->void:
	var box:=BoxMesh.new()
	box.size=_box.size
	drawn.mesh=box
	drawn.custom_aabb=AABB()
	drawn.extra_cull_margin=0.
	drawn.position=global_position+_box.get_center()

func _shader(code:String)->Shader:
	var made:=Shader.new()
	made.code=code
	return made

func _sky(clouds:Node)->Node:
	if clouds==null or clouds.is_queued_for_deletion() or not clouds.is_inside_tree():return null
	var overlays:Variant=clouds.get("_overlays")
	if not overlays is Dictionary:return null
	for sky:Node in get_tree().get_nodes_in_group("sky_controller"):
		if overlays.has(sky) and is_instance_valid(overlays[sky]) and overlays[sky].visible:return sky
	return null
