extends RefCounted
## A circle requires a cleared ring, a way into it and an exit. Checking
## only the straight line to a random landing can produce a flight with
## no turn at all, or a turn low between buildings during the descent.
const HEIGHTS:=[6.,10.,15.,22.,31.]
const SEGMENTS:=24
const SIDES:=[0,1,-1,2,-2,3,-3,4]


## The level-flight ground check intentionally leaves room under the
## feet. A banking pony swings her capsule *below* that clearance. Pad
## both sides of the cruise sweep, including the arc between chords.
static func in_air(flight:RefCounted,a:Vector3,b:Vector3,arc:=0.)->bool:
	var pad:float=.38*flight.pony.body_scale+arc
	var down:=Vector3.DOWN*pad
	return flight.clear_segment(a+down,b+down,pad)


static func clear_ring(flight:RefCounted,centre:Vector3,radius:float)->bool:
	var previous:=centre+Vector3.RIGHT*radius
	# A swept chord alone misses the outside of the arc.
	var extra:=radius*(1.-cos(PI/SEGMENTS))+.06
	for k in range(1,SEGMENTS+1):
		var angle:=TAU*float(k)/SEGMENTS
		var point:=centre+Vector3(cos(angle),0,sin(angle))*radius
		if not in_air(flight,previous,point,extra):return false
		previous=point
	return true


static func plan(flight:RefCounted,pony:CharacterBody3D,centre:Vector3)->Dictionary:
	if not centre.is_finite():return {}
	var start:Vector3=flight.landing_surface(pony.global_position,true)
	if not start.is_finite():return {}
	var scale:float=pony.body_scale
	var radial:=(start-centre).slide(Vector3.UP)
	var radius:=clampf(radial.length(),4.*scale,6.*scale)
	var phase:=atan2(radial.z,radial.x) if radial.length()>.1 else 0.
	var exit_angle:=phase+.62+TAU*1.25
	var exit_dir:=Vector3(cos(exit_angle),0,sin(exit_angle))
	# Keep the original point of interest. The altitude can change.
	for rise:float in HEIGHTS:
		var height:=maxf(start.y,centre.y)+rise*scale
		var up:=Vector3(start.x,height,start.z)
		if not flight.clear_segment(start,up):break
		var focus:=Vector3(centre.x,height,centre.z)
		if not clear_ring(flight,focus,radius):continue
		var join:=focus+Vector3(cos(phase+.62),0,sin(phase+.62))*radius
		if not in_air(flight,up,join,.18):continue
		var exit:=focus+exit_dir*radius
		# Descend on the same side as the end of the orbit where possible.
		for side:int in SIDES:
			var probe:=centre+exit_dir.rotated(Vector3.UP,side*PI/4.)*3.8*scale
			probe.y=start.y
			var land:Vector3=flight.landing_surface(probe)
			if not land.is_finite() or pony._indoors(land):continue
			var over:=Vector3(land.x,height,land.z)
			if not in_air(flight,exit,over,.12) or not flight.clear_segment(over,land):continue
			if not flight.clear_segment(up,over):continue
			return {"land":land,"radius":radius,"up":up,"over":over,
				"altitude":(height-maxf(start.y,land.y))/scale}
	return {}
