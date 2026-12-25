extends Node3D
## The rainbow water of Cloudsdale: the stream that comes down through the city, the falls over its
## edge and the lake on the ground below. It can be seen from Horseville, so it stays
## while the zone comes and goes. All places are in rainbow.json, relative to the city's root.
const PLAN:="res://world/cloudsdale/rainbow.json"
const FALL:=preload("res://world/cloudsdale/rainbow_fall.gdshader")
const RUN:=preload("res://world/cloudsdale/rainbow_run.gdshader")
const MIST:=preload("res://world/cloudsdale/rainbow_mist.gdshader")
const ROAR:="res://world/audio/soundscape/fountain.ogg"
## The bed of the lake is cut into the ground where the plan says. A city this far from there has no lake.
const SLACK:=30.
const ROUND:=14
const ROWS:=46
const VOICES:=3
const SILENT:=-50.
var plan:Dictionary={}
var root:=Vector3.ZERO
var lake:MeshInstance3D
var _water:ShaderMaterial
var _bound:=false
## What is seen from far away and mixes the haze itself.
var _hazy:Array[ShaderMaterial]=[]
## Where a fall can be heard: [place, loudness in dB, reach in metres, pitch].
var _spots:Array[Array]=[]
var _voices:Array[AudioStreamPlayer3D]=[]
var _at:PackedInt32Array=[]

func open(from:Vector3)->bool:
	var raw:Variant=JSON.parse_string(FileAccess.get_file_as_string(PLAN)) if FileAccess.file_exists(PLAN) else null
	if not raw is Dictionary:return false
	plan=raw
	root=from
	position=from
	if Vector2(from.x-float(plan.root[0]),from.z-float(plan.root[2])).length()>SLACK:
		push_warning("[cloudsdale] the city moved and its rainbow lake did not, no falls are shown")
		return false
	# Whatever is in this group keeps its own range on every tier.
	add_to_group("landscape")
	_make_falls()
	_make_stream()
	_make_lake()
	_make_voices()
	_haze()
	var beat:=Timer.new()
	beat.wait_time=.5
	beat.autostart=true
	beat.timeout.connect(_beat)
	add_child(beat)
	return true

static func _v(raw:Array)->Vector3:
	return Vector3(float(raw[0]),float(raw[1]),float(raw[2]))

## The lake's surface, in the city's frame.
func level()->float:
	return float(plan.lake.level)-root.y

func _floor_of(row:Dictionary)->float:
	return float(row.get("to",level()))

func _show(mesh:Mesh,look:Material,label:String)->MeshInstance3D:
	var one:=MeshInstance3D.new()
	one.name=label
	one.mesh=mesh
	one.material_override=look
	one.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	one.gi_mode=GeometryInstance3D.GI_MODE_DISABLED
	add_child(one)
	return one

func _many(mesh:Mesh,shader:Shader,label:String,places:Array[Transform3D],forms:Array[Color],box:AABB,order:=0,more:Array[Color]=[])->ShaderMaterial:
	var many:=MultiMesh.new()
	many.transform_format=MultiMesh.TRANSFORM_3D
	many.use_custom_data=true
	many.use_colors=not more.is_empty()
	many.mesh=mesh
	many.instance_count=places.size()
	for i:int in places.size():
		many.set_instance_transform(i,places[i])
		many.set_instance_custom_data(i,forms[i])
		if many.use_colors:many.set_instance_color(i,more[i])
	var look:=ShaderMaterial.new()
	look.shader=shader
	look.render_priority=order
	var one:=MultiMeshInstance3D.new()
	one.name=label
	one.multimesh=many
	one.material_override=look
	one.custom_aabb=box
	one.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	one.gi_mode=GeometryInstance3D.GI_MODE_DISABLED
	add_child(one)
	return look

static func _built(at:PackedVector3Array,normal:PackedVector3Array,uv:PackedVector2Array,uv2:PackedVector2Array,index:PackedInt32Array)->ArrayMesh:
	var rows:=[]
	rows.resize(Mesh.ARRAY_MAX)
	rows[Mesh.ARRAY_VERTEX]=at
	rows[Mesh.ARRAY_NORMAL]=normal
	rows[Mesh.ARRAY_TEX_UV]=uv
	if not uv2.is_empty():rows[Mesh.ARRAY_TEX_UV2]=uv2
	rows[Mesh.ARRAY_INDEX]=index
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,rows)
	return mesh

## A sheet of rows and columns. face: +1 or -1, whichever turns it to the side one looks at.
static func _sheet(rows:int,columns:int,face:int)->PackedInt32Array:
	var index:=PackedInt32Array()
	for r:int in rows-1:
		for c:int in columns-1:
			var a:=r*columns+c
			var b:=a+1
			var d:=a+columns
			index.append_array([a,b,d,b,d+1,d] if face>0 else [a,d,b,b,d,d+1])
	return index

# ---- falls ----

## One round strand of length 1. rainbow_fall.gdshader gives each fall its own shape.
static func _strand()->ArrayMesh:
	var at:=PackedVector3Array()
	var normal:=PackedVector3Array()
	var uv:=PackedVector2Array()
	for r:int in ROWS:
		# Three rows are still inside the cloud. Below the lip the rows lie close together first.
		var v:=float(r-3)/3. if r<3 else pow(float(r-3)/float(ROWS-4),1.8)
		for c:int in ROUND+1:
			var turn:=TAU*c/ROUND
			at.append(Vector3(cos(turn),-v,sin(turn)))
			normal.append(Vector3(cos(turn),0.,sin(turn)))
			uv.append(Vector2(float(c)/ROUND,v))
	return _built(at,normal,uv,PackedVector2Array(),_sheet(ROWS,ROUND+1,1))

func _make_falls()->void:
	var places:Array[Transform3D]=[]
	var forms:Array[Color]=[]
	var winds:Array[Color]=[]
	var spray:Array[Transform3D]=[]
	var clouds:Array[Color]=[]
	var box:=AABB(_v(plan.falls[0].lip),Vector3.ZERO)
	for row:Dictionary in plan.falls:
		var lip:=_v(row.lip)
		var out:=deg_to_rad(float(row.out))
		var outward:=Vector3(cos(out),0.,sin(out))
		var drop:=lip.y-_floor_of(row)
		if drop<=1.:continue
		places.append(Transform3D(Basis(Vector3.UP.cross(-outward).normalized(),Vector3.UP,-outward),lip))
		forms.append(Color(float(row.top),float(row.width),float(row.throw),drop))
		winds.append(Color(float(row.get("wisp",0.)),float(row.get("bend",0.)),0.))
		var land:=Vector3(float(row.land[0]),_floor_of(row),float(row.land[1]))
		box=box.expand(lip).expand(land)
		# A thin one is mist before it gets down.
		if row.has("wisp"):continue
		_mist(land,float(row.width),spray,clouds,not row.has("to"))
		_hear(land,float(row.width),drop)
		# Up in the streets one stands beside the lip of the great one.
		if str(row.name)=="stream":_spots.append([lip,-9.,75.,.72])
	_hazy.append(_many(_strand(),FALL,"Falls",places,forms,box.grow(110.),0,winds))
	var card:=QuadMesh.new()
	# After the lake, which the mist stands on.
	_many(card,MIST,"Mist",spray,clouds,box.grow(80.),1)

func _mist(at:Vector3,wide:float,places:Array[Transform3D],forms:Array[Color],great:bool)->void:
	var seed_:=fposmod(at.x*.137+at.z*.219,1.)
	var low:=Vector2(wide*1.5+7.,wide*.5+5.) if great else Vector2(wide*1.3+1.5,wide*.35+1.2)
	var high:=Vector2(wide*2.4+16.,wide*1.1+15.) if great else Vector2(wide*1.9+3.,wide*.8+2.5)
	for i:int in 4:
		var size:=low if i<2 else high
		var shift:=Vector3(cos(seed_*TAU+i*2.4),0.,sin(seed_*TAU+i*2.4))*wide*.22
		places.append(Transform3D(Basis.IDENTITY,at+shift+Vector3.DOWN*.6))
		forms.append(Color(size.x*(1.+.12*sin(i*5.+seed_*9.)),size.y,fposmod(seed_+i*.27,1.),(.8 if i<2 else .32)*(1. if great else .7)))

# ---- the stream through the city ----

func _make_stream()->void:
	var lift:=float(plan.stream.lift)
	var at:=PackedVector3Array()
	var normal:=PackedVector3Array()
	var uv:=PackedVector2Array()
	var uv2:=PackedVector2Array()
	var index:=PackedInt32Array()
	for reach:Dictionary in plan.stream.reaches:
		var first:=at.size()
		var columns:int=reach.points[0].size()-5
		var run:=0.
		var before:=Vector3.INF
		for i:int in reach.points.size():
			var p:Array=reach.points[i]
			var wide:=float(p[2])
			var middle:=Vector3(float(p[0]),float(p[5+columns/2]),float(p[1]))
			# A wide place is a slow one.
			if before.is_finite():run+=middle.distance_to(before)/clampf(7./sqrt(wide),1.4,5.)
			before=middle
			var side:=Vector3(float(p[3]),0.,float(p[4]))
			# White water where it has just landed, and before it goes over the edge.
			var end:=minf(i,reach.points.size()-1-i)
			for c:int in columns:
				var a:=float(c)/(columns-1)
				var spot:=middle+side*wide*(a-.5)
				spot.y=float(p[5+c])+lift*(1.-.7*pow(absf(a*2.-1.),3.))
				at.append(spot)
				normal.append(Vector3.UP)
				uv.append(Vector2(a,run))
				uv2.append(Vector2(wide,.62*exp(-end*.55)))
		var sheet:=_sheet(reach.points.size(),columns,-1)
		for i:int in sheet.size():sheet[i]+=first
		index.append_array(sheet)
	var look:=ShaderMaterial.new()
	look.shader=RUN
	var stream:=_show(_built(at,normal,uv,uv2,index),look,"Stream")
	stream.visibility_range_end=900.
	_hazy.append(look)

# ---- the lake ----

func _make_lake()->void:
	var middle:=Vector3(float(plan.root[0])+float(plan.lake.centre[0])-root.x,level(),float(plan.root[2])+float(plan.lake.centre[1])-root.z)
	var shore:Array=plan.lake.shore
	var lands:=PackedVector3Array()
	for row:Dictionary in plan.falls:
		if not row.has("to") and not row.has("wisp"):lands.append(Vector3(float(row.land[0])-middle.x,float(row.width)*.62,float(row.land[1])-middle.z))
	const RINGS:=16
	var at:=PackedVector3Array()
	var normal:=PackedVector3Array()
	var uv:=PackedVector2Array()
	var uv2:=PackedVector2Array()
	for r:int in RINGS:
		for c:int in shore.size()+1:
			var turn:=TAU*c/shore.size()
			var edge:=float(shore[c%shore.size()])
			# The last ring lies under the bank.
			var far:=edge*float(r)/(RINGS-2) if r<RINGS-1 else edge+5.
			var spot:=Vector3(cos(turn)*far,0.,sin(turn)*far)
			var ring:=INF
			for land:Vector3 in lands:ring=minf(ring,Vector2(spot.x-land.x,spot.z-land.z).length()-land.y)
			at.append(spot)
			normal.append(Vector3.UP)
			uv.append(Vector2(spot.x,spot.z)*.16)
			uv2.append(Vector2(ring,0.))
	var mesh:=_built(at,normal,uv,uv2,_sheet(RINGS,shore.size()+1,-1))
	_water=WorldWater.surface(false)
	_water.set_shader_parameter("rainbow",1.)
	_water.set_shader_parameter("reflection_strength",.19)
	_water.set_shader_parameter("foam_strength",.35)
	lake=_show(mesh,_water,"RainbowLake")
	lake.position=middle
	# The walk grid, the grass, the wading and the sound of the water's edge all go by this group and body.
	lake.add_to_group("navigation_water")
	var body:=StaticBody3D.new()
	body.name="RainbowLakeDepth"
	body.collision_layer=WorldWater.WATER_MASK
	body.collision_mask=0
	var shape:=CollisionShape3D.new()
	shape.shape=mesh.create_trimesh_shape()
	body.add_child(shape)
	lake.add_child(body)
	_bind()

## The live waves and the rain belong to the world's water, which can come later than the city.
func _bind()->void:
	if _bound or not is_instance_valid(WorldWater.instance):return
	WorldWater.instance.bind_surface(_water)
	_bound=true

## The falls stay a little coloured in weather that hides the hills, so they fog themselves.
func _haze()->void:
	if not is_inside_tree():return
	var air:=get_world_3d().environment
	if air==null:return
	var tint:=air.fog_light_color.srgb_to_linear()*air.fog_light_energy
	var veil:=Vector4(tint.r,tint.g,tint.b,air.fog_density if air.fog_enabled else 0.)
	var span:=Vector3(air.fog_depth_begin,air.fog_depth_end,air.fog_depth_curve)
	for look:ShaderMaterial in _hazy:
		look.set_shader_parameter("rb_haze",veil)
		look.set_shader_parameter("rb_haze_span",span)

# ---- what one hears ----

func _hear(at:Vector3,wide:float,drop:float)->void:
	var size:=clampf((wide-2.)/22.,0.,1.)
	if drop>200.:_spots.append([at+Vector3.UP*3.,lerpf(-9.,2.,size),lerpf(150.,420.,size),lerpf(.92,.56,size)])
	else:_spots.append([at+Vector3.UP,-17.+minf(drop,40.)*.12,lerpf(30.,60.,size)+drop*.3,lerpf(1.,.8,size)])

func _make_voices()->void:
	if not ResourceLoader.exists(ROAR):return
	var stream:=(load(ROAR) as AudioStream).duplicate() as AudioStream
	if stream is AudioStreamOggVorbis:(stream as AudioStreamOggVorbis).loop=true
	for i:int in VOICES:
		var one:=AudioStreamPlayer3D.new()
		one.name="Roar%d"%i
		one.bus="WorldAmbience" if AudioServer.get_bus_index("WorldAmbience")>=0 else "Ambience" if AudioServer.get_bus_index("Ambience")>=0 else "Master"
		one.stream=stream
		one.volume_db=SILENT
		# No distance filter, for the reason soundscape.gd gives.
		one.attenuation_filter_cutoff_hz=20500.
		add_child(one)
		_voices.append(one)
		_at.append(-1)

## Twice a second: the falls one can hear best get the voices. A voice that changes its place is quiet first.
func _beat()->void:
	_bind()
	_haze()
	if _voices.is_empty():return
	var eye:=get_viewport().get_camera_3d()
	if eye==null:return
	var ear:=to_local(eye.global_position)
	var best:Array[Array]=[]
	for i:int in _spots.size():
		var share:float=(_spots[i][0] as Vector3).distance_to(ear)/float(_spots[i][2])
		if share<1.:best.append([share,i])
	best.sort_custom(func(a:Array,b:Array)->bool:return a[0]<b[0])
	var wanted:=PackedInt32Array()
	for row:Array in best.slice(0,VOICES):wanted.append(row[1])
	for v:int in _voices.size():
		if _at[v]>=0 and not _at[v] in wanted:
			_fade(_voices[v],SILENT)
			_at[v]=-1
	for i:int in wanted:
		if i in _at:continue
		for v:int in _voices.size():
			var one:=_voices[v]
			if _at[v]>=0 or one.playing and one.volume_db>SILENT+1.:continue
			_at[v]=i
			var spot:Array=_spots[i]
			one.position=spot[0]
			one.max_distance=spot[2]
			one.unit_size=float(spot[2])*.09
			one.pitch_scale=spot[3]
			one.volume_db=SILENT
			one.play(randf()*one.stream.get_length())
			_fade(one,spot[1])
			break

func _fade(one:AudioStreamPlayer3D,to:float)->void:
	var ease_:=create_tween()
	ease_.tween_property(one,"volume_db",to,1.4)
	if to<=SILENT:ease_.tween_callback(one.stop)
