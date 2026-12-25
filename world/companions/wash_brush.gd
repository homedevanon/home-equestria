extends Node3D
## A temporary room brush. No inventory token, petting events or invisible
## score for distance walked. The pony's current hull supplies the contact.
const OWN := preload("res://player/desktop_action_owner.gd")
const STROKES := preload("res://world/minigames/spa/spa_strokes.gd")
const FX := preload("res://world/events/trixie_show/show_fx.gd")
const MOVE := preload("res://world/household/motion.gd")
const FIX := preload("res://world/companions/fixtures.gd")
const BRUSH := "res://mods/grooming/models/coat_brush.scn"
const REGIONS := {"mane":"mane","neck":"coat","withers":"coat","shoulder":"coat","barrel":"coat","back":"coat"}
const PASS_LENGTH := .046
const NEED := 3
const REACH := 1.6

var service: Node
var ui: Node
var pony: Node3D
var spot: Node3D
var brush: Node3D
var touch: Node
var who := ""
var goal := ""
var stage := "brush"
var desktop := true
var side := ""
var down := false
var armed := {"left":false,"right":false}
var offset := Vector3(0.,-.0335,0.)
var foam := []
var counted := {"coat":0,"mane":0}
var last := ""
var strokes := STROKES.Passes.new(PASS_LENGTH)
var _axis := Vector3.ZERO
var _last := Vector3.INF
var _wave := 0.
var _posed := false
var _ended := false
var _key := ""
var _rinse_end := INF
var _until := 0.
var _dry_at := INF
var _turn := 1.
var _broadside := Vector3.ZERO

func begin(owner: Node, id: String, target: Node3D, area: String, key: String) -> bool:
	service=owner
	who=id
	pony=service.actor(who)
	ui=service.game.inventory
	spot=target
	global_position=spot.global_position
	goal=area
	_key=key
	_until=service.now+150.
	touch=pony.get("touch_body")
	if not is_instance_valid(touch) or not touch.has_method("desktop_offer") or not is_instance_valid(ui): return false
	desktop=ui.get("_desktop")!=false
	if desktop and (not ui.held.is_empty() or not OWN.claim(ui,self)): return false
	if not desktop and ui.hand_busy("left") and ui.hand_busy("right"):return false
	var model: PackedScene
	# Use the shipped hand brush wherever the item module is available.
	for path in [BRUSH, "res://builtins/modules/grooming/"+BRUSH.trim_prefix("res://")]:
		if ResourceLoader.exists(path):
			model=load(path)
			break
	if model==null:
		model=preload("res://world/painting/models/brush.glb")
		offset=Vector3(0.,0.,-.175)
	brush=model.instantiate()
	brush.hide()
	add_child(brush)
	ui.set_meta("company_scrub",self)
	spot.get_parent().set_meta("company_wash",self)
	set_process_input(desktop)
	process_physics_priority=-101
	_face_side()
	var guide := "Hold click" if desktop else "Grip brush"
	service.hint.emit(id,guide+" · "+("Mane or coat" if goal=="either" else goal.capitalize())+" · 3 strokes")
	return true

func _face_side() -> void:
	if not is_instance_valid(pony) or not is_instance_valid(spot): return
	var nav:=pony.get_node_or_null("Navigator")
	if nav==null or nav.command_owner!=_key: return
	var forward:=-pony.global_basis.z
	forward.y=0.
	forward=forward.normalized()
	if _broadside.is_zero_approx():
		var toward:Vector3=service.player().global_position-pony.global_position
		toward.y=0.
		# Choose once. A player walking round the pony should not spin her.
		_broadside=Vector3.UP.cross(toward).normalized() if toward.length_squared()>.01 else forward
		if _broadside.dot(forward)<0.:_broadside=-_broadside
	var aim:=_broadside*_turn
	# Stay in place while the player has contact. Navigation still owns
	# supported turning and an explicit turn releases the previous stroke.
	if down or (not side.is_empty() and not last.is_empty()):aim=forward
	if "face_point" in nav: nav.face_point=pony.global_position+aim+Vector3.UP*.75
	if pony.has_method("face_direction"): pony.face_direction(aim)

func _input(event: InputEvent) -> void:
	if _ended or not desktop or stage!="brush" or not service.controls.input_ready() or OWN.current(ui)!=self: return
	if event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
		get_viewport().set_input_as_handled()
		if event.button_index==MOUSE_BUTTON_RIGHT:
			if event.pressed: turn()
			return
		down=event.pressed
		if not down:
			_offset_try=0
			_failed_steps=0
			_reset_contact()
	elif event is InputEventKey and event.pressed and not event.echo:
		var code: Key = event.physical_keycode if event.physical_keycode else event.keycode
		if code==KEY_R and not service.controls.shortcuts:return
		if code in [KEY_ESCAPE,KEY_R,KEY_G]:
			get_viewport().set_input_as_handled()
			if code==KEY_ESCAPE or (code==KEY_R and event.shift_pressed): service.withdraw(who)
			elif code==KEY_R: turn()

func turn() -> void:
	down=false
	_turn=-_turn
	_reset_contact()
	_face_side()
	service.hint.emit(who,"Turning to the other side")

func cancel_desktop_activity() -> void:
	if not _ended: service.end_scope(who,"wash")

func _reset_contact() -> void:
	last=""
	_curve.clear()
	_retry=.0
	_wave=0.
	_axis=Vector3.ZERO
	_last=Vector3.INF
	strokes.reset()
	if desktop and is_instance_valid(brush): brush.hide()
	if _posed and is_instance_valid(ui) and is_instance_valid(ui.get("desktop_presentation")):
		ui.desktop_presentation.clear_hold_target("right")
	_posed=false

func _release_hand() -> void:
	if is_instance_valid(ui):
		OWN.release(ui,self)
		if ui.has_meta("company_scrub") and ui.get_meta("company_scrub")==self: ui.remove_meta("company_scrub")
		if not side.is_empty(): ui._claim(side,false)
	down=false
	side=""
	if is_instance_valid(brush): brush.hide()
	_reset_contact()
	set_process_input(false)

func _valid() -> bool:
	if _ended or not is_instance_valid(service) or not is_instance_valid(pony) or not is_instance_valid(spot) or not is_instance_valid(ui) or not is_instance_valid(touch): return false
	if not service.agreed(who,"wash") or service.actor(who)!=pony or service.interrupted(who,pony) or not service.controls.input_ready(): return false
	if service.now>=_until or not FIX.usable(pony,spot,2.45) or not FIX.VIEW.near(pony,service.player(),3.5): return false
	var nav:=pony.get_node_or_null("Navigator")
	if nav==null or nav.command_owner!=_key:return false
	return not desktop or stage!="brush" or OWN.current(ui)==self

func _contact(hit: Dictionary, dt: float) -> void:
	var kind: String=REGIONS.get(hit.get("region",""),"")
	if kind.is_empty() or (goal!="either" and goal!=kind) or stage!="brush":
		_reset_contact()
		return
	var at: Vector3=hit.point
	var normal: Vector3=hit.normal
	if not at.is_finite() or not normal.is_finite() or normal.length_squared()<.5 or not is_finite(dt) or dt<=0.:
		_reset_contact()
		return
	var point := _frame().affine_inverse()*at if desktop else pony.to_local(at)
	if last!=kind or (_last.is_finite() and _last.distance_to(point)>.13):
		_reset_contact()
		last=kind
	if _axis.is_zero_approx() and _last.is_finite():
		var motion: Vector3=point-_last
		var n := (pony.global_basis.inverse()*normal).normalized()
		motion=motion.slide(n)
		if motion.length()>.0007:
			_axis=motion.normalized()
			strokes.feed(true,_last.dot(_axis),dt)
	_last=point
	if _axis.is_zero_approx() or not strokes.feed(true,point.dot(_axis),dt): return
	_failed_steps=0
	counted[kind]+=1
	_lather(at,normal,hit.get("entry",{}))
	MOVE.water(self,true,"wash_brush")
	if not side.is_empty(): ui._haptic(side)
	service.trace(who,"brush",kind)
	if counted[kind]>=NEED:
		stage="lather"
		_release_hand()
		service.hint.emit(who,"Use the tap to rinse")
	else: service.hint.emit(who,kind.capitalize()+" · "+str(counted[kind])+" / "+str(NEED))

func _lather(at: Vector3, normal: Vector3, entry: Dictionary) -> void:
	var mat := ParticleProcessMaterial.new()
	mat.emission_shape=ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	mat.emission_sphere_radius=.042
	mat.direction=Vector3.UP
	mat.gravity=Vector3.ZERO
	mat.initial_velocity_max=.022
	mat.scale_min=.65
	mat.scale_max=1.34
	mat.color_ramp=FX._ramp(Color(.93,.99,1.,.98),Color(.8,.96,1.,.52))
	var cloud := FX._emitter(self,at+normal*.013,32,1.3,mat,.037,FX._material(false),false)
	cloud.local_coords=true
	cloud.preprocess=.8
	var frame: Transform3D=entry.get("world",pony.global_transform)
	foam.append({"node":cloud,"entry":entry,"local":frame.affine_inverse()*cloud.global_position})

## A contact at the edge of the coat can have room on only one side.
## Pick a short stroke in the tangent plane when first pressed. All
## samples, endpoints included, still have to hit a visible fitted hull.
var _curve:Array[Vector3]=[]
var _local_start:=Vector3.ZERO
var _span:=Vector2.ZERO
var _retry:=.0
var _offset_try:=0
var _path_axis:=Vector3.ZERO
var _press_ray:=Vector3.ZERO
var _failed_steps:=0


func _frame()->Transform3D:
	return pony.global_transform.orthonormalized()


func _probe(start:Vector3,to:Vector3,kind:String)->Dictionary:
	var answer:Dictionary=touch.desktop_offer(start,start+start.direction_to(to)*REACH)
	if not answer.has("entry") or REGIONS.get(answer.region)!=kind:return {}
	if not answer.point.is_finite() or not answer.normal.is_finite() or answer.normal.length_squared()<.5:return {}
	if to.distance_squared_to(answer.point)>.03*.03:return {}
	return answer


# Four 20 mm samples per direction, taken once at acquisition. Both
# ends can be on the coat with a mane, strap or empty air in between.
# A trial ray never scores a stroke or grants a hand.
func _clearance(start:Vector3,p:Vector3,dir:Vector3,kind:String,steps:int)->int:
	var at:=p
	for i:int in steps:
		var next:=_probe(start,p+dir*(.0195*(i+1)),kind)
		if next.is_empty() or next.point.distance_to(at)>.034 or absf(next.normal.dot(dir))>.96:return i
		at=next.point
	return steps


## Use a series of actual nearby contacts across a curved surface. Work
## in the same stable frame as controller strokes. Overlapping fitted
## shapes can use different bones and cannot share bone-local coordinates.
func _across(start:Vector3,p:Vector3,axis:Vector3,kind:String,steps:int)->Array[Vector3]:
	var result:Array[Vector3]=[]
	var previous:=p
	for j in range(1,steps+1):
		var to:=p+axis*(j*.02)
		var next:Dictionary=touch.desktop_offer(start,start+start.direction_to(to)*REACH)
		if not next.has("entry") or REGIONS.get(next.region)!=kind:break
		if not next.point.is_finite() or not next.normal.is_finite() or next.normal.length_squared()<.5:break
		var d:Vector3=next.point-previous
		if d.length()>.034 or d.dot(axis)<.015 or absf(next.normal.dot(axis))>.96:break
		result.append(next.point)
		previous=next.point
	return result


func _follow_surface(start:Vector3,hit:Dictionary,kind:String)->bool:
	var eye:Basis=ui.camera.global_basis
	var x:=eye.x.normalized()
	var y:=eye.y.normalized()
	var p:Vector3=hit.point
	var dirs:Array[Vector3]=[x,y,(x+y).normalized(),(x-y).normalized()]
	var score:=0.
	var axis:=Vector3.ZERO
	var chord:Array[Vector3]=[]
	var span:=Vector2.ZERO
	for j in dirs.size():
		var direction:Vector3=dirs[(j+_offset_try)%dirs.size()]
		var right:=_across(start,p,direction,kind,4)
		var left:=_across(start,p,-direction,kind,4)
		var count:=mini(right.size()+left.size(),4)
		if count<3:continue
		var num:=clampi(2,count-left.size(),right.size())
		var l:=count-num
		var a:=p if l==0 else left[l-1]
		var b:=p if num==0 else right[num-1]
		var distance:float=(b-a).dot(direction)
		if distance<PASS_LENGTH+.006:continue
		var fit:=distance+.002*mini(l,num)-.004*j
		if fit<=score:continue
		score=fit
		axis=direction
		chord.clear()
		for k:int in range(l-1,-1,-1):chord.append(left[k])
		chord.append(p)
		chord.append_array(right.slice(0,num))
		span=Vector2(-l,num)
		if fit>=.081:break
	if chord.is_empty():return false
	var local:=_frame().affine_inverse()
	_local_start=local*p
	_axis=(local.basis*axis).normalized()
	_path_axis=_axis
	for q:Vector3 in chord:_curve.append(local*q)
	_span=span*.02
	last=kind
	_wave=0.
	return true


func _plan(start:Vector3,hit:Dictionary,kind:String)->bool:
	if _follow_surface(start,hit,kind):return true
	var n:Vector3=hit.normal
	var p:Vector3=hit.point
	var aim:Vector3=Vector3.DOWN if kind=="mane" else pony.global_basis.z.normalized()
	aim=aim.slide(n)
	if aim.length()<.09:aim=ui.camera.global_basis.x.slide(n)
	if aim.length()<.09:return false
	aim=aim.normalized()
	var cross:=n.cross(aim).normalized()
	var view:=start.direction_to(p)
	var tangent:=n.cross(view)
	var best:=-1.
	var span:=Vector2.ZERO
	var path:=Vector3.ZERO
	# Prefer a pass centred on the pointer. On a seam, use the longer
	# side only. Rotated strips still have the two diagonal alternatives.
	var ways:Array[Vector3]=[aim,cross,(aim+cross).normalized(),(aim-cross).normalized()]
	if tangent.length_squared()>.08:ways.push_front(tangent.normalized())
	for index:int in ways.size():
		var along:Vector3=ways[(index+_offset_try)%ways.size()]
		var factor:=along.slide(view).length()
		if factor<.28:continue
		var plus:=_clearance(start,p,along,kind,4)
		var minus:=_clearance(start,p,-along,kind,4)
		var length:=mini(plus+minus,4)
		if length<3:continue
		var score:=length*factor+.08*mini(2,mini(plus,minus))-.073*index
		if score<=best:continue
		best=score
		path=along
		var forward:=clampi(2,length-minus,plus)
		span=Vector2(-float(length-forward),float(forward))*.019
		if score>=4.:break
	if best<.0:return false
	var local:=_frame().affine_inverse()
	_local_start=local*p
	# Count only the real surface displacement perpendicular to the
	# sight line. Switching to another overlapping hull can change depth
	# by a few mm, which is neither brushing nor a change of direction.
	_path_axis=(local.basis*path).normalized()
	# An oblique strip can be long enough along its real surface while
	# appearing short on screen. In this case measure along its tangent.
	_axis=_path_axis
	if (span.y-span.x)*path.slide(view).length()>=PASS_LENGTH+.004:
		_axis=(local.basis*path.slide(view)).normalized()
	_span=span
	last=kind
	_wave=0.
	return true


func _guide(dt: float) -> void:
	if _retry>0.:
		_retry-=dt
		return
	var eye: Camera3D = ui.camera
	var start:=eye.global_position
	var kind:=last
	# The cursor chooses the patch. Once brushing, only the bristles
	# can maintain contact. Reacquire when the aim drifts away. Do not
	# restart a valid pass because the centre ray just grazed a mane.
	if not last.is_empty():
		var centre:=_frame()*_press_ray-start
		if centre.dot(-eye.global_basis.z)<=0. or centre.slide(eye.global_basis.z).length()>.04:
			_reset_contact()
	if last.is_empty():
		var hit:Dictionary=touch.desktop_offer(start,start-eye.global_basis.z*REACH)
		kind=REGIONS.get(hit.get("region",""),"")
		if not hit.has("entry") or kind=="" or (goal!="either" and goal!=kind):return
		_press_ray=_frame().affine_inverse()*hit.point
		# At a seam choose a neighbouring row of bristles, always on
		# the same visible material, up to one half-brush off centre.
		if _failed_steps>0:
			var phase:=PI*.25*float((_failed_steps-1)%8)
			var offset_point:Vector3=hit.point+(eye.global_basis.x*cos(phase)-eye.global_basis.y*sin(phase))*.032
			var next:=_probe(start,offset_point,kind)
			if not next.is_empty():hit=next
		if not _plan(start,hit,kind):
			_failed_steps+=1
			_retry=.091
			return
	var frame:=_frame()
	var anchor:=frame*_local_start
	var along:Vector3=(frame.basis*_path_axis).normalized()
	_wave+=dt
	# Start at one of the surveyed ends. Credit still requires a full
	# pass on live contact. The acquisition movement counts for nothing.
	var phase:=-cos(_wave*7.5) if absf(_span.x)<=absf(_span.y) else cos(_wave*7.5)
	var tip:=anchor+along*lerpf(_span.x,_span.y,.5+phase*.5)
	if not _curve.is_empty():
		var index:=clampf((phase+1.)*.5*(_curve.size()-1),0.,float(_curve.size()-1))
		var k:=mini(floori(index),_curve.size()-2)
		tip=frame*_curve[k].lerp(_curve[k+1],index-float(k))
	var live:=_probe(start,tip,kind)
	if live.is_empty():
		_reset_contact()
		_offset_try=(_offset_try+1)%60
		_failed_steps+=1
		_retry=.051
		return
	var n:Vector3=live.normal
	var x:=n.cross(-along)
	if x.length()<.1:
		_reset_contact()
		return
	var basis:=Basis(x.normalized(),n,-along).orthonormalized() if offset.y!=0. else Basis.looking_at(-n,along)
	brush.global_transform=Transform3D(basis,live.point-basis*offset)
	brush.show()
	if is_instance_valid(ui.get("desktop_presentation")):
		var hold := Transform3D(eye.global_basis.orthonormalized(),brush.global_position+n*.032)
		ui.desktop_presentation.set_hold_target("right",hold)
		_posed=true
	_contact(live,dt)

func _physics_process(delta: float) -> void:
	if _ended: return
	if not _valid():
		if is_instance_valid(service): service.end_scope(who,"wash")
		return
	for row: Dictionary in foam:
		var frame: Transform3D=row.entry.get("world",pony.global_transform)
		if frame.is_finite(): row.node.global_position=frame*row.local
	if stage=="brush":
		_face_side()
		if desktop:
			if down:_guide(delta)
		else: _sample_hands(delta)
	elif stage=="rinsing" and service.now>=_rinse_end: _rinsed()
	elif stage=="wet" and service.now>=_dry_at: finish("air_dried")

func _sample_hands(dt: float) -> void:
	for hand: String in ["left","right"]:
		sample(hand,ui.hand_sample(hand),dt)

func sample(hand: String, data: Dictionary, dt: float) -> void:
	if _ended or stage!="brush" or hand not in armed: return
	var pose: Transform3D=data.get("pose",Transform3D.IDENTITY)
	var grip := float(data.get("grip",0.))
	var tracked: bool=data.get("active",false) and data.has("pose") and pose.is_finite() and absf(pose.basis.determinant())>.001 and is_finite(grip)
	var ready: bool=armed[hand]
	if not tracked or grip<.25:
		armed[hand]=tracked
		if side==hand:
			ui._claim(hand,false)
			side=""
			brush.hide()
			_reset_contact()
		return
	if grip>.57:
		armed[hand]=false
		if side.is_empty() and ready and not ui.hand_busy(hand):
			side=hand
			ui._claim(hand,true)
	if side!=hand: return
	brush.global_transform=pose
	brush.show()
	var tip := pose*offset
	if service.player().global_position.distance_to(tip)>REACH:
		_reset_contact()
		return
	var normal:=pose.basis.y.normalized() if offset.y!=0. else pose.basis.z.normalized()
	# The bristle end, not the centre of the controller, has to meet a
	# current fitted hull. Query both sides of the brush's soft tips.
	var hit: Dictionary=touch.desktop_offer(tip+normal*.042,tip-normal*.026)
	if not hit.has("entry") or hit.point.distance_to(tip)>.037 or hit.normal.dot(normal)<.28:
		_reset_contact()
		return
	var ray:=PhysicsRayQueryParameters3D.create(service.player().global_position,tip,1)
	if not pony.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(): _reset_contact(); return
	_contact(hit,dt)

func accepts(piece: Node3D) -> bool:
	if _ended or not is_instance_valid(spot) or not is_instance_valid(piece):return false
	if piece==spot: return true
	return piece.get_parent()==spot.get_parent() and piece.get_meta("action","")=="towel"

func label(piece: Node3D) -> String:
	if piece!=spot:
		if stage=="rinsing":return "Rinsing"
		if stage=="wet":return "Dry mane" if counted.mane>=NEED else "Dry coat"
		return "Rinse before drying"
	match stage:
		"lather":return "Rinse "+("mane" if counted.mane>=NEED else "coat")
		"rinsing":return "Rinsing"
		"wet":return "Use a towel"
	return "Work up a lather first"

func use(piece: Node3D) -> bool:
	if not _valid() or not accepts(piece) or not FIX.VIEW.near(service.player(),piece,3.): return false
	if piece!=spot:
		if stage!="wet" or not FIX.VIEW.near(pony,piece,3.4):
			service.hint.emit(who,label(piece) if stage!="wet" else "Bring the towel closer")
			return true
		preload("res://world/audio/interaction_sounds.gd").play_at(piece,"stow")
		finish("dried")
		return true
	if stage!="lather":
		service.hint.emit(who,label(piece))
		return true
	if not FIX.usable(service.player(),spot,3.,true):return false
	var room:=spot.get_parent()
	var id: String=spot.get_meta("fixture_id")
	MOVE.parts(room.parts[id],true,true,"liquid")
	MOVE.water(spot,true,"basin")
	_rinse_end=service.now+1.65
	stage="rinsing"
	service.hint.emit(who,"Rinsing mane" if counted.mane>=NEED else "Rinsing coat")
	for row: Dictionary in foam:
		row.node.emitting=false
		FX.puff(self,row.node.global_position,Color(.55,.85,1.),.055)
	return true

func _close_tap() -> void:
	if not is_instance_valid(spot) or not spot.is_inside_tree(): return
	var room:=spot.get_parent()
	var id: String=spot.get_meta("fixture_id")
	if room.parts.has(id): MOVE.parts(room.parts[id],false,true,"liquid")
	MOVE.water(spot,false,"basin")

func _rinsed() -> void:
	_close_tap()
	for row: Dictionary in foam: row.node.queue_free()
	foam.clear()
	stage="wet"
	service.trace(who,"rinse","rinsed")
	_dry_at=service.now+38.
	service.hint.emit(who,"Rinsed · Use a nearby towel or let it dry")

func finish(result: String) -> void:
	if _ended: return
	service.trace(who,"wash",result)
	service.hint.emit(who,"Warm and dry" if result=="dried" else "Coat dry")
	stage="done"
	service.end_scope(who,"wash")

func stop() -> void:
	if _ended: return
	_ended=true
	set_physics_process(false)
	_release_hand()
	if stage=="rinsing": _close_tap()
	if is_instance_valid(spot) and spot.is_inside_tree():
		var room:=spot.get_parent()
		if room.has_meta("company_wash") and room.get_meta("company_wash")==self: room.remove_meta("company_wash")
	for row: Dictionary in foam:
		if is_instance_valid(row.node): row.node.hide()
	foam.clear()
	if is_inside_tree():queue_free()

func _exit_tree() -> void:
	if not _ended: stop()
