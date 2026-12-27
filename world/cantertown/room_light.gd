extends Timer
## One rig per furnished home. Window reveals own a small number of spots
## while the sconces, table lamps and pendants keep their physical switches.
const VIEW:=preload("res://world/player_view.gd")
const ROOM:=preload("res://world/cantertown/interior.gdshader")
const WALL:=1<<16 # the existing indoor layer, excluded from street lamps
const COUNTS:=[1,2,3,4,5]
const SHADOWS:=[0,0,1,2,3]
const SHAFTS:=[0,0,0,1,2]
const LIGHT_RANGE:=10.
static var _paint:ShaderMaterial
var lamps:Array[Dictionary]=[]
var apertures:Array[Dictionary]=[]
var beams:Array[SpotLight3D]=[]
var sockets:Node3D
var address:Node3D
var both_sides:Array[MeshInstance3D]=[]
var windows:Array[MeshInstance3D]=[]
var enclosed:=false
var sun_angle:=Vector3.INF
var clock:Node
var quality:Node
const REFRESH_SECONDS:=.138
var tier:=-1
var last:=Vector3.INF
var day:=-1.
var dirty:=true


static func paint()->ShaderMaterial:
	if not _paint:
		_paint=ShaderMaterial.new()
		_paint.shader=ROOM
		_paint.set_shader_parameter("indoors",true)
		# Wallpaper of the show look (v0.5.1): four patterns and the frieze of swags, see house_surface.gdshaderinc.
		_paint.set_shader_parameter("show_papers",load("res://world/cantertown/show_papers.res"))
		_paint.set_shader_parameter("show_frieze",load("res://world/cantertown/show_frieze.res"))
	return _paint

func install(home:Node3D,room:Node,residence:Node3D)->void:
	address=residence
	name="WindowLight"
	home.add_child(self)
	sockets=home
	clock=room.clock
	quality=get_node_or_null("/root/Quality")
	for mesh:MeshInstance3D in home.find_children("*","MeshInstance3D",true,false):
		if mesh.material_override or not mesh.mesh or mesh.mesh.get_surface_count()==0:continue
		var material:=mesh.get_active_material(0) as ShaderMaterial
		if not material:continue
		if mesh.name=="Outside" or (mesh.name.begins_with("Door_") and room.rows.get(str(mesh.name),{}).get("exterior",false)):
			# The indoor face of a perimeter wall lives on the same mesh as
			# the limewashed street face. A swinging door has both faces too.
			both_sides.append(mesh)
			continue
		if material.get_shader_parameter("indoors")!=true:continue
		mesh.material_override=paint()
		mesh.layers=WALL
		mesh.gi_mode=GeometryInstance3D.GI_MODE_DISABLED
	for id:String in room.rows:
		var row:Dictionary=room.rows[id]
		var at:Node3D=room.items[id]
		match str(row.action):
			"lamp","pendant","lamp_table":
				var lamp:=at.get_node_or_null("Bulb") as OmniLight3D
				if not lamp:continue
				if row.action=="lamp":
					# Small luminous porch housings sit against the wall.
					# Keep their light and switch without an opaque cast.
					if quality != null and quality.get("xr_mode")==false:
						for part:Dictionary in room.parts[id]:
							var housing:=part.node as MeshInstance3D
							if housing and housing.get_aabb().get_longest_axis_size()<.85:
								housing.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					continue
				var ceiling:bool=row.action=="pendant"
				if ceiling:
					lamp.position.y=-.259
					# Glass shades transmit light. An opaque shadow map of the
					# shade itself would draw a large black disc on the ceiling.
					for part:Dictionary in room.parts[id]:
						part.node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				lamp.omni_range=3.89 if ceiling else 2.72
				lamp.omni_attenuation=1.58 if ceiling else 1.51
				lamp.light_color=Color("ffcf9c") if ceiling else Color("ffbd80")
				lamp.distance_fade_begin=6.1
				lamp.distance_fade_length=3.5
				lamp.light_bake_mode=Light3D.BAKE_DISABLED
				lamp.shadow_normal_bias=.081
				lamp.shadow_bias=.057
				lamp.shadow_blur=1.48
				lamp.shadow_opacity=.81
				lamp.visibility_changed.connect(_changed)
				lamps.append({"light":lamp,"watts":.858 if ceiling else .583,"priority":0.})
			"window":
				# Record the opening before the sash can move. Both sides
				# of the casement open about the same stationary jamb.
				for part:Dictionary in room.parts[id]:
					if part.kind=="pane":windows.append(part.node)
				var pivot:=at.transform
				if room.active(id):
					var v:Array=row.p
					pivot=Transform3D(Basis(Vector3.UP,row.angle),Vector3(v[0],v[2],-v[1]))
				var normal:Vector3=pivot.basis.z.normalized()
				var center:=pivot*Vector3(row.width*.5,row.height*.659,-.189)
				var angle:Vector3=(-normal+Vector3.DOWN*.553).normalized()
				var aperture:=clampf(float(row.height)*float(row.width)*.386,.38,1.27)
				apertures.append({"at":center,"normal":normal,"dir":angle,"area":aperture,"score":0.,"slot":-1})
	# Flames are moving pieces. Parenting the light to the flame keeps
	# the physical source in sync with ignition, cooking and extinction.
	for id:String in room.parts:
		if room.rows[id].action not in ["hearth","hob"]:continue
		for piece:Dictionary in room.parts[id]:
			if piece.get("action")!="fire":continue
			var fire:=OmniLight3D.new()
			fire.name="Firelight"
			fire.light_bake_mode=Light3D.BAKE_DISABLED
			fire.light_color=Color("ff994e")
			fire.light_energy=.56 if room.rows[id].action=="hearth" else .238
			fire.omni_range=2.75 if room.rows[id].action=="hearth" else 1.66
			fire.position=Vector3(0.,.226,.142)
			fire.distance_fade_enabled=true
			fire.distance_fade_begin=4.
			fire.distance_fade_length=2.8
			piece.node.add_child(fire)
			break
	if str(room.addr).begins_with("cantertown:") and room.name==&"Fittings" and not preload("res://world/perf/try_switch.gd").off("fitting_shadows"):
		_remember_shadows(room)
	process_callback=Timer.TIMER_PROCESS_PHYSICS
	timeout.connect(refresh)
	start(REFRESH_SECONDS)
	refresh()

func _changed()->void:
	if dirty:return
	dirty=true
	# Combine switches changed together without waiting for the next camera sample.
	refresh.call_deferred()

func refresh()->void:
	if not is_inside_tree() or is_queued_for_deletion():return
	var camera:=VIEW.camera(self)
	if not camera:
		if not _casting:_shadows(true,Vector3.ZERO)
		return
	var next:=clampi(int(quality.preset),0,4) if quality else 2
	var eye:=sockets.to_local(camera.global_position)
	var sun:float=clock.daylight() if clock else 1.
	var direction:Vector3=clock.sun_direction() if clock else Vector3.UP
	var indoors:bool=address.contains(camera.global_position,true)
	if not _furniture.is_empty():_shadows(indoors or camera.get_viewport().use_xr,eye)
	if not dirty and next==tier and indoors==enclosed and eye.distance_squared_to(last)<.168*.168 and absf(day-sun)<.016 and direction.distance_squared_to(sun_angle)<.0025:return
	sun_angle=direction
	tier=next
	day=sun
	last=eye
	dirty=false
	var position:=camera.global_position
	if enclosed!=indoors:
		enclosed=indoors
		for piece:MeshInstance3D in both_sides:
			piece.material_override=paint() if enclosed else null
			piece.layers=WALL if enclosed else 1
		for pane:MeshInstance3D in windows:
			pane.set_instance_shader_parameter("in_house",1. if enclosed else 0.)
	var budget:int=SHADOWS[tier] if indoors else 0
	for entry:Dictionary in lamps:
		var light:OmniLight3D=entry.light
		var delta:=light.global_position-position
		# A high ceiling in the stairwell can reach a landing. Illumination
		# on the next full floor drops out before it can leak upward.
		var level:=1.-smoothstep(1.31,2.713,absf(delta.y-.612))
		var value:=float(entry.watts)*level*(1.-.63*day)
		light.light_energy=value if delta.length_squared()<LIGHT_RANGE*LIGHT_RANGE else 0.
		entry.priority=delta.length_squared()-(1.936 if light.shadow_enabled else 0.) if light.visible and value>.1 else INF
	lamps.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return a.priority<b.priority)
	for entry:Dictionary in lamps:
		var lamp:OmniLight3D=entry.light
		var casts:bool=entry.priority<23.04 and budget>0
		if lamp.shadow_enabled!=casts:lamp.shadow_enabled=casts
		if casts:budget-=1
	_sunlight(eye,indoors)

func _new_ray()->SpotLight3D:
	var source:=SpotLight3D.new()
	source.name="Daylight"+str(beams.size())
	source.light_bake_mode=Light3D.BAKE_DISABLED
	source.light_volumetric_fog_energy=.0
	source.spot_range=5.899
	source.spot_angle=55.5
	source.spot_angle_attenuation=.946
	source.spot_attenuation=1.41
	source.shadow_normal_bias=.082
	source.shadow_bias=.063
	source.shadow_blur=1.783
	source.shadow_opacity=.847
	source.distance_fade_enabled=true
	source.distance_fade_begin=5.4
	source.distance_fade_length=3.47
	sockets.add_child(source)
	beams.append(source)
	return source

func _sunlight(eye:Vector3,indoors:bool)->void:
	var count:int=COUNTS[tier]
	var available:int=SHAFTS[tier] if indoors else 0
	var sun:Vector3=sockets.global_basis.inverse()*sun_angle
	var golden:float=clock.golden_amount() if clock else .0
	for w:Dictionary in apertures:
		var delta:Vector3=eye-w.at
		var side:float=w.normal.dot(delta)
		w.score=INF
		if delta.length_squared()>8.964*8.964 or absf(delta.y) > 2.74 or side>1.811:continue
		var target:Vector3=w.at+w.dir*1.471
		var share:=maxf(0.,w.normal.dot(sun))
		w.score=target.distance_squared_to(eye)+3.*delta.y*delta.y-share*3.472-(1.94 if w.slot>=0 else .0)
	apertures.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return a.score<b.score)
	var j:=0
	for w:Dictionary in apertures:
		w.slot=-1
		if w.score>=INF or j>=count:continue
		w.slot=j
		var shaft:SpotLight3D=beams[j] if j<beams.size() else _new_ray()
		var share:=maxf(0.,w.normal.dot(sun))
		var intensity:=lerpf(.139,1.474+share*1.992,day)*float(w.area)
		var floor_gain:=1.-smoothstep(1.689,2.61,absf(w.at.y-eye.y-.142))
		shaft.light_color=Color("96aeff").lerp(Color("deebff"),day).lerp(Color("ffb571"),share*golden)
		shaft.light_energy=intensity*floor_gain
		var frame:=Transform3D(Basis.looking_at(w.dir,Vector3.UP),w.at)
		if not shaft.transform.is_equal_approx(frame):shaft.transform=frame
		shaft.visible=shaft.light_energy>.01
		shaft.shadow_enabled=shaft.visible and j<available
		j+=1
	while j<beams.size():
		beams[j].hide()
		beams[j].shadow_enabled=false
		j+=1

## Closed homes already have walls, floor slabs, roof and the fixed
## structural fitout. The enclosed cabinetry and furnishings can omit a shadow. Their visible
## meshes and lit panes stay in place. The room and sun rigs keep using
## the same occupancy sample, including after a teleport or passage.
var _furniture:Array[MeshInstance3D]=[]
var _openings:Array[Node3D]=[]
var _shut:Array[Transform3D]=[]
var _casting:=true

func _remember_shadows(room:Node)->void:
	var cabinet:=sockets.get_node_or_null("Cabinetry") as MeshInstance3D
	if cabinet and cabinet.layers==WALL and cabinet.material_override==_paint and cabinet.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
		_furniture.append(cabinet)
	for id:String in room.rows:
		var row:Dictionary=room.rows[id]
		var exterior:bool=row.get("exterior",false)
		if row.action=="window" or (row.action=="door" and exterior):
			# Keep the rest transform even when this session starts with a
			# window open. A moving sash or swinging leaf is not closed.
			var body:Node3D=room.items[id]
			_openings.append(body)
			var p:Array=row.p
			_shut.append(Transform3D(Basis(Vector3.UP,row.angle),Vector3(p[0],p[2],-p[1])))
			continue
		if exterior or row.action in ["shutter","lamp"]:continue
		for part:Dictionary in room.parts[id]:
			var mesh:=part.node as MeshInstance3D
			if mesh==null or mesh.layers!=WALL or mesh.material_override!=_paint:continue
			if mesh.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
				_furniture.append(mesh)

func _shadows(inside:bool,eye:Vector3)->void:
	var want:=inside or _openings.is_empty()
	if not want:
		for i in _openings.size():
			var leaf:=_openings[i]
			if not is_instance_valid(leaf) or not leaf.transform.is_equal_approx(_shut[i]) or eye.distance_squared_to(_shut[i].origin)<9.:
				want=true
				break
			if leaf.has_meta("movement"):
				var motion:=leaf.get_meta("movement") as Tween
				if motion and motion.is_valid():
					want=true
					break
	if want==_casting:return
	_casting=want
	for mesh in _furniture:
		if not is_instance_valid(mesh):continue
		if mesh.cast_shadow in [GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,GeometryInstance3D.SHADOW_CASTING_SETTING_ON]:
			mesh.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON if want else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
