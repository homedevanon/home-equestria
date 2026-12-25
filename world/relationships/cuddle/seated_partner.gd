extends RefCounted
## Make room before the weight arrives. The desktop animation retains
## authority over the pelvis, and the two-bone leg IK keeps its lengths.
## The seated character can still look, reach, take an object and stand.
var seat:Node3D
var player:Node3D
var floor_y:=0.
var amount:=0.
var cheek:=false
var scale:=1.
var near:=0.
var bench:=false
var cradle:=0.
var height:=0.
var incline:=0.
var guest_scale:=1.


func place(an:Node3D)->void:
	if amount<=0. or not is_instance_valid(seat) or an._motion.seated<.62:return
	if not is_instance_valid(player) or player.get("seat")!=seat:return
	var xf:=seat.global_transform.orthonormalized()
	var ik:Node=an._body_ik
	var hints:Dictionary=ik.knee_hints
	for i in 2:
		var side:="left" if i==0 else "right"
		var sign_x:=1. if i>0 else -1.
		var foot:Node3D=an._left_foot if i==0 else an._right_foot
		var anchor:=xf*Vector3(sign_x*(.187 if cheek else .131)*scale,0.,-.331*scale)
		anchor.y=floor_y+.119*scale
		var marker:=xf*Vector3(sign_x*(.138 if cheek else .075)*scale,.09*scale,-.437*scale)
		# The untracked foot slides back under its knee, out of the
		# way of the last forward step. Keep a little lift on the move.
		var w:=smoothstep(.0,.87,amount) if i==0 else smoothstep(.13,1.,amount)
		foot.global_position=foot.global_position.lerp(anchor,w)+Vector3.UP*(sin(w*PI)*.022*scale)
		var hint:Vector3=hints.get(side,marker)
		hints[side]=hint.lerp(marker,w)
	ik.knee_hints=hints


func resting_hand(side:String,normal:Transform3D)->Transform3D:
	if not is_instance_valid(seat) or not is_instance_valid(player) or player.get("seat")!=seat or amount<=0.:return normal
	var xf:=seat.global_transform.orthonormalized()
	var s:=1. if side=="right" else -1.
	var outer:=cheek and near*s>0.
	var position:=Vector3(s*(.286 if outer else .234),.166,-.143)
	var z:=Vector3(-.19*s,.23,1.).normalized()
	var up:=Vector3.UP*s
	if bench:
		# Clear the landing, then support the far shoulder from
		# underneath while the other palm settles on her back.
		var welcome:=Vector3(s*.265,.117,-.155)
		if outer:
			welcome=Vector3(s*.055,.331,-.193)
			z=Vector3(s*.876,-.162,.314).normalized()
		var rest:=Vector3(s*.283,.196,-.307)
		var hand:=Vector3(-s*.17,.02,1.)
		if outer:
			rest=Vector3(s*.017,.404,-.278)
			hand=Vector3(s*.815,.105,.587)
		# The exposed back rises more than the supported shoulder
		# as size changes. Stay with the surface as the player leans.
		var ratio:=guest_scale/scale
		rest.y+=height/scale+(rest.y-.154)*(ratio-1.)+incline*rest.x
		rest.x*=ratio
		if not outer:rest.z+=.029*(1.-ratio)
		var t:=smoothstep(.13 if outer else .0,1.,cradle)
		position=welcome.lerp(rest,t)
		if outer:position.y+=.092*sin(t*PI)
		z=z.lerp(hand.normalized(),t).normalized()
		if not outer:up=up.rotated(z,-s*2.42*t)
	var x:=up.slide(z).normalized()
	var local:=Transform3D(Basis(x,z.cross(x),z),position*scale)
	return normal.orthonormalized().interpolate_with(xf*local,smoothstep(0.,1.,amount))
