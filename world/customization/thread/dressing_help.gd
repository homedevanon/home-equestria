extends Node
## Help with clothes, both ways. Anon's own hand takes a piece off a pony
## or puts her own piece back on. A pony who agrees helps him into or out
## of a garment. Nothing is created: her pieces stay hers (pony_wardrobe.gd
## taken_off), his move through the same rail transaction as his own hands.
## Desktop: hold Shift+E on the piece. VR: hold the trigger, grip and pull.
## Letting go early, walking off or a change of mind leaves clothes as they were.
const WARDROBE:=preload("res://world/characters/accessories/pony_wardrobe.gd")
const FITTED:=preload("res://world/characters/accessories/pony_fitted_accessories.gd")
const PIECE:=preload("res://world/customization/thread/piece.gd")
const RAIL:=preload("res://world/customization/thread/wardrobe.gd")
const REQUEST:=preload("res://world/customization/thread/dressing_request.gd")
const FIX:=preload("res://world/companions/fixtures.gd")
const DISPLAY:=preload("res://world/shop/shop_item_visual.gd")
const PARCEL:=preload("res://world/customization/thread/parcel.tscn")
const MAGIC:=preload("res://world/characters/magic/unicorn_magic.gd")
const OWNER:=preload("res://player/desktop_action_owner.gd")
const SFX:=preload("res://world/audio/interaction_sounds.gd")
const GROUP:=&"dressing_help"
const KEY:="dressing_help"
const LOOK:=1.72        # eye to the piece, desktop
const AIM:=.17          # how far from the middle of a piece the view may point
const PALM:=.17         # tracked hand to the piece
const PULL:=.15         # a tracked hand has to carry it this far
const REACHED:=.3       # desktop: seconds until the hand is on the piece
const MOVED:=1.15       # and until it is on, or folded on her back
const LIFT:=1.4         # a pony carries his garment for this long
const WALK:=9.          # and may take this long to step up to him
const WATCHED:=9.       # other eyes nearer than this make it a public place
const LEAVE:=60.        # a spoken yes about one piece lasts this long
## Socks are private wear, as are Anon's own shirt and trousers.
const PRIVATE:=["shirt","trousers"]
const BONES:={"neck":"pony_neck1","head":"pony_head","eyes":"pony_head"}
## Where a piece sits while none is worn to measure (bone space, adult mare).
const USUAL:={"neck":Vector3(0.,.02,.03),"head":Vector3(0.,.2,.03),"eyes":Vector3(0.,.08,.14)}
const BLOCKING:=["bathing_owner","spa_client","express_passenger","player_rider","balloon_passenger","cuddle_active","company_wash","company_scrub","spa_care"]
static var _middles:={}
var game:Node
var feed:Node
var inventory:Node:
	get:return game.get("inventory") if is_instance_valid(game) else null
var _hand:={}           # Anon's hand on her piece
var _help:={}           # a pony helping Anon
var _leave:={}          # id -> {kind,on,until}


func setup(host:Node,gifts:Node)->void:
	game=host
	feed=gifts
	for group:StringName in [GROUP,&"grab_providers",&"interaction_hint_sources"]:add_to_group(group)


func _clock()->float:return Time.get_ticks_msec()*.001


func _closet()->Node:
	return get_tree().get_first_node_in_group("pony_wardrobe") if is_inside_tree() else null


func _bonds()->Node:
	var context:Variant=game.get("world_context")
	return context.get("player_bonds") if is_instance_valid(context) else null


## Anon with free hands and no menu, page, saddle or flight in the way.
func _open()->bool:
	var ui:=inventory
	if not is_instance_valid(ui) or not is_inside_tree() or not is_instance_valid(_closet()):return false
	if not is_instance_valid(ui.get("camera")) or not ui.camera.is_inside_tree() or not is_instance_valid(ui.get("player_body")):return false
	if ui.has_method("_pony") and ui._pony() or feed._busy(ui):return false
	if game.get("world_context")==null or game.world_context.get("_read_only")==true:return false
	return ui.player_body.get("flying")!=true and not ui.player_body.get_meta("knocked_down",false)


func _her(pony:Node)->String:
	var identity:Variant=pony.get("identity")
	return "his" if is_instance_valid(identity) and identity.get("stallion")==true else "her"


static func piece_name(kind:String)->String:
	return str(WARDROBE.WORN_NAMES.get(kind,kind)).trim_prefix("a ").trim_prefix("an ")


# ---- her pieces -----------------------------------------------------------

## What she has on now, and what of hers would go in an empty place. Both
## come from the wardrobe: gifts, her own usual wear and today's weather.
func pieces(pony:Node3D,id:String)->Array:
	var rows:=[]
	var closet:=_closet()
	if closet==null or id.is_empty():return rows
	var used:=[]
	for kind:String in pony.get_meta("wardrobe",{}):
		if kind not in WARDROBE.KINDS or pony.find_child("Wear_"+kind+"*",true,false)==null:continue
		used.append(FITTED.slot(kind))
		rows.append({"kind":kind,"on":false,"slot":FITTED.slot(kind)})
	var off:Array=closet.taken_off().get(id,[])
	if off.is_empty():return rows
	for kind:String in _owned(closet,id):
		if kind in off and FITTED.slot(kind) not in used and WARDROBE.has_fit(pony,kind):
			rows.append({"kind":kind,"on":true,"slot":FITTED.slot(kind)})
	return rows


## Her whole choice for today, as if nothing had been taken off.
func _owned(closet:Node,id:String)->Dictionary:
	var state:Dictionary=closet.taken_off()
	var held:Array=state.get(id,[])
	state.erase(id)
	var all:Dictionary=closet.wanted(id,closet._season())
	if not held.is_empty():state[id]=held
	return all


## The points a hand can go to. A pair of socks can be taken by any leg.
func _points(pony:Node3D,kind:String)->Array[Vector3]:
	var out:Array[Vector3]=[]
	var slot:=FITTED.slot(kind)
	if slot=="legs":
		var hoof:Variant=pony.get("hoof_hold")
		var profile:Variant=pony.get("profile")
		if hoof==null or not hoof.has_method("globals") or profile==null:return out
		var frames:Array=hoof.globals()
		for leg:Dictionary in profile.legs:
			if int(leg.middle)<frames.size():out.append(frames[leg.middle].origin)
		return out
	var rig:Skeleton3D=pony.get("skeleton")
	if not is_instance_valid(rig) or not BONES.has(slot):return out
	var bone:=rig.find_bone(BONES[slot])
	if bone<0:return out
	var key:=FITTED.canonical_kind(kind)+"|"+str(rig.get_bone_count())
	if not _middles.has(key):
		var worn:=pony.find_child("Wear_"+kind+"*",true,false) as MeshInstance3D
		var middle:=_middle(rig,worn,bone) if worn!=null else Vector3.INF
		if middle.is_finite():_middles[key]=middle
	out.append(rig.global_transform*rig.get_bone_global_pose(bone)*Vector3(_middles.get(key,USUAL[slot])))
	return out


## Middle of a skinned piece in its bone's own space. Measured once.
static func _middle(rig:Skeleton3D,worn:MeshInstance3D,bone:int)->Vector3:
	if worn.mesh==null or worn.skin==null:return Vector3.INF
	var frames:Array[Transform3D]=[]
	for i in worn.skin.get_bind_count():
		var at:=worn.skin.get_bind_bone(i)
		if at<0:at=rig.find_bone(worn.skin.get_bind_name(i))
		if at<0:return Vector3.INF
		frames.append(rig.get_bone_global_pose(at)*worn.skin.get_bind_pose(i))
	var box:=AABB()
	var count:=0
	for surface in worn.mesh.get_surface_count():
		var data:=worn.mesh.surface_get_arrays(surface)
		if data[Mesh.ARRAY_BONES]==null or data[Mesh.ARRAY_WEIGHTS]==null:return Vector3.INF
		var points:PackedVector3Array=data[Mesh.ARRAY_VERTEX]
		var bones:Array=Array(data[Mesh.ARRAY_BONES])
		var weights:Array=Array(data[Mesh.ARRAY_WEIGHTS])
		var each:=bones.size()/maxi(1,points.size())
		for i in range(0,points.size(),maxi(1,points.size()/90)):
			var p:=Vector3.ZERO
			for k in each:
				if float(weights[i*each+k])>0. and int(bones[i*each+k])<frames.size():p+=frames[bones[i*each+k]]*points[i]*float(weights[i*each+k])
			box=AABB(p,Vector3.ZERO) if count==0 else box.expand(p)
			count+=1
	return rig.get_bone_global_pose(bone).affine_inverse()*box.get_center() if count>0 else Vector3.INF


## Folded on her back: where a piece rests while it changes hands.
func _back(pony:Node3D)->Vector3:
	var rig:Skeleton3D=pony.get("skeleton")
	var size:=clampf(float(pony.get("body_scale")) if pony.get("body_scale")!=null else 1.,.4,2.)
	if is_instance_valid(rig) and rig.find_bone("pony_neck1")>=0 and rig.find_bone("pony_hips")>=0:
		var a:=rig.global_transform*rig.get_bone_global_pose(rig.find_bone("pony_neck1")).origin
		var b:=rig.global_transform*rig.get_bone_global_pose(rig.find_bone("pony_hips")).origin
		return a.lerp(b,.5)+Vector3.UP*.13*size
	return pony.global_position+Vector3.UP*.8*size


# ---- consent and privacy --------------------------------------------------

## A pony whose body another activity owns is never undressed under it.
func _free(pony:Node3D,id:String)->bool:
	if not is_instance_valid(pony) or not pony.is_inside_tree() or not pony.is_visible_in_tree():return false
	if pony.get("sleeping")==true or pony.get("_held")==true:return false
	for block:String in BLOCKING:
		if pony.has_meta(block):return false
	var affection:Node=pony.get_node_or_null("Affection")
	if affection!=null and affection.get("kind") is String and affection.kind!="":return false
	var flight:Variant=pony.get("flight")
	if is_instance_valid(flight) and flight.get("active")==true:return false
	var service:Variant=game.get("companions")
	return not (is_instance_valid(service) and service.has_method("interrupted") and service.interrupted(id,pony))


## Another awake pony with a clear view. A closed room or a corner is private.
func watched(pony:Node3D)->bool:
	var here:Vector3=inventory.camera.global_position
	for other:Variant in game.get("mares"):
		if not is_instance_valid(other) or other==pony or not other.is_inside_tree() or not other.is_visible_in_tree() or other.get("sleeping")==true:continue
		if other.global_position.distance_squared_to(here)>WATCHED*WATCHED:continue
		var eyes:Vector3=other.listen_point() if other.has_method("listen_point") else other.global_position+Vector3.UP
		var ray:=PhysicsRayQueryParameters3D.create(eyes,here,1)
		ray.exclude=[other,pony,inventory.player_body].filter(func(n:Variant)->bool:return n is CollisionObject3D).map(func(n:CollisionObject3D)->RID:return n.get_rid())
		if pony.get_world_3d().direct_space_state.intersect_ray(ray).is_empty():return true
	return false


## "" when she lets him. Her words about this one piece count, else the same
## standing as a hug. Neither lets him strip her socks in front of others.
func refusal(pony:Node3D,id:String,kind:String,on:bool)->String:
	var bonds:=_bonds()
	if not is_instance_valid(bonds) or id.is_empty() or bonds.get("adults").get(id,false)!=true:return "unavailable"
	if not _free(pony,id):return "busy"
	var said:Dictionary=_leave.get(id,{})
	var agreed:bool=not said.is_empty() and said.kind==kind and said.on==on and _clock()<said.until
	if not agreed and not bonds.welcomes(id,"hug"):return "space"
	if not agreed and not feed._willing(pony,id):return "space"
	if kind in WARDROBE.SOCK_KINDS and not on and watched(pony):return "watched"
	return ""


func _refuse(pony:Node3D,why:String,kind:String)->void:
	var name:String=feed._name_of(pony)
	var text:String={"space":"Not now. "+_her(pony).capitalize()+" clothes are "+_her(pony)+" own.","watched":"Not with others looking on.","busy":"Wait until "+name+" stands free."}.get(why,"")
	if text!="":feed._message(name+" keeps "+_her(pony)+" "+piece_name(kind),text,"info")


# ---- Anon's hand on her piece ---------------------------------------------

func _rows(near:Vector3,limit:float)->Array:
	var found:=[]
	for pony:Variant in game.get("mares"):
		if not is_instance_valid(pony) or not pony.is_inside_tree() or pony.global_position.distance_squared_to(near)>pow(limit+1.1,2.):continue
		var id:String=feed._recipient(pony)
		var bonds:=_bonds()
		if not is_instance_valid(bonds) or bonds.get("adults").get(id,false)!=true:continue
		for row:Dictionary in pieces(pony,id):
			for point:Vector3 in _points(pony,row.kind):
				if point.distance_squared_to(near)<limit*limit:
					var hit:=row.duplicate()
					hit.merge({"pony":pony,"id":id,"point":point})
					found.append(hit)
	return found


func _aim()->Dictionary:
	var ui:=inventory
	if not _open() or not ui._desktop or ui.hand_busy("desktop") or not OWNER.available(ui,self):return {}
	var eye:Vector3=ui.camera.global_position
	var ahead:Vector3=-ui.camera.global_basis.z.normalized()
	var best:={}
	var closest:=AIM
	for row:Dictionary in _rows(eye,LOOK):
		var along:float=(row.point-eye).dot(ahead)
		var gap:float=(row.point-eye-ahead*along).length()
		if along<=0. or gap>=closest or not feed._clear(row.pony,eye,row.point):continue
		best=row
		best.gap=gap
		closest=gap
	return best


func _label(row:Dictionary)->String:
	return "Help %s %s %s %s"%[feed._name_of(row.pony),"into" if row.on else "out of",_her(row.pony),piece_name(row.kind)]


## The touch hint for the same pony keeps its own words (desktop_interactions.gd).
func hint_for(pony:Node)->String:
	var choice:=_choice()
	return "   "+_words(choice) if choice.get("pony")==pony else ""


## Her piece, or her face to ask her for help. The nearer one to the middle of the view.
func _choice()->Dictionary:
	var row:=_aim()
	var ask:=_ask_off()
	if ask.is_empty():return row
	return ask if row.is_empty() or ask.gap<row.gap else row


func _words(choice:Dictionary)->String:
	return "Shift+E · Ask for help out of your "+REQUEST.short_name(choice.item) if choice.has("item") else "Hold Shift+E · "+_label(choice)


## A held garment offered to her face is still a gift. This adds the other use.
func garment_hint(pony:Node3D)->String:
	var item:Variant=inventory.held.get("desktop")
	if not is_instance_valid(item) or not PIECE.valid(str(item.get_meta("item_id",""))) or not _open():return ""
	return "   Shift+E · Ask for help into it" if _reason(pony,feed._recipient(pony),true,item.get_meta("item_id"),str(item.get_meta("token","")))=="" else ""


func interaction_hint()->Dictionary:
	if not _hand.is_empty():
		if not is_instance_valid(_hand.pony):return {}
		return {"target":_hand.pony,"text":("Keep holding" if _hand.side=="desktop" else "Release")+" · "+_label(_hand),"point":_hand.at,"outline":null,"visible_pick":true}
	if not _help.is_empty() and is_instance_valid(_help.pony):
		return {"target":_help.pony,"text":"Hold still · "+feed._name_of(_help.pony)+" helps you "+("into" if _help.on else "out of")+" your "+REQUEST.short_name(_help.item),"point":_help.pony.listen_point(),"outline":null,"visible_pick":true}
	if not is_instance_valid(inventory) or not _open():return {}
	if inventory._desktop:
		var choice:=_choice()
		return {} if choice.is_empty() else {"target":choice.pony,"text":_words(choice),"point":choice.point,"outline":null,"visible_pick":true}
	for side:String in ["right","left"]:
		var row:=_reach(side,inventory.hand_sample(side))
		if not row.is_empty():return {"target":row.pony,"text":"Trigger + grip, then pull · "+_label(row),"point":row.point,"outline":null,"visible_pick":true}
	return {}


func _reach(side:String,sample:Dictionary)->Dictionary:
	if not _open() or inventory._desktop or not _hand.is_empty() or not sample.get("active",false) or inventory.hand_busy(side):return {}
	var pose:Transform3D=sample.get("pose",Transform3D.IDENTITY)
	var palm:Vector3=sample.get("grip_position",pose.origin)
	if not palm.is_finite():return {}
	var best:={}
	var closest:=PALM
	for row:Dictionary in _rows(palm,PALM+.9):
		# A piece that is off waits on her back, not at the empty place.
		if row.on:row.point=_back(row.pony)
		var gap:=palm.distance_to(row.point)
		if gap>=closest or not feed._clear(row.pony,palm,row.point) or not feed._clear(row.pony,inventory.camera.global_position,row.point):continue
		best=row
		closest=gap
	if not best.is_empty():best.distance=closest
	return best


## A plain grip still holds, pets or lifts her. The trigger makes it a pinch of cloth.
func grab_offer(side:String,sample:Dictionary)->Dictionary:
	if float(sample.get("trigger",0.))<.55:return {}
	var row:=_reach(side,sample)
	if row.is_empty():return {}
	row.merge({"target":row.pony,"outline":null,"requires_press":true,"text":"Grip and pull · "+_label(row)})
	return row


func grab_take(side:String,offer:Dictionary,sample:Dictionary)->bool:
	var row:=grab_offer(side,sample)
	if row.is_empty() or row.pony!=offer.get("target") or row.kind!=offer.get("kind") or row.on!=offer.get("on"):return false
	return _begin(side,row)


func _begin(side:String,row:Dictionary)->bool:
	var pony:Node3D=row.pony
	var why:=refusal(pony,row.id,row.kind,row.on)
	if why!="" or not _hold_still(pony):
		_refuse(pony,"busy" if why=="" else why,row.kind)
		return false
	var ui:=inventory
	if side=="desktop" and not OWNER.claim(ui,self):
		_let_stand(pony)
		return false
	if side!="desktop":ui._claim(side,true)
	ui._haptic(side)
	var from:=_back(pony) if row.on else Vector3(row.point)
	_hand={"side":side,"pony":pony,"id":row.id,"kind":row.kind,"on":row.on,"slot":row.slot,"time":0.,"at":from,"colour":0,"far":0.}
	var all:=_owned(_closet(),row.id)
	_hand.colour=int(all.get(row.kind,0))
	return true


func _picture(item:String)->Node3D:
	var visual:Node3D
	if item.begins_with("wear:"):
		visual=DISPLAY.new()
		visual.item_id=item
	else:
		visual=PARCEL.instantiate()
		visual.fit(item)
	add_child(visual)
	return visual


## Gone this frame. The cloth goes before its mesh so no renderer looks for it.
func _put_away(visual:Variant)->void:
	if not is_instance_valid(visual):return
	visual.hide()
	var folded:=visual.get_node_or_null("Folded") as MeshInstance3D
	if folded!=null:folded.set_surface_override_material(0,null)
	visual.queue_free()


func _show_worn(pony:Node3D,kind:String,shown:bool)->void:
	for node:Node in pony.find_children("Wear_"+kind+"*","",true,false):
		if node is Node3D:node.visible=shown


func _middle_of(visual:Node3D)->Vector3:
	return visual.bounds.get_center() if visual.get("bounds") is AABB else Vector3(0.,.05,0.)


func _place_picture(visual:Node3D,at:Vector3,facing:Vector3)->void:
	var flat:=facing.slide(Vector3.UP)
	var turn:=Basis.looking_at(flat.normalized(),Vector3.UP) if flat.length_squared()>.001 else Basis.IDENTITY
	visual.global_transform=Transform3D(turn,at-turn*_middle_of(visual))


func _hand_step(dt:float)->void:
	var pony:Node3D=_hand.pony if is_instance_valid(_hand.pony) else null
	var ui:=inventory
	if pony==null or not _open() or not _free(pony,_hand.id) or not _still(pony):
		_finish_hand(false)
		return
	var places:=_points(pony,_hand.kind)
	if places.is_empty():
		_finish_hand(false)
		return
	var body:Vector3=_nearest(places,_hand.at)
	var back:=_back(pony)
	var eye:Vector3=ui.camera.global_position
	if eye.distance_to(body)>LOOK+.5:
		_finish_hand(false)
		return
	_hand.time+=dt
	var lifted:=false
	if _hand.side=="desktop":
		var part:=smoothstep(REACHED,MOVED,_hand.time)
		var a:=back if _hand.on else body
		var b:=body if _hand.on else back
		_hand.at=a.lerp(b,part)+Vector3.UP*.12*sin(PI*part)
		lifted=_hand.time>=REACHED
		_show_palm(_hand.at,pony)
		if _hand.time>=MOVED:
			_finish_hand(true)
			return
	else:
		var sample:Dictionary=ui.hand_sample(_hand.side)
		var pose:Transform3D=sample.get("pose",Transform3D.IDENTITY)
		var palm:Vector3=sample.get("grip_position",pose.origin)
		if not sample.get("active",false) or not palm.is_finite():
			_finish_hand(false)
			return
		_hand.at=palm
		_hand.far=palm.distance_to(body)
		lifted=_hand.on or _hand.far>PULL*.5
		if float(sample.get("grip",0.))<.25:
			_finish_hand(_hand.far<=PALM if _hand.on else _hand.far>=PULL)
			return
	if lifted!=_hand.has("visual"):
		if lifted:
			_hand.visual=_picture("wear:%s:%d"%[_hand.kind,_hand.colour])
			if not _hand.on:_show_worn(pony,_hand.kind,false)
		else:
			_put_away(_hand.visual)
			_hand.erase("visual")
			_show_worn(pony,_hand.kind,true)
	if _hand.has("visual"):_place_picture(_hand.visual,_hand.at,-pony.global_basis.z)


func _nearest(places:Array[Vector3],to:Vector3)->Vector3:
	var best:=places[0]
	for at:Vector3 in places:
		if at.distance_squared_to(to)<best.distance_squared_to(to):best=at
	return best


func _show_palm(at:Vector3,pony:Node3D)->void:
	var hands:Variant=inventory.get("desktop_presentation")
	if not is_instance_valid(hands) or not hands.has_method("set_hold_target"):return
	var ahead:Vector3=at-inventory.camera.global_position
	if ahead.length_squared()<.001:return
	hands.set_hold_target("right",Transform3D(Basis.looking_at(ahead.normalized(),Vector3.UP if absf(ahead.normalized().y)<.98 else pony.global_basis.z),at),"hold")


## Keep = false puts everything back. A commit is one line in her own
## taken-off list, checked against the piece that was actually offered.
func _finish_hand(keep:bool)->void:
	if _hand.is_empty():return
	var row:=_hand
	_hand={}
	var ui:=inventory
	_put_away(row.get("visual"))
	if is_instance_valid(ui):
		if row.side=="desktop":
			OWNER.release(ui,self)
			var hands:Variant=ui.get("desktop_presentation")
			if is_instance_valid(hands) and hands.has_method("clear_hold_target"):hands.clear_hold_target("right")
		else:ui._claim(row.side,false)
	if not is_instance_valid(row.pony):return
	var pony:Node3D=row.pony
	_show_worn(pony,row.kind,true)
	_let_stand(pony)
	if not keep:return
	if not pieces(pony,row.id).any(func(p:Dictionary)->bool:return p.kind==row.kind and p.on==row.on):return
	if not _change(pony,row.id,row.kind,row.on):return
	_leave.erase(row.id)
	SFX.play_at(ui,"prop_clothing",row.at)
	ui._haptic(row.side)
	var name:=piece_name(row.kind)
	feed._message(feed._name_of(pony)+(" wears " if row.on else " keeps ")+_her(pony)+" "+name,"" if row.on else "Folded on "+_her(pony)+" back. It stays "+("hers" if _her(pony)=="her" else "his")+".","info")
	_remember("Anon helped you %s your %s."%["into" if row.on else "out of",name],row.id)


func _change(pony:Node3D,id:String,kind:String,on:bool)->bool:
	var closet:=_closet()
	var before:Array=closet.taken_off().get(id,[]).duplicate()
	var off:=before.duplicate()
	if on:off.erase(kind)
	elif kind not in off:off.append(kind)
	_write_off(closet,id,off)
	closet.dress(pony,id,closet._season())
	if (pony.find_child("Wear_"+kind+"*",true,false)!=null)==on:return true
	_write_off(closet,id,before)
	closet.dress(pony,id,closet._season())
	return false


func _write_off(closet:Node,id:String,off:Array)->void:
	if off.is_empty():closet.taken_off().erase(id)
	else:closet.taken_off()[id]=off
	if game.world_context.has_method("_changed"):game.world_context._changed()


func _remember(text:String,id:String)->void:
	if game.world_context.has_method("record"):game.world_context.record("dressing",text,[id,"player"],[id,"player"])


# ---- a pony helps Anon ----------------------------------------------------

func _facing()->Node3D:
	var eye:Vector3=inventory.camera.global_position
	var ahead:Vector3=-inventory.camera.global_basis.z.normalized()
	var best:Node3D
	var closest:=.3
	for pony:Variant in game.get("mares"):
		if not is_instance_valid(pony) or not pony.is_inside_tree() or pony.global_position.distance_squared_to(eye)>9. or not pony.has_method("listen_point"):continue
		var to:Vector3=pony.listen_point()-eye
		var along:=to.dot(ahead)
		var gap:=(to-ahead*along).length()
		if along<=0. or along>1.85 or gap>=closest or not feed._clear(pony,eye,pony.listen_point()):continue
		best=pony
		closest=gap
	return best


## The top layer he can hand over: hat, then vest. His shirt and trousers need words.
func _ask_off()->Dictionary:
	if not _open() or not inventory._desktop or inventory.hand_busy("desktop") or not _help.is_empty() or not OWNER.available(inventory,self):return {}
	var worn:Dictionary=inventory.inventory.tailoring.get("wear",{})
	var item:=str(worn.get("hat",worn.get("coat","")))
	if item.is_empty():return {}
	var pony:=_facing()
	if pony==null or _reason(pony,feed._recipient(pony),false,item)!="":return {}
	var to:Vector3=pony.listen_point()-inventory.camera.global_position
	return {"pony":pony,"item":item,"point":pony.listen_point(),"gap":to.slide(inventory.camera.global_basis.z.normalized()).length()}


## The same transaction the end will run, tried on a copy. "" when it can.
func _fits(on:bool,item:String,token:="")->String:
	var bag:=RAIL.new(inventory.inventory,inventory.clothing)
	if not bag.accessible():return RAIL.READ_ONLY
	var slot:=PIECE.slot(item)
	if slot.is_empty():return RAIL.STALE
	if on and slot=="shoes" and inventory.clothing.saved.get("wing_sandals",false):return "Take off the wing sandals first."
	if on and token.is_empty() and item not in bag.in_case():return RAIL.STALE
	if on and not token.is_empty() and bag.held.get(token,{}).get("id","")!=item:return RAIL.STALE
	if not on and bag.plan.wear.get(slot,"")!=item:return RAIL.STALE
	if on:bag.plan.wear[slot]=item
	else:bag.plan.wear.erase(slot)
	if not PIECE.compatible(bag.plan.wear):return RAIL.LAYER
	return RAIL.FULL if not on and not bag.slots.has({}) else ""


## Why she cannot help him with this piece now, in plain words. "" when she can.
func _reason(pony:Node3D,id:String,on:bool,item:String,token:="",asked:=false)->String:
	var bonds:=_bonds()
	if not is_instance_valid(bonds) or bonds.get("adults").get(id,false)!=true or not _free(pony,id):return "not free to help"
	if not _help.is_empty() or not _hand.is_empty():return "already helping"
	if inventory.clothing.bathing:return "he is bathing"
	if not asked and not bonds.welcomes(id,"hug"):return "wants space"
	var error:=_fits(on,item,token)
	if error!="":return error
	var slot:=PIECE.slot(item)
	var bare:bool=slot in PRIVATE and (not on or inventory.inventory.tailoring.get("wear",{}).has(slot))
	if slot=="trousers" and is_instance_valid(inventory.player_body.get("seat")):return "he has to stand up first"
	if bare and slot=="trousers" and not bonds.welcomes(id,"kiss"):return "too private between friends"
	return "others are looking on" if bare and watched(pony) else ""


## Starts the help she agreed to. Returns "" or the reason it did not start.
func ask(pony:Node3D,on:bool,item:String,token:="",asked:=false)->String:
	if not _open():return "not now"
	var id:String=feed._recipient(pony)
	var why:=_reason(pony,id,on,item,token,asked)
	if why!="":return why
	if not _hold_still(pony):return "not free to help"
	_help={"pony":pony,"id":id,"on":on,"item":item,"token":token,"time":0.,"lift":-1.,"where":inventory.camera.global_position,"aura":[]}
	if _gap(pony)>1.3:
		var nav:Node=pony.get_node("Navigator")
		var eye:Vector3=inventory.camera.global_position
		var goal:Vector3=eye+(pony.global_position-eye).slide(Vector3.UP).normalized()*.98
		if nav.has_method("command_target_floor"):goal=nav.command_target_floor(goal)
		if not goal.is_finite() or not nav.command_destination(goal,"walk",false):
			_finish_help(false)
			return "no room to stand beside him"
	return ""


func _gap(pony:Node3D)->float:
	return (pony.global_position-inventory.camera.global_position).slide(Vector3.UP).length()


## Where the piece goes on him: his crown, his chest, his waist or his feet.
func _on_him(slot:String)->Vector3:
	var eye:Transform3D=inventory.camera.global_transform
	var ahead:Vector3=(-eye.basis.z).slide(Vector3.UP).normalized()
	var floor_y:float=inventory.player_body.global_position.y
	match slot:
		"hat":return eye.origin+Vector3.UP*.15
		"trousers":return Vector3(eye.origin.x,lerpf(floor_y,eye.origin.y,.5),eye.origin.z)+ahead*.2
		"shoes":return Vector3(eye.origin.x,floor_y+.1,eye.origin.z)+ahead*.25
	return eye.origin+Vector3.DOWN*.36+ahead*.22


func _help_step(dt:float)->void:
	var pony:Node3D=_help.pony if is_instance_valid(_help.pony) else null
	if pony==null or not _open() or not _free(pony,_help.id) or not _still(pony) or inventory.clothing.bathing \
			or inventory.camera.global_position.distance_to(_help.where)>.8 or _fits(_help.on,_help.item,_help.token)!="":
		_finish_help(false)
		return
	_help.time+=dt
	if _help.lift<0.:
		if _gap(pony)>1.3:
			if _help.time>WALK:_finish_help(false)
			return
		_help.lift=0.
		pony.get_node("Navigator").stay()
		FIX.work_at(pony,inventory.camera,KEY)
		_help.visual=_picture(_help.item)
		if pony.has_method("cast_magic") and is_instance_valid(pony.get("magic")) and pony.cast_magic(LIFT):
			_help.aura=pony.magic.glow_object(_help.visual,.5)
		var held:Variant=_held(_help.token)
		if held!=null:
			_help.body=held
			_veil(held,true)
		SFX.play_at(inventory,"prop_clothing",pony.listen_point())
	_help.lift+=dt
	var part:=smoothstep(0.,LIFT,_help.lift)
	var him:=_on_him(PIECE.slot(_help.item))
	var case:Vector3=inventory.camera.global_position+Vector3.DOWN*.7+inventory.camera.global_basis.x.slide(Vector3.UP).normalized()*.28
	var start:Vector3=(_help.body.global_position if _help.has("body") and is_instance_valid(_help.body) else case) if _help.on else him
	var end:=him if _help.on else case
	# By mouth it goes past her lips. A horn lifts it over in an arc.
	var by:Vector3=pony.listen_point() if _help.aura.is_empty() else start.lerp(end,.5)+Vector3.UP*.24+(pony.global_position-inventory.camera.global_position).slide(Vector3.UP)*.35
	_place_picture(_help.visual,start.lerp(by,part).lerp(by.lerp(end,part),part),(pony.global_position-inventory.camera.global_position))
	if _help.lift>=LIFT:_finish_help(true)


## The folded piece in his hand and the one on its way are the same garment.
## It stays in the hand's custody, only unseen, until the transaction.
static func _veil(body:Node,on:bool)->void:
	for part:VisualInstance3D in body.find_children("*","VisualInstance3D",true,false):
		if on:
			part.set_meta("seen_layers",part.layers)
			part.layers=0
		elif part.has_meta("seen_layers"):
			part.layers=part.get_meta("seen_layers")
			part.remove_meta("seen_layers")


func _held(token:String)->Variant:
	if token.is_empty():return null
	for item:Variant in inventory.held.values():
		if is_instance_valid(item) and str(item.get_meta("token",""))==token:return item
	return null


func _finish_help(keep:bool)->void:
	if _help.is_empty():return
	var row:=_help
	_help={}
	MAGIC.unglow_object(row.aura)
	_put_away(row.get("visual"))
	if row.has("body") and is_instance_valid(row.body):_veil(row.body,false)
	if is_instance_valid(row.pony):_let_stand(row.pony)
	if not is_instance_valid(inventory):return
	var name:=REQUEST.short_name(row.item)
	var ok:=false
	if keep and is_instance_valid(row.pony):
		var held:Variant=_held(row.token)
		if row.on and held!=null:ok=inventory._item_use.dressing.equip(inventory,held)
		else:
			var bag:=RAIL.new(inventory.inventory,inventory.clothing)
			var previous:String=bag.plan.wear.get(PIECE.slot(row.item),"")
			var error:=bag.wear(row.item) if row.on else bag.take_off(row.item,true)
			ok=error==""
			if ok and row.on:inventory._item_use.dressing.remember(row.item,previous)
			if ok:SFX.play_at(inventory,"prop_clothing",inventory.camera.global_position)
	if not is_instance_valid(row.pony):return
	if ok:
		feed._message(feed._name_of(row.pony)+" helped you",("Wearing your " if row.on else "In your briefcase: your ")+name+".","info")
		_remember("You helped Anon %s his %s."%["into" if row.on else "out of",name],row.id)
	else:feed._message("Your clothes stay as they were","","info")


# ---- shared ---------------------------------------------------------------

## A seated pony is already still. Anything else that owns her walk wins.
func _hold_still(pony:Node3D)->bool:
	if pony.has_meta("seating"):return true
	if not FIX.take(pony,inventory.camera,KEY):return false
	return FIX.work_at(pony,inventory.camera,KEY)


func _still(pony:Node3D)->bool:
	if pony.has_meta("seating"):return true
	var nav:=pony.get_node_or_null("Navigator")
	return nav!=null and nav.command_owner==KEY


func _let_stand(pony:Node3D)->void:
	FIX.release(pony,KEY)


## One spoken yes about one piece (close_request.gd). Her hands-on leave ends with it.
func allow(pony:Node3D,kind:String,on:bool)->bool:
	var id:String=feed._recipient(pony)
	if not pieces(pony,id).any(func(p:Dictionary)->bool:return p.kind==kind and p.on==on):return false
	_leave[id]={"kind":kind,"on":on,"until":_clock()+LEAVE}
	return true


## "Stop", a menu or a new owner. True when something was going on.
func stop(id:="")->bool:
	var found:=false
	if id=="" or _leave.has(id):found=_leave.erase(id) or found
	if not _hand.is_empty() and (id=="" or _hand.id==id):
		_finish_hand(false)
		found=true
	if not _help.is_empty() and (id=="" or _help.id==id):
		_finish_help(false)
		found=true
	return found


func cancel_desktop_activity()->void:
	_finish_hand(false)


func _physics_process(delta:float)->void:
	if not _hand.is_empty():_hand_step(delta)
	if not _help.is_empty():_help_step(delta)


## Shift+E. True when it was about clothes, also when she says no.
func use()->bool:
	if not _open() or not _hand.is_empty():return false
	var ui:=inventory
	var item:Variant=ui.held.get("desktop")
	if is_instance_valid(item):
		var id:=str(item.get_meta("item_id",""))
		var pony:Node3D=feed.desktop_target()
		if pony==null or not PIECE.valid(id):return false
		var why:=ask(pony,true,id,str(item.get_meta("token","")))
		if why!="":feed._message(feed._name_of(pony)+" can't help now",why.capitalize()+"." if not why.ends_with(".") else why,"info")
		return true
	var choice:=_choice()
	if choice.is_empty():return false
	if choice.has("item"):return ask(choice.pony,false,choice.item)==""
	_begin("desktop",choice)
	return true


func _input(event:InputEvent)->void:
	if not event is InputEventKey or event.physical_keycode!=KEY_E or event.echo:return
	if not is_instance_valid(inventory) or not inventory.get("_desktop"):return
	if not event.pressed:
		if not _hand.is_empty() and _hand.side=="desktop":
			_finish_hand(false)
			get_viewport().set_input_as_handled()
		return
	if not event.shift_pressed or not inventory._mouse_captured() or get_viewport().gui_get_focus_owner() is LineEdit:return
	if use():get_viewport().set_input_as_handled()


func _exit_tree()->void:
	_finish_hand(false)
	_finish_help(false)
