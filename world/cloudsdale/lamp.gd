extends "res://world/props/lamps/lamp.gd"
## One lamp in a home of Cloudsdale. The art drew it and gave it its light. The hand switch is the one
## every lamp has (world/props/lamps/lamp_switch.gd). In the evening the household lights it and puts
## it out before bed (world/life/house_lamps.gd). The lamps of a home are drawn as one piece, so they
## burn together, and the windows shine with them.
## What the drawn glow and glass show at night, and what is left of it with the lamps out.
const DARK:=[
	["COLOR.rgb*vec3(3.3,2.55,1.7)","COLOR.rgb*vec3(.024,.023,.022)"],
	["vec3(.31,.215,.11)","vec3(.01,.014,.018)"],
]
## The drawn glass this near to a light belongs to it.
const GLASS:=.36
const ROOMS:=preload("res://world/cloudsdale/rooms.gd")
const GLOW:=preload("res://world/cloudsdale/glow.gd")
## A lamp this far over the floor hangs above everypony's head, like the hanging lamps of the houses.
const OVERHEAD:=1.7
var family:Family

class Family extends RefCounted:
	var lamps:Array[Node3D]=[]
	## [mesh, surface, the material with the lamps out, the one with the lamps on or null for the art's own]
	var drawn:Array[Array]=[]
	func show(on:bool)->void:
		for lamp:Node3D in lamps:
			lamp.lit=on
			if is_instance_valid(lamp.light):lamp.light.visible=on
		for row:Array in drawn:
			if is_instance_valid(row[0]):(row[0] as MeshInstance3D).set_surface_override_material(row[1],row[3] if on else row[2])

func set_lit(value:bool)->void:
	family.show(value)

func set_household(value:bool)->void:
	family.show(value)

## The code of a lamp's material without the evening in it. The same code for a material this was not written for.
static func _dark(code:String)->String:
	for pair:Array in DARK:code=code.replace(pair[0],pair[1])
	return code

## What the lamps up here are drawn with when they are out: [mesh, shader, its shadow]. One home has all
## of it. Empty until its lamps stand in the world.
static func ahead(scene:Node,rows:Dictionary,shader_of:Callable)->Array[Array]:
	var out:Array[Array]=[]
	for row:Dictionary in rows.values():
		var site:=scene.get_node_or_null(str(row.get("node","")))
		if site==null or not site.has_node("Lights") or not site.has_node("Panes"):continue
		for key:String in ["Lights","Panes"]:
			var part:=site.get_node(key) as MeshInstance3D
			if part==null or part.mesh==null:continue
			for i:int in part.mesh.get_surface_count():
				var source:=part.get_active_material(i) as ShaderMaterial
				if source==null or source.shader==null:continue
				var dark:=_dark(source.shader.code)
				if dark!=source.shader.code:out.append([part.mesh,shader_of.call(dark),part.cast_shadow])
		if not out.is_empty():
			out.append_array(_ahead_rooms(site,shader_of))
			break
	return out

## The same for the rooms: the house with her paper in it, and the lights without the art's table lamp.
static func _ahead_rooms(site:Node,shader_of:Callable)->Array[Array]:
	var out:Array[Array]=[]
	var code:=ROOMS.code_of(site)
	if code=="":return out
	var body:=ROOMS.body_of(site)
	out.append([body.mesh,shader_of.call(code),body.cast_shadow])
	var glow:=site.get_node("Lights") as MeshInstance3D
	var source:=glow.get_active_material(0) as ShaderMaterial if glow.mesh!=null else null
	if source!=null and source.shader!=null and not source.shader.code.contains("void vertex("):
		for text:String in [source.shader.code,_dark(source.shader.code)]:out.append([glow.mesh,shader_of.call(text.replace("void fragment(){",SHUT)),glow.cast_shadow])
	out.append([ROOMS.KIT.models.sofa.body,ROOMS.PAINT.BASE.shader,GeometryInstance3D.SHADOW_CASTING_SETTING_ON])
	return out

## A lamp the household does without: [least corner, most corner] around its drawn glow.
const SHUT:="""uniform vec3 shut_low;
uniform vec3 shut_high;
void vertex(){
 if(all(greaterThanEqual(VERTEX,shut_low)) && all(lessThanEqual(VERTEX,shut_high)))VERTEX=shut_low-vec3(0.,3.,0.);
}
void fragment(){"""

static func _without(source:ShaderMaterial,shut:Array,shared:Dictionary,shader_of:Callable)->ShaderMaterial:
	if source==null or source.shader==null or source.shader.code.contains("void vertex(") or source.shader.code.count("void fragment(){")!=1:return null
	var key:=[source,shut]
	if not shared.has(key):
		var out:=source.duplicate() as ShaderMaterial
		out.shader=shader_of.call(source.shader.code.replace("void fragment(){",SHUT))
		out.set_shader_parameter("shut_low",Vector3(shut[0][0],shut[0][1],shut[0][2]))
		out.set_shader_parameter("shut_high",Vector3(shut[1][0],shut[1][1],shut[1][2]))
		shared[key]=out
	return shared[key]

## All lamps of a home. `shared` keeps what homes of one design have in common while the city stands.
## `shut` names the art's table lamp when the household has brought its own (rooms.gd).
static func hang(home:Node3D,site:Node3D,shared:Dictionary,shader_of:Callable,shut:Array=[])->Family:
	var set_:=Family.new()
	var glow:=site.get_node_or_null("Lights") as MeshInstance3D
	for part:MeshInstance3D in [glow,site.get_node_or_null("Panes") as MeshInstance3D]:
		if part==null or part.mesh==null:continue
		for i:int in part.mesh.get_surface_count():
			var twin:=_twin(part.get_active_material(i),shared,shader_of)
			if twin==null:continue
			var bright:ShaderMaterial=null if shut.is_empty() or part!=glow else _without(part.get_active_material(i) as ShaderMaterial,shut,shared,shader_of)
			if bright!=null:twin=_without(twin,shut,shared,shader_of)
			set_.drawn.append([part,i,twin,bright])
	var own:=load("res://world/cloudsdale/lamp.gd") as GDScript
	for node:Node in site.get_children():
		if not node is OmniLight3D or not str(node.name).begins_with("Lamp"):continue
		if not shut.is_empty() and AABB(Vector3(shut[0][0],shut[0][1],shut[0][2]),Vector3(shut[1][0]-shut[0][0],shut[1][1]-shut[0][1],shut[1][2]-shut[0][2])).has_point((node as Node3D).position):
			(node as OmniLight3D).visible=false
			continue
		var lamp:Node3D=own.new()
		lamp.name="Home"+str(node.name)
		lamp.transform=home.transform.affine_inverse()*Transform3D(Basis.IDENTITY,(node as Node3D).position)
		lamp.family=set_
		lamp.light=node
		var body:=StaticBody3D.new()
		body.name="LampSolid"
		body.collision_layer=1
		body.collision_mask=0
		if lamp.position.y-float(home.get("floor_y"))>OVERHEAD:body.set_meta("navigation_ceiling",true)
		body.set_meta("physical_lamp",lamp)
		var shape:=CollisionShape3D.new()
		shape.name="LampSurface"
		shape.shape=_surface(glow,(node as Node3D).position,shared)
		body.add_child(shape)
		lamp.add_child(body)
		if shape.shape is ConcavePolygonShape3D:
			var glass:=[shape.shape,"glow"]
			if not shared.has(glass):shared[glass]=GLOW.solid((shape.shape as ConcavePolygonShape3D).get_faces())
			lamp.add_child(GLOW.twin(shared[glass]))
		lamp.collider=body
		lamp.set_meta("lamp_touch_center",Vector3.ZERO)
		lamp.add_to_group("physical_lamps")
		lamp.add_to_group("household_lamps")
		home.add_child(lamp)
		set_.lamps.append(lamp)
	set_.show(false)
	return set_

## The same material without the evening in it. Null for a material this was not written for.
static func _twin(source:Material,shared:Dictionary,shader_of:Callable)->ShaderMaterial:
	if not source is ShaderMaterial or (source as ShaderMaterial).shader==null:return null
	if shared.has(source):return shared[source]
	var code:=(source as ShaderMaterial).shader.code
	var dark:=_dark(code)
	var twin:ShaderMaterial
	if dark!=code:
		twin=source.duplicate() as ShaderMaterial
		twin.shader=shader_of.call(dark)
	shared[source]=twin
	return twin

## The glass itself is what a hand touches.
static func _surface(glow:MeshInstance3D,at:Vector3,shared:Dictionary)->Shape3D:
	var key:=[glow.mesh if glow!=null else null,at.snapped(Vector3.ONE*.01)]
	if shared.has(key):return shared[key]
	var own:=PackedVector3Array()
	if glow!=null and glow.mesh!=null:
		if not shared.has(glow.mesh):shared[glow.mesh]=glow.mesh.get_faces()
		var all:PackedVector3Array=shared[glow.mesh]
		for i:int in range(0,all.size()-2,3):
			if ((all[i]+all[i+1]+all[i+2])/3.).distance_squared_to(at)>GLASS*GLASS:continue
			for k:int in 3:own.append(all[i+k]-at)
	var shape:Shape3D
	if own.size()<12:
		shape=BoxShape3D.new()
		(shape as BoxShape3D).size=Vector3(.2,.24,.2)
	else:
		shape=ConcavePolygonShape3D.new()
		(shape as ConcavePolygonShape3D).backface_collision=true
		(shape as ConcavePolygonShape3D).set_faces(own)
	shared[key]=shape
	return shape
