extends RefCounted
## One original quilt on the occupied bed. Skin weights, hems, corners
## and folds belong to its authored rig. The blanket is a visual prop.
## It never supplies a mattress, collider, camera or sleeping state.
## It lies on the bedding that is drawn (not on the flat physics top), hangs over the free sides and
## comes down past his shoes at the foot. A rail or a tall footboard keeps it inside instead.
const MATTRESS:=preload("res://world/life/couch/mattress.gd")
const CLOTH:="res://world/props/horseville/star_quilt.scn"
const STEPS:=12
const ROWS:=9
const RAISE:=.89
const DROP:=.62
const FABRIC:={"Spine":.166,"Spine1":.162,"Hips":.159,"LeftUpperLeg":.109,"RightUpperLeg":.109,
	"LeftLowerLeg":.086,"RightLowerLeg":.086,"LeftFoot":.093,"RightFoot":.093,"LeftToes":.077,"RightToes":.077}
const GUEST:={"pony_hips":.152,"pony_spine1":.17,"pony_spine2":.158,"pony_spine3":.143,"pony_flank_L":.111,
	"pony_flank_R":.111,"pony_tibia_L":.08,"pony_tibia_R":.08,"pony_wrist_L":.054,"pony_wrist_R":.054,"pony_head":.182}
var cover:Node3D
var rig:Skeleton3D
var amount:=0.
var raised:=false
var _bed:Node3D
var _body:Skeleton3D
var _guest:Skeleton3D
var _hair:Skeleton3D
var _tail:Dictionary={}
var _locks:Dictionary={}
var _toes:Dictionary={}
var _caps:Dictionary={}      # ankle -> toe bone, where the skeleton has one
const TAIL:={"mTail1":.098,"mTail2":.096,"mTail3":.091,"mTail4":.086,"mTail5":.079,"mTail6":.06}
var _worn:Dictionary={}
var _coat:Dictionary={}
var _scale:=1.
var _other_scale:=1.
var _frame:=Transform3D.IDENTITY
var _joints:=PackedInt32Array()
var _y:=PackedFloat32Array()
var _next:=PackedFloat32Array()
var _pad:Dictionary={}
var _near:Dictionary={}
var _brow:=-1
var _deadline:=0.
var _frozen:=false
var _on:=true
var _hem:=-.32
var _limit:=.97
const PITCH:=.04
const LIE:=.012      # cloth over the drawn bedding
const HANG:=.15      # how far it falls over a free side
var _relief:Dictionary={}      # Vector2i(x,z)/PITCH -> drawn height over _frame, INF where nothing is drawn
var _side_at:=PackedFloat32Array([.93,.93])      # where the top ends, -x and +x
var _side_out:=PackedFloat32Array([0.,0.])       # where the hanging part falls, 0. behind a rail
var _foot_at:=.85
var _foot_free:=false


func bind(rest:Node)->bool:
	_bed=rest.couch
	if not _bed.has_method("assign_lane") or not is_instance_valid(rest.avatar):return false
	if not ResourceLoader.exists(CLOTH):return false
	_body=rest.avatar.get("_skeleton")
	if not is_instance_valid(_body):return false
	cover=load(CLOTH).instantiate()
	cover.name="StarQuilt"
	rest.add_child(cover)
	var rigs:=cover.find_children("*","Skeleton3D",true,false)
	if not rigs.is_empty():rig=rigs[0]
	if not is_instance_valid(rig) or rig.get_bone_count()<(STEPS+1)*(ROWS+1):return false
	_frame=Transform3D(_bed._frame.basis,_bed._frame.origin)
	_frame.origin.y=maxf(_bed._top_y,_bed._surface(_frame.origin))+.006
	cover.global_transform=_frame
	_limit=maxf(.42,_bed._half.z-.056)
	_survey()
	_scale=clampf(rest.avatar.model_scale,.35,3.)
	for j in ROWS+1:
		for i in STEPS+1:
			var id:=rig.find_bone("Patch_%02d_%02d"%[i,j])
			if id<0:return false
			_joints.append(id)
	_y.resize(_joints.size())
	_next.resize(_joints.size())
	_worn=_anchors(_body,FABRIC,_scale)
	for side:String in ["Left","Right"]:
		var ankle:=_body.find_bone(side+"Foot")
		if ankle>=0:
			_toes[ankle]=-ankle-10
			_worn[-ankle-10]=.095*_scale
			var toes:=_body.find_bone(side+"Toes")
			if toes>=0:
				_caps[ankle]=toes
				_worn[-ankle-10]=.05*_scale
	_body.skeleton_updated.connect(_person_pose)
	_person_pose()
	_drape(rest,0.)
	return true


static func _anchors(skeleton:Skeleton3D,points:Dictionary,size:float)->Dictionary:
	var found:={}
	for name:String in points:
		var id:=skeleton.find_bone(name)
		if id>=0:found[id]=points[name]*size
	return found


func _record(sk:Skeleton3D,weights:Dictionary,result:Dictionary)->void:
	if not _on or not is_instance_valid(sk) or not sk.is_inside_tree():return
	var xf:=_frame.affine_inverse()*sk.global_transform
	for id:int in weights:
		if id<0:continue
		var point:=xf*sk.get_bone_global_pose(id).origin
		if point.is_finite():result[id]=point


func _person_pose()->void:
	if _deadline>0.:return
	_record(_body,_worn,_pad)
	for ankle:int in _toes:
		if not _pad.has(ankle):continue
		# On his back the shoes point up, not along the bed: go on past the toe joint to the cap.
		if _caps.has(ankle) and _pad.has(_caps[ankle]):
			var ball:Vector3=_pad[_caps[ankle]]
			_pad[_toes[ankle]]=ball+(ball-_pad[ankle]).normalized()*.085*_scale
		else:_pad[_toes[ankle]]=_pad[ankle]+Vector3(0.,-.01,.158)*_scale


func _friend_pose()->void:
	if _deadline<=0.:_record(_guest,_coat,_near)


func _tail_pose()->void:
	if _deadline<=0.:_record(_hair,_tail,_locks)


func _company(next:Node3D)->void:
	var sk:Skeleton3D=next.get("skeleton") if is_instance_valid(next) else null
	var hair:Skeleton3D=next.get("hair_skeleton") if is_instance_valid(next) else null
	if sk!=null and sk==_guest and hair==_hair:return
	if sk==null and _guest==null and _near.is_empty() and _locks.is_empty():return
	if is_instance_valid(_hair) and _hair.skeleton_updated.is_connected(_tail_pose):_hair.skeleton_updated.disconnect(_tail_pose)
	_locks.clear()
	_hair=hair
	if is_instance_valid(_guest) and _guest.skeleton_updated.is_connected(_friend_pose):_guest.skeleton_updated.disconnect(_friend_pose)
	_near.clear()
	_guest=sk
	_brow=-1
	if sk==null:return
	_other_scale=clampf(next.body_scale,.35,3.)
	_coat=_anchors(sk,GUEST,_other_scale)
	if is_instance_valid(_hair):
		_tail=_anchors(_hair,TAIL,_other_scale)
		_hair.skeleton_updated.connect(_tail_pose)
		_record(_hair,_tail,_locks)
	_brow=sk.find_bone("pony_head")
	_guest.skeleton_updated.connect(_friend_pose)
	_record(_guest,_coat,_near)


func toggle(rest:Node)->bool:
	if not _on or not is_instance_valid(cover) or rest.amount<.99 or rest._waking or _bed._changing!=null:return false
	if rest.player.get("controls_locked")==true or rest.player.has_meta("sleep_picking"):return false
	raised=not raised
	_deadline=0.
	_frozen=false
	return true


func advance(rest:Node,dt:float)->void:
	if not _on or not is_instance_valid(rig) or not is_instance_valid(_bed):return
	cover.visible=rest.amount>.06
	if rest._waking or _bed._changing!=null:raised=false
	amount=move_toward(amount,1. if raised else 0.,minf(dt,.05)/(RAISE if raised else DROP))
	if not cover.visible:return
	var guest:Node3D=_bed.partner(rest.seat)
	_company(guest)
	var eye:Vector3=_frame.affine_inverse()*rest.camera.global_position
	# Only up to the lower ribs. Keep tracked head space clear.
	_hem=clampf(eye.z+.399*_scale,-.39,_limit-.245)
	if rest.camera.global_position.y<_frame.origin.y+.04 or eye.z>_limit-.23:raised=false
	_drape(rest,dt)


## The drawn bed under the cloth, once: heights of its level faces, and where its top ends.
func _survey()->void:
	_relief.clear()
	var half:Vector3=_bed._half
	var drawn:Array=[]
	for node:Node in _bed._bed.find_children("*","MeshInstance3D",true,false):
		var part:=node as MeshInstance3D
		if part.mesh==null or not part.is_visible_in_tree() or part.mesh.get_aabb().size.y<.02:continue
		drawn.append([MATTRESS._grid(part.mesh),part.global_transform.affine_inverse()*_frame,_frame.affine_inverse()*part.global_transform])
	for i in range(floori(-(half.x+.24)/PITCH),ceili((half.x+.24)/PITCH)+1):
		for j in range(-14,ceili((half.z+.32)/PITCH)+1):
			var best:=-INF
			for row:Array in drawn:
				var local:Vector3=row[1]*Vector3((i+.5)*PITCH,0.,(j+.5)*PITCH)
				var key:=Vector2i(floori(local.x/MATTRESS.CELL),floori(local.z/MATTRESS.CELL))
				if row[0].has(key):best=maxf(best,(row[2]*Vector3(local.x,float(row[0][key]),local.z)).y)
			if best>-INF:_relief[Vector2i(i,j)]=best
	var top:=_bedding(0.,.3)
	if top==-INF or absf(top)>MATTRESS.TRUST+.05:
		# Nothing drawn where the bedding should be: keep to the physics top.
		_relief.clear()
		_side_at.fill(maxf(.27,half.x-.039))
		_foot_at=_limit
		return
	for k in 2:
		var out:=-1. if k==0 else 1.
		var x:=.2
		while x<half.x+.2 and _over(out*x,[0.,.32,.64])>top-.07:x+=PITCH*.5
		_side_at[k]=maxf(.27,x-PITCH*.5)
		var edge:=x
		var rail:=-INF
		while x<half.x+.2:
			x+=PITCH*.5
			var high:=_over(out*x,[0.,.32,.64])
			rail=maxf(rail,high)
			if high>top-.2:edge=x
		_side_out[k]=edge+.03 if rail<top-.05 else 0.
	var z:=.3
	while z<half.z+.2 and _across(z)>top-.09:z+=PITCH*.5
	_foot_at=maxf(.4,z-PITCH*.5)
	var board:=-INF
	while z<half.z+.24:
		z+=PITCH*.5
		board=maxf(board,_across(z))
	_foot_free=board<top-.05


func _bedding(x:float,z:float)->float:
	return _relief.get(Vector2i(floori(x/PITCH),floori(z/PITCH)),-INF)


func _over(x:float,rows:Array)->float:
	var high:=-INF
	for z:float in rows:high=maxf(high,_bedding(x,z))
	return high


func _across(z:float)->float:
	return maxf(_bedding(0.,z),maxf(_bedding(-.42,z),_bedding(.42,z)))


## Highest drawn point in a hand's width of cloth, so no fold or board comes through between patches.
func _floor_at(x:float,z:float)->float:
	if _relief.is_empty():return 0.
	var high:=-INF
	for dx:float in [-.045,0.,.045]:
		for dz:float in [-.045,0.,.045]:high=maxf(high,_bedding(x+dx,z+dz))
	return high


## The top of a corner post at the foot, for the patches around it: they lie far enough apart to let
## its tip through between them. -INF anywhere else.
func _post(x:float,z:float)->float:
	if absf(x)<_side_at[0 if x<0. else 1]-.2 or z<_foot_at-.2:return -INF
	var high:=-INF
	for i in range(-3,4):
		for j in range(-3,4):high=maxf(high,_bedding(x+i*PITCH,z+j*PITCH))
	return high if high>_across(_foot_at-.2)+.02 else -INF


## Where the patch `i` across lies: its x and how far it has fallen over the side.
func _lane(i:int)->Vector2:
	var s:=i*2./STEPS-1.
	var k:=0 if s<0. else 1
	var free:=_side_out[k]>0.
	var reach:=_side_at[k]+(HANG if free else -.01)
	var along:=absf(s)*reach
	if along<=_side_at[k]:return Vector2(s*reach,0.)
	var out:=maxf(.02,_side_out[k]-_side_at[k])
	var over:=along-_side_at[k]
	return Vector2(signf(s)*_side_out[k],sqrt(maxf(.0009,over*over-out*out))) if over>out else Vector2(signf(s)*(_side_at[k]+over),.03)


func _rise(at:Vector2,near:Dictionary,radii:Dictionary,base:float,skip:=-1)->float:
	var y:=base
	for id:int in near:
		if id==skip:continue
		var p:Vector3=near[id]
		var r:float=radii[id]
		var dx:=p.x-at.x
		var dz:=p.z-at.y
		var fall:=dx*dx/((r+.237)*(r+.237))+dz*dz/((r+.276)*(r+.276))
		# Someone standing over the bed, or still on the way down, is not under it.
		if fall<1.:y=maxf(y,lerpf(base,p.y+r+.017,sqrt(1.-fall)*(1.-smoothstep(.2,.32,p.y))))
	return minf(y,.57)


func _drape(rest:Node,dt:float)->void:
	var u:=smoothstep(0.,1.,amount)
	var moving:=amount>0. and amount<1.
	var sample:=_deadline<=0. or moving
	if _frozen and not sample:
		_deadline-=dt
		return
	var shift:=_frame.affine_inverse()*rig.global_transform
	var neutral:=shift.affine_inverse()
	var changed:=0.
	# The last three rows go over his shoes and down behind them.
	var toe:=_foot_at
	if _foot_free:
		for ankle:int in _toes:
			if _pad.has(_toes[ankle]):toe=maxf(toe,_pad[_toes[ankle]].z)
		toe=minf(toe,_foot_at+.27)
	var turn:=toe if _foot_free else _foot_at-.02
	for ix in _joints.size():
		var j:=ix/(STEPS+1)
		var i:=ix%(STEPS+1)
		var lane:=_lane(i)
		var x:=lane.x
		var edge:=_hem
		if _near.has(_brow):
			var face:Vector3=_near[_brow]
			var away:=1.-smoothstep(.13,.45,absf(x-face.x)/_other_scale)
			edge=maxf(edge,lerpf(_hem,minf(_limit-.24,face.z+.195*_other_scale),away))
		var tail_rows:=2 if _foot_free else 0
		var z:=0.
		if j<=ROWS-tail_rows:z=lerpf(lerpf(turn-.29,edge,u),turn,float(j)/(ROWS-tail_rows))
		else:z=turn+(.095 if j==ROWS-1 else .11)*_scale
		if sample:
			var span:=minf(z,turn)
			var ground:=_floor_at(x if lane.y==0. else signf(x)*(_side_at[0 if x<0. else 1]-.02),span)
			if ground==-INF:ground=_floor_at(0.,_foot_at-.05)-.06
			var at:=Vector2(x,span)
			var high:=_rise(at,_pad,_worn,ground+LIE)
			if not _near.is_empty():high=_rise(at,_near,_coat,high,_brow)
			if not _locks.is_empty():high=_rise(at,_locks,_tail,high)
			if lane.y>0.:high=ground+LIE-lane.y+(high-ground-LIE)*.35
			var loft:float=(.082 if j%2 else .033)*(1.-u)+.026*sin(PI*u)
			if j>ROWS-tail_rows:
				var low:=minf(high-.19,_floor_at(0.,_foot_at-.05)-.06)
				var beyond:=_floor_at(x,z)
				high=maxf(lerpf(high,low,.42 if j==ROWS-1 else 1.),beyond+LIE if beyond>-INF else -INF)
				loft=0.
			elif j==ROWS-tail_rows or lane.y>0.:loft*=.3
			# Whatever stands up inside the hanging part (a corner post) stays under it too.
			var post:=_post(x,z)
			if post>-INF:high=maxf(high,post+LIE+.02)
			elif _bedding(x,z)>-INF:high=maxf(high,_bedding(x,z)+LIE)
			_next[ix]=high+loft
		var y:=lerpf(_y[ix],_next[ix],1. if dt<=0. else 1.-exp(-dt*23.))
		changed=maxf(changed,absf(y-_y[ix]))
		if moving or sample or absf(y-_y[ix])>.00008:
			_y[ix]=y
			var index:=_joints[ix]
			var wanted:=Vector3(x,y,z)
			# Each patch bone has an independent translation. Transform
			# through the model wrapper used by the scene importer.
			var root:=rig.get_bone_parent(index)
			if root<0:rig.set_bone_pose_position(index,neutral*wanted)
			else:rig.set_bone_pose_position(index,(shift*rig.get_bone_global_pose(root)).affine_inverse()*wanted)
	if sample:_deadline=.067 if amount>0. or rest.amount<1. else .22
	_deadline-=dt
	_frozen=changed<.00008 and not moving


func release()->void:
	_on=false
	if is_instance_valid(_body) and _body.skeleton_updated.is_connected(_person_pose):_body.skeleton_updated.disconnect(_person_pose)
	_company(null)
	if is_instance_valid(cover):
		cover.hide()
		cover.queue_free()
	cover=null
	rig=null
