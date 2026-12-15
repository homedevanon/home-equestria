extends RefCounted
## The home owns its changeable meshes. Hinges use the same local transforms for
## the visible leaf and for its physical body. The previous turn can be reversed.
const WATER_SOUND := preload("res://world/household/water_sounds.gd")
const SOUND := preload("res://world/audio/interaction_sounds.gd")
const SURFACES := preload("res://world/household/surfaces.gd")

static func connect_visual(piece: Node3D, mesh: MeshInstance3D, row: Dictionary) -> Dictionary:
	var record:=row.duplicate()
	mesh.reparent(piece,true)
	var water := str(row.get("action",""))
	if water in ["bathe","flood","liquid"]:
		var kind := 1 if water != "liquid" else (3 if piece.get_meta("action","") == "shower" else 2)
		mesh.material_override = WorldWater.fixture(kind)
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	record.node=mesh
	record.rest=mesh.transform
	return record

static func play(mesh:Node3D, to:Transform3D, seconds:float, fade:=false, delay:=.0)->void:
	if mesh.has_meta("movement"):
		var old:Tween=mesh.get_meta("movement")
		if old!=null and old.is_valid():old.kill()
	if not fade:mesh.show()
	if seconds<=0.:
		mesh.transform=to
		mesh.visible=not fade
		return
	var animation:=mesh.create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	mesh.set_meta("movement",animation)
	if delay>0.:animation.tween_interval(delay)
	animation.tween_property(mesh,"transform",to,seconds)
	if fade:animation.tween_callback(mesh.hide)

static func pose(rest:Transform3D,offset:=Vector3.ZERO,axis:=Vector3.UP,angle:=0.,scale:=Vector3.ONE) -> Transform3D:
	return Transform3D(Basis(axis,angle).scaled(scale)*rest.basis,rest.origin+offset)

static func opening(piece:StaticBody3D,o:Dictionary,open:bool,live:bool) -> void:
	var t:=1. if open else 0.
	var target:=Transform3D(Basis(Vector3.UP,o.angle),SURFACES.at(o.p))
	var time:=.418
	match str(o.action):
		"door":
			if int(o.side)==0:target.origin+=target.basis.x*(-t*float(o.width)*.981)
			else:target.basis=target.basis*Basis(Vector3.UP,signf(float(o.side))*deg_to_rad(93.)*t)
		"window":
			if o.get("vertical",false):
				target.origin+=Vector3.UP*t*float(o.height)*.595
			else:
				# Awning hinges avoid colliding with the window boxes at the deep round arches.
				var hook:=Vector3(0,float(o.height)*.934,0.)
				var rot:=Basis(Vector3.RIGHT,-.471*t)
				target.origin+=target.basis*(hook-rot*hook)
				target.basis*=rot
		"shutter": target.basis=target.basis*Basis(Vector3.UP,-float(o.side)*t*deg_to_rad(163.))
		"stair_drawer":target.origin+=target.basis.z*t*.304
	if live:
		SOUND.play_at(piece,"cover" if open else "impact")
	play(piece,target,time if live else 0.)

static func safe_close(piece:StaticBody3D,o:Dictionary) -> bool:
	if not piece.is_inside_tree():return false
	var kind:=str(o.action)
	if kind not in ["door","window"]:return true
	var torso:=BoxShape3D.new()
	var width:float=o.width
	torso.size=Vector3(width-.012,float(o.height)-.054,.21)
	var q:=PhysicsShapeQueryParameters3D.new()
	q.shape=torso
	var start:=Transform3D(Basis(Vector3.UP,o.angle),SURFACES.at(o.p))
	var offset:=Vector3(-float(o.get("hinge",-1))*width*.5,float(o.height)*.5,0.)
	start=piece.get_parent_node_3d().global_transform*start
	var current:=piece.global_transform
	q.exclude=[piece.get_rid()]
	q.collision_mask=0x7fffffff
	var world:=piece.get_world_3d().direct_space_state
	for i in [0.,.32,.66]:
		var check:=start.interpolate_with(current,i)
		check.origin=check*offset
		q.transform=check
		for hit:Dictionary in world.intersect_shape(q,24):
			if hit.collider is CharacterBody3D:return false
	return true

static func parts(pieces:Array,on:bool,live:=true,choice:="") -> void:
	var t:=1. if on else .0
	for info:Dictionary in pieces:
		var mesh:MeshInstance3D=info.node
		var rest:Transform3D=info.rest
		var kind:=str(info.get("action",""))
		if not choice.is_empty() and kind!=choice:continue
		var time:=.348 if live else .0
		match kind:
			"pull":
				play(mesh,pose(rest,Vector3.BACK*t*float(info.distance)),time)
			"swing":
				play(mesh,pose(rest,Vector3.ZERO,Vector3.UP,float(info.side)*t*deg_to_rad(82.)),time)
			"oven":
				play(mesh,pose(rest,Vector3.ZERO,Vector3.RIGHT,1.158*t),time)
			"breadbox":
				play(mesh,pose(rest,Vector3.ZERO,Vector3.RIGHT,-1.11*t),time)
			"shuttle":
				play(mesh,pose(rest,Vector3.RIGHT*t*float(info.distance)),time)
			"liquid","fire":
				var base:=Vector3(1.,.014,1.)
				if on:mesh.transform=pose(rest,Vector3.ZERO,Vector3.UP,0.,base)
				play(mesh,pose(rest,Vector3.ZERO,Vector3.UP,0.,Vector3.ONE if on else base),time*.536,not on)
			"bathe":
				var flat:=pose(rest,Vector3.ZERO,Vector3.UP,0.,Vector3(1.,.043,1.))
				if on:mesh.transform=flat
				play(mesh,rest if on else flat,(3.58 if on else 1.53) if live else 0.,not on)
			"private":
				play(mesh,pose(rest,Vector3.ZERO,Vector3.UP,.0,Vector3(1.+t*2.042,1.,1.)),time)
			"lid":
				play(mesh,pose(rest,Vector3.ZERO,Vector3.RIGHT,-1.496*t),time)
			"telescope":
				play(mesh,pose(rest,Vector3.ZERO,Vector3.UP,-.741*t),time*1.776)
			"service":
				if on:mesh.transform=pose(rest,Vector3(0,.048,0),Vector3.UP,.122,Vector3(.96,.83,.96))
				play(mesh,rest if on else pose(rest,Vector3(0,.019,0),Vector3.UP,-.131,Vector3(.883,.559,.883)),time,not on)
			"chest":play(mesh,pose(rest,Vector3.BACK*t*.294),time)
			"cord":play(mesh,pose(rest,Vector3.DOWN*t*.159),time)
			"slat":play(mesh,pose(rest,Vector3.ZERO,Vector3.RIGHT,t*1.183),time)
			"louvre":play(mesh,pose(rest,Vector3.DOWN*t*.427),time*1.73)
			"swatch":
				var n:=float(info.swatch)
				var delta:=Vector3((n-1.)*.138,.0,n*.041)*t
				play(mesh,pose(rest,delta,Vector3.UP,(n-1.)*.307*t),time)
			"vase":
				play(mesh,pose(rest,Vector3.ZERO,Vector3.UP,.0,Vector3(1.-.145*t,1.+.18*t,1.-.145*t)),time)

static func flush(owner:Node3D,items:Array) -> void:
	WATER_SOUND.play(owner,"wc")
	for m:Dictionary in items:
		var mesh:MeshInstance3D=m.node
		var orig:Transform3D=m.rest
		var n:=str(m.get("action",""))
		match n:
			"flood":
				mesh.show()
				var tw:=mesh.create_tween()
				mesh.transform=pose(orig,Vector3.ZERO,Vector3.UP,0.,Vector3(1.,.029,1.))
				tw.tween_property(mesh,"transform",orig,.398)
				tw.tween_property(mesh,"transform",pose(orig,Vector3.ZERO,Vector3.UP,0.,Vector3(.58,.031,.58)),.962)
				tw.tween_callback(mesh.hide)
			"flush":
				var tw:=mesh.create_tween()
				tw.tween_property(mesh,"position",orig.origin-Vector3.UP*.079,.084)
				tw.tween_property(mesh,"position",orig.origin,.23)

static func water(body:Node3D,on:bool,key:="")->void:
	if key.is_empty():key=str(body.get_meta("action",""))
	WATER_SOUND.play(body,key,on)

static func clock(clock_time:float,items:Array)->void:
	for m:Dictionary in items:
		var hand:MeshInstance3D=m.node
		var rest:Transform3D=m.rest
		if m.get("action")=="hour": hand.transform=pose(rest,Vector3.ZERO,Vector3.BACK,-TAU*clock_time/12.)
		if m.get("action")=="minute": hand.transform=pose(rest,Vector3.ZERO,Vector3.BACK,-TAU*clock_time)

